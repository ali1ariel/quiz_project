defmodule QuizProject.OAuth do
  @moduledoc """
  Servidor de autorização OAuth 2.1 para clientes MCP (claude.ai, etc.).

  Só existe um fluxo: `authorization_code` com PKCE S256 e clientes públicos
  registrados dinamicamente (RFC 7591). O access token é um
  `QuizProject.Accounts.ApiToken` comum, com expiração curta e escopos
  limitados, então `QuizProjectWeb.ApiAuth` e as tools do MCP não mudam.

  Cada autorização gera um único `ApiToken`. No refresh, o **mesmo** registro
  ganha um novo hash e uma nova expiração (o token antigo deixa de valer na
  hora) e o refresh token é rotacionado. Como o refresh token aponta para o
  `ApiToken` com `on_delete: :delete_all`, revogar o token em Configurações →
  Tokens também mata o refresh. Um refresh token já usado que reaparece é
  tratado como vazamento e revoga o grant inteiro.

  Códigos e refresh tokens são guardados apenas como hash SHA-256.
  """

  import Ecto.Query, only: [from: 2]

  alias QuizProject.Accounts
  alias QuizProject.OAuth.{AuthCode, Client, RefreshToken}
  alias QuizProject.Repo

  @code_ttl_seconds 600
  @access_ttl_seconds 3600
  @refresh_ttl_seconds 30 * 24 * 3600
  @used_refresh_retention_seconds 7 * 24 * 3600
  @unused_client_retention_seconds 30 * 24 * 3600
  @max_redirect_uris 10
  @max_registrations_per_hour 100
  @loopback_hosts ["localhost", "127.0.0.1", "::1"]
  @trusted_hosts ["claude.ai", "claude.com"]
  @read_scope "quizzes:read"

  def scopes_supported, do: Accounts.api_scopes()

  ## Registro de clientes (RFC 7591)

  @doc """
  Registra um cliente público. `params` é o corpo JSON da requisição.

  O endpoint é anônimo, então há um teto global de registros por hora, e
  registros antigos sem uso são apagados a cada chamada.
  """
  def register_client(params) when is_map(params) do
    purge_stale()

    with {:ok, uris} <- validate_redirect_uris(Map.get(params, "redirect_uris")),
         :ok <- check_registration_rate() do
      Repo.insert(%Client{
        client_name: normalize_client_name(Map.get(params, "client_name")),
        redirect_uris: uris
      })
    end
  end

  defp check_registration_rate do
    since = DateTime.add(DateTime.utc_now(), -3600, :second)
    recent = Repo.aggregate(from(c in Client, where: c.inserted_at > ^since), :count)

    if recent < @max_registrations_per_hour, do: :ok, else: {:error, :rate_limited}
  end

  defp validate_redirect_uris(uris) when is_list(uris) do
    valid? =
      uris != [] and length(uris) <= @max_redirect_uris and
        Enum.all?(uris, &valid_redirect_uri?/1)

    if valid?, do: {:ok, Enum.uniq(uris)}, else: {:error, :invalid_redirect_uri}
  end

  defp validate_redirect_uris(_), do: {:error, :invalid_redirect_uri}

  defp valid_redirect_uri?(uri) when is_binary(uri) and byte_size(uri) <= 2000 do
    case URI.parse(uri) do
      %URI{scheme: "https", host: host, fragment: nil} when is_binary(host) and host != "" ->
        true

      %URI{scheme: "http", host: host, fragment: nil} when host in @loopback_hosts ->
        true

      _ ->
        false
    end
  end

  defp valid_redirect_uri?(_), do: false

  defp normalize_client_name(name) when is_binary(name) do
    case name |> String.trim() |> String.slice(0, 100) do
      "" -> "Cliente MCP"
      trimmed -> trimmed
    end
  end

  defp normalize_client_name(_), do: "Cliente MCP"

  ## Autorização

  @doc """
  Valida os parâmetros de `/oauth/authorize`.

  Erros de `client_id`/`redirect_uri` nunca redirecionam (RFC 6749 §4.1.2.1):
  voltam como `{:error, :invalid_client | :invalid_redirect_uri}`. Os demais
  voltam como `{:error, {:redirect, uri, state, error, description}}`.

  `scopes` é o conjunto *oferecido* ao usuário; o que vale é o que ele marca.
  """
  def validate_authorization_request(params) do
    with {:ok, client} <- fetch_client(params["client_id"]),
         :ok <- check_redirect_uri(client, params["redirect_uri"]) do
      redirect_uri = params["redirect_uri"]
      state = params["state"]

      cond do
        params["response_type"] != "code" ->
          {:error,
           {:redirect, redirect_uri, state, "unsupported_response_type",
            "Apenas response_type=code é suportado."}}

        params["code_challenge_method"] != "S256" or
            not valid_challenge?(params["code_challenge"]) ->
          {:error,
           {:redirect, redirect_uri, state, "invalid_request",
            "PKCE com code_challenge_method=S256 é obrigatório."}}

        true ->
          {:ok,
           %{
             client: client,
             redirect_uri: redirect_uri,
             state: state,
             code_challenge: params["code_challenge"],
             scopes: parse_scopes(params["scope"])
           }}
      end
    end
  end

  @doc """
  Redirects de clientes oficiais (claude.ai) e de loopback (CLIs na própria
  máquina do usuário). Qualquer outro host é tratado como desconhecido na
  tela de consentimento.
  """
  def trusted_redirect?(uri) when is_binary(uri) do
    case URI.parse(uri) do
      %URI{host: host} when host in @trusted_hosts or host in @loopback_hosts -> true
      _ -> false
    end
  end

  def trusted_redirect?(_uri), do: false

  @doc """
  Escopos que já vêm marcados na tela de consentimento: todos para um redirect
  confiável; só leitura para um desconhecido.
  """
  def default_scopes(%{redirect_uri: uri, scopes: scopes}) do
    if trusted_redirect?(uri), do: scopes, else: Enum.filter(scopes, &(&1 == @read_scope))
  end

  @doc "Interseção entre o que foi oferecido e o que o usuário marcou."
  def grant_scopes(%{scopes: offered}, submitted) when is_list(submitted) do
    Enum.filter(offered, &(&1 in submitted))
  end

  def grant_scopes(_request, _submitted), do: []

  defp fetch_client(client_id) when is_binary(client_id) do
    with {:ok, uuid} <- Ecto.UUID.cast(client_id),
         %Client{} = client <- Repo.get(Client, uuid) do
      {:ok, client}
    else
      _ -> {:error, :invalid_client}
    end
  end

  defp fetch_client(_), do: {:error, :invalid_client}

  defp check_redirect_uri(%Client{redirect_uris: uris}, uri) do
    if is_binary(uri) and uri in uris, do: :ok, else: {:error, :invalid_redirect_uri}
  end

  defp valid_challenge?(challenge) when is_binary(challenge) do
    byte_size(challenge) in 43..128 and challenge =~ ~r/\A[A-Za-z0-9\-._~]+\z/
  end

  defp valid_challenge?(_), do: false

  defp parse_scopes(scope) when is_binary(scope) do
    requested =
      scope
      |> String.split(" ", trim: true)
      |> Enum.filter(&(&1 in scopes_supported()))
      |> Enum.uniq()

    if requested == [], do: scopes_supported(), else: requested
  end

  defp parse_scopes(_), do: scopes_supported()

  @doc "Emite o authorization code (valor puro) depois que o usuário aprova."
  def create_authorization_code(%{id: user_id}, request) do
    purge_stale()
    raw = random_secret("qc_")

    Repo.insert!(%AuthCode{
      code_hash: Accounts.hash_token(raw),
      redirect_uri: request.redirect_uri,
      code_challenge: request.code_challenge,
      scopes: request.scopes,
      expires_at: expires_in(@code_ttl_seconds),
      client_id: request.client.id,
      user_id: user_id
    })

    raw
  end

  ## Token endpoint

  @doc "Troca um authorization code (+ PKCE) por access e refresh token."
  def exchange_code(
        %{"code" => code, "code_verifier" => verifier, "redirect_uri" => redirect_uri} = params
      )
      when is_binary(code) and is_binary(verifier) and is_binary(redirect_uri) do
    # O code é apagado antes de qualquer checagem: mesmo se ela falhar, ele
    # não pode ser tentado de novo.
    case consume_code(code) do
      {:ok, auth} ->
        if code_matches?(auth, params["client_id"], redirect_uri, verifier) do
          issue_grant(auth.user_id, auth.client_id, auth.scopes)
        else
          {:error, :invalid_grant}
        end

      :error ->
        {:error, :invalid_grant}
    end
  end

  def exchange_code(_params), do: {:error, :invalid_request}

  defp consume_code(code) do
    now = DateTime.utc_now()

    query =
      from(c in AuthCode,
        where: c.code_hash == ^Accounts.hash_token(code) and c.expires_at > ^now,
        select: c
      )

    case Repo.delete_all(query) do
      {1, [auth]} -> {:ok, auth}
      _ -> :error
    end
  end

  defp code_matches?(auth, client_id, redirect_uri, verifier) do
    byte_size(verifier) in 43..128 and
      same_client?(auth.client_id, client_id) and
      auth.redirect_uri == redirect_uri and
      pkce_valid?(verifier, auth.code_challenge)
  end

  defp pkce_valid?(verifier, challenge) do
    computed = :crypto.hash(:sha256, verifier) |> Base.url_encode64(padding: false)
    Plug.Crypto.secure_compare(computed, challenge)
  end

  # Clientes públicos: `client_id` é conferido quando enviado. A posse do
  # code/refresh token (+ PKCE no code) é o que autentica a troca.
  defp same_client?(_expected, nil), do: true

  defp same_client?(expected, given) when is_binary(given) do
    Ecto.UUID.cast(given) == {:ok, expected}
  end

  defp same_client?(_expected, _given), do: false

  @doc """
  Troca um refresh token por um novo par.

  O refresh token é "reivindicado" com um UPDATE condicional (`used_at` nulo),
  então duas requisições simultâneas não rotacionam o mesmo token. Se um token
  já usado reaparecer, o grant inteiro é revogado.
  """
  def refresh(%{"refresh_token" => raw} = params) when is_binary(raw) do
    hash = Accounts.hash_token(raw)
    now = DateTime.utc_now()

    claim =
      from(r in RefreshToken,
        where: r.token_hash == ^hash and is_nil(r.used_at) and r.expires_at > ^now,
        select: r
      )

    case Repo.update_all(claim, set: [used_at: now]) do
      {1, [old]} ->
        if same_client?(old.client_id, params["client_id"]) do
          rotate(old)
        else
          {:error, :invalid_grant}
        end

      _ ->
        revoke_grant_if_reused(hash)
        {:error, :invalid_grant}
    end
  end

  def refresh(_params), do: {:error, :invalid_request}

  defp revoke_grant_if_reused(hash) do
    reused =
      from(r in RefreshToken,
        where: r.token_hash == ^hash and not is_nil(r.used_at),
        select: r.api_token_id
      )

    case Repo.one(reused) do
      nil -> :ok
      api_token_id -> delete_api_token(api_token_id)
    end
  end

  defp rotate(old) do
    access = random_secret("quiz_")
    refresh = random_secret("qr_")
    now = DateTime.utc_now()

    Repo.transaction(fn ->
      Repo.update_all(
        from(t in "api_tokens", where: t.id == type(^old.api_token_id, :binary_id)),
        set: [
          token_hash: Accounts.hash_token(access),
          expires_at: expires_in(@access_ttl_seconds),
          updated_at: now
        ]
      )

      insert_refresh_token(refresh, old.client_id, old.user_id, old.api_token_id, old.scopes)
      token_response(access, refresh, old.scopes)
    end)
  end

  defp issue_grant(user_id, client_id, scopes) do
    client_name =
      case Repo.get(Client, client_id) do
        %Client{client_name: name} -> name
        nil -> "Cliente MCP"
      end

    with {:ok, user} <- Accounts.get_user_by_id(user_id, authorize?: false),
         {:ok, access, record} <-
           Accounts.issue_api_token(user, %{
             name: "OAuth: #{client_name}",
             scopes: scopes,
             expires_at: expires_in(@access_ttl_seconds)
           }) do
      refresh = random_secret("qr_")
      insert_refresh_token(refresh, client_id, user_id, record.id, scopes)

      {:ok, token_response(access, refresh, scopes)}
    else
      _ -> {:error, :invalid_grant}
    end
  end

  defp insert_refresh_token(raw, client_id, user_id, api_token_id, scopes) do
    Repo.insert!(%RefreshToken{
      token_hash: Accounts.hash_token(raw),
      scopes: scopes,
      expires_at: expires_in(@refresh_ttl_seconds),
      client_id: client_id,
      user_id: user_id,
      api_token_id: api_token_id
    })
  end

  defp token_response(access, refresh, scopes) do
    %{
      access_token: access,
      token_type: "Bearer",
      expires_in: @access_ttl_seconds,
      refresh_token: refresh,
      scope: Enum.join(scopes, " ")
    }
  end

  ## Revogação (RFC 7009)

  @doc "Revoga um access ou refresh token. Sempre `:ok`, como manda a RFC."
  def revoke("quiz_" <> _ = access_token) do
    # O refresh token do grant cai junto (FK com on_delete: :delete_all).
    Repo.delete_all(
      from(t in "api_tokens", where: t.token_hash == ^Accounts.hash_token(access_token))
    )

    :ok
  end

  def revoke("qr_" <> _ = refresh_token) do
    query =
      from(r in RefreshToken,
        where: r.token_hash == ^Accounts.hash_token(refresh_token),
        select: r.api_token_id
      )

    case Repo.one(query) do
      nil -> :ok
      api_token_id -> delete_api_token(api_token_id)
    end
  end

  def revoke(_token), do: :ok

  defp delete_api_token(api_token_id) do
    Repo.delete_all(from(t in "api_tokens", where: t.id == type(^api_token_id, :binary_id)))
    :ok
  end

  ## Limpeza e utilidades

  # Roda a cada registro/autorização. As tabelas são pequenas e o custo é
  # desprezível perto de manter um job só para isso.
  defp purge_stale do
    now = DateTime.utc_now()
    used_cutoff = DateTime.add(now, -@used_refresh_retention_seconds, :second)
    client_cutoff = DateTime.add(now, -@unused_client_retention_seconds, :second)

    Repo.delete_all(from(c in AuthCode, where: c.expires_at < ^now))

    Repo.delete_all(
      from(r in RefreshToken, where: r.expires_at < ^now or r.used_at < ^used_cutoff)
    )

    Repo.delete_all(
      from(c in Client,
        as: :client,
        where: c.inserted_at < ^client_cutoff,
        where:
          not exists(
            from(r in RefreshToken,
              where: r.client_id == parent_as(:client).id,
              select: 1
            )
          )
      )
    )

    :ok
  end

  defp random_secret(prefix) do
    prefix <> (:crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false))
  end

  defp expires_in(seconds), do: DateTime.add(DateTime.utc_now(), seconds, :second)
end
