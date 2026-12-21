defmodule QuizProjectWeb.OAuthTest do
  use QuizProjectWeb.ConnCase, async: true

  alias QuizProject.Accounts

  @redirect_uri "https://claude.ai/api/mcp/auth_callback"
  @verifier "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"

  setup %{conn: conn} do
    {:ok, user} =
      Accounts.register_user(%{email: "oauth-owner@teste.com", password: "senha12345"},
        authorize?: false
      )

    client =
      build_conn()
      |> post(~p"/oauth/register", %{
        "client_name" => "Claude",
        "redirect_uris" => [@redirect_uri]
      })
      |> json_response(201)

    %{conn: conn, user: user, client: client}
  end

  describe "descoberta" do
    test "protected resource aponta para este servidor", %{conn: conn} do
      body = conn |> get("/.well-known/oauth-protected-resource") |> json_response(200)

      assert body["resource"] =~ "/api/mcp"
      assert [issuer] = body["authorization_servers"]
      assert issuer == QuizProjectWeb.Endpoint.url()
    end

    test "variante com o path do recurso responde igual", %{conn: conn} do
      assert conn
             |> get("/.well-known/oauth-protected-resource/api/mcp")
             |> json_response(200)
    end

    test "authorization server exige PKCE S256 e clientes públicos", %{conn: conn} do
      body = conn |> get("/.well-known/oauth-authorization-server") |> json_response(200)

      assert body["code_challenge_methods_supported"] == ["S256"]
      assert body["token_endpoint_auth_methods_supported"] == ["none"]
      assert body["registration_endpoint"] =~ "/oauth/register"
      assert body["token_endpoint"] =~ "/oauth/token"
    end

    test "o 401 do MCP anuncia o metadata", %{conn: conn} do
      conn = post(conn, ~p"/api/mcp", %{"jsonrpc" => "2.0", "id" => 1, "method" => "ping"})

      assert [challenge] = get_resp_header(conn, "www-authenticate")
      assert challenge =~ "resource_metadata="
    end
  end

  describe "registro dinâmico" do
    test "devolve client_id e não exige segredo", %{client: client} do
      assert is_binary(client["client_id"])
      assert client["token_endpoint_auth_method"] == "none"
      assert client["redirect_uris"] == [@redirect_uri]
    end

    test "aceita http apenas em loopback", %{conn: conn} do
      ok =
        post(conn, ~p"/oauth/register", %{"redirect_uris" => ["http://localhost:8123/callback"]})

      assert json_response(ok, 201)

      bad = post(build_conn(), ~p"/oauth/register", %{"redirect_uris" => ["http://evil.test/cb"]})
      assert %{"error" => "invalid_redirect_uri"} = json_response(bad, 400)
    end

    test "rejeita registro sem redirect_uris", %{conn: conn} do
      conn = post(conn, ~p"/oauth/register", %{"client_name" => "Sem URI"})
      assert %{"error" => "invalid_redirect_uri"} = json_response(conn, 400)
    end
  end

  describe "authorize" do
    test "exige login", %{conn: conn, client: client} do
      conn = get(conn, ~p"/oauth/authorize", authorize_params(client))
      assert redirected_to(conn) == ~p"/login"
    end

    test "mostra a tela de consentimento", %{conn: conn, user: user, client: client} do
      conn = conn |> log_in_user(user) |> get(~p"/oauth/authorize", authorize_params(client))
      html = html_response(conn, 200)

      assert html =~ ~s(id="oauth-consent-form")
      assert html =~ ~s(id="oauth-approve")
    end

    test "não redireciona para redirect_uri não registrado", %{
      conn: conn,
      user: user,
      client: client
    } do
      params = Map.put(authorize_params(client), "redirect_uri", "https://evil.test/cb")
      conn = conn |> log_in_user(user) |> get(~p"/oauth/authorize", params)

      assert html_response(conn, 400) =~ ~s(id="oauth-request-error")
    end

    test "exige PKCE S256", %{conn: conn, user: user, client: client} do
      params = Map.put(authorize_params(client), "code_challenge_method", "plain")
      conn = conn |> log_in_user(user) |> get(~p"/oauth/authorize", params)

      assert redirected_to(conn) =~ "error=invalid_request"
    end

    test "mostra o host de retorno e marca todos os escopos para o claude.ai", %{
      conn: conn,
      user: user,
      client: client
    } do
      conn = conn |> log_in_user(user) |> get(~p"/oauth/authorize", authorize_params(client))
      html = html_response(conn, 200)

      assert html =~ ~s(id="oauth-redirect-host")
      assert html =~ "claude.ai"
      refute html =~ ~s(id="oauth-untrusted-warning")
    end

    test "avisa e marca só leitura para um host desconhecido", %{conn: conn, user: user} do
      unknown =
        build_conn()
        |> post(~p"/oauth/register", %{
          "client_name" => "Claude",
          "redirect_uris" => ["https://evil.example/cb"]
        })
        |> json_response(201)

      params = authorize_params(unknown) |> Map.put("redirect_uri", "https://evil.example/cb")
      html = conn |> log_in_user(user) |> get(~p"/oauth/authorize", params) |> html_response(200)

      assert html =~ ~s(id="oauth-untrusted-warning")
      assert html =~ "evil.example"
      assert html =~ ~r/id="oauth-scope-quizzes:read"[^>]*checked/
      refute html =~ ~r/id="oauth-scope-quizzes:write"[^>]*checked/
    end

    test "parâmetros que não são string não derrubam a página", %{
      conn: conn,
      user: user,
      client: client
    } do
      params = authorize_params(client) |> Map.put("state", %{"a" => "1"})
      conn = conn |> log_in_user(user) |> get(~p"/oauth/authorize", params)

      assert html_response(conn, 200) =~ ~s(id="oauth-consent-form")
    end

    test "sem nenhum escopo marcado o acesso é negado", %{
      conn: conn,
      user: user,
      client: client
    } do
      params =
        authorize_params(client)
        |> Map.put("decision", "approve")
        |> Map.put("granted_scopes", [])

      conn = conn |> log_in_user(user) |> post(~p"/oauth/authorize", params)

      assert redirected_to(conn) =~ "error=access_denied"
    end

    test "negar devolve access_denied com o state", %{conn: conn, user: user, client: client} do
      params = Map.put(authorize_params(client), "decision", "deny")
      conn = conn |> log_in_user(user) |> post(~p"/oauth/authorize", params)

      location = redirected_to(conn)
      assert location =~ "error=access_denied"
      assert location =~ "state=abc123"
    end
  end

  describe "fluxo completo" do
    test "code + PKCE vira um access token que abre o /api/mcp", %{
      conn: conn,
      user: user,
      client: client
    } do
      code = approve(conn, user, client)

      tokens =
        build_conn()
        |> post(~p"/oauth/token", token_params(client, code))
        |> json_response(200)

      assert "quiz_" <> _ = tokens["access_token"]
      assert tokens["token_type"] == "Bearer"
      assert tokens["expires_in"] == 3600
      assert "qr_" <> _ = tokens["refresh_token"]

      response =
        build_conn()
        |> put_req_header("authorization", "Bearer #{tokens["access_token"]}")
        |> put_req_header("accept", "application/json")
        |> post(~p"/api/mcp", %{"jsonrpc" => "2.0", "id" => 1, "method" => "tools/list"})
        |> json_response(200)

      assert is_list(response["result"]["tools"])
    end

    test "o token carrega só os escopos marcados", %{conn: conn, user: user, client: client} do
      code = approve(conn, user, client, ["quizzes:read"])

      tokens =
        build_conn()
        |> post(~p"/oauth/token", token_params(client, code))
        |> json_response(200)

      assert tokens["scope"] == "quizzes:read"
      assert [%{scopes: ["quizzes:read"]}] = Accounts.list_api_tokens(user)
    end

    test "o code só vale uma vez", %{conn: conn, user: user, client: client} do
      code = approve(conn, user, client)

      assert build_conn()
             |> post(~p"/oauth/token", token_params(client, code))
             |> json_response(200)

      replay = build_conn() |> post(~p"/oauth/token", token_params(client, code))
      assert %{"error" => "invalid_grant"} = json_response(replay, 400)
    end

    test "verifier errado é recusado e queima o code", %{conn: conn, user: user, client: client} do
      code = approve(conn, user, client)

      params = Map.put(token_params(client, code), "code_verifier", String.duplicate("x", 50))
      bad = build_conn() |> post(~p"/oauth/token", params)
      assert %{"error" => "invalid_grant"} = json_response(bad, 400)

      retry = build_conn() |> post(~p"/oauth/token", token_params(client, code))
      assert %{"error" => "invalid_grant"} = json_response(retry, 400)
    end

    test "redirect_uri diferente do authorize é recusado", %{
      conn: conn,
      user: user,
      client: client
    } do
      code = approve(conn, user, client)

      params = Map.put(token_params(client, code), "redirect_uri", "https://claude.ai/outro")
      bad = build_conn() |> post(~p"/oauth/token", params)
      assert %{"error" => "invalid_grant"} = json_response(bad, 400)
    end

    test "client_id de outro cliente é recusado", %{conn: conn, user: user, client: client} do
      code = approve(conn, user, client)

      params = Map.put(token_params(client, code), "client_id", Ecto.UUID.generate())
      bad = build_conn() |> post(~p"/oauth/token", params)
      assert %{"error" => "invalid_grant"} = json_response(bad, 400)
    end

    test "grant_type desconhecido", %{conn: conn} do
      conn = post(conn, ~p"/oauth/token", %{"grant_type" => "password"})
      assert %{"error" => "unsupported_grant_type"} = json_response(conn, 400)
    end
  end

  describe "refresh e revogação" do
    setup %{conn: conn, user: user, client: client} do
      code = approve(conn, user, client)

      tokens =
        build_conn()
        |> post(~p"/oauth/token", token_params(client, code))
        |> json_response(200)

      %{tokens: tokens}
    end

    test "refresh rotaciona o par no mesmo registro de token", %{
      client: client,
      tokens: tokens,
      user: user
    } do
      fresh =
        build_conn()
        |> post(~p"/oauth/token", refresh_params(client, tokens))
        |> json_response(200)

      assert fresh["access_token"] != tokens["access_token"]
      assert fresh["refresh_token"] != tokens["refresh_token"]
      assert mcp_status(tokens["access_token"]) == 401
      assert mcp_status(fresh["access_token"]) == 200

      # Um grant = um token na lista de Configurações, não um por hora.
      assert [_only_one] = Accounts.list_api_tokens(user)
    end

    test "o refresh novo também pode ser usado", %{client: client, tokens: tokens} do
      fresh =
        build_conn()
        |> post(~p"/oauth/token", refresh_params(client, tokens))
        |> json_response(200)

      again =
        build_conn()
        |> post(~p"/oauth/token", refresh_params(client, fresh))
        |> json_response(200)

      assert mcp_status(again["access_token"]) == 200
    end

    test "reusar um refresh token já rotacionado revoga o grant inteiro", %{
      client: client,
      tokens: tokens
    } do
      fresh =
        build_conn()
        |> post(~p"/oauth/token", refresh_params(client, tokens))
        |> json_response(200)
      assert mcp_status(fresh["access_token"]) == 200

      reuse = build_conn() |> post(~p"/oauth/token", refresh_params(client, tokens))
      assert %{"error" => "invalid_grant"} = json_response(reuse, 400)

      assert mcp_status(fresh["access_token"]) == 401

      dead = build_conn() |> post(~p"/oauth/token", refresh_params(client, fresh))
      assert %{"error" => "invalid_grant"} = json_response(dead, 400)
    end

    test "revogar em Configurações → Tokens derruba o refresh", %{
      client: client,
      tokens: tokens,
      user: user
    } do
      assert [token] = Accounts.list_api_tokens(user)
      assert {:ok, _} = Accounts.revoke_api_token(token.id, user)

      refresh = build_conn() |> post(~p"/oauth/token", refresh_params(client, tokens))
      assert %{"error" => "invalid_grant"} = json_response(refresh, 400)
    end

    test "revogar o access token também derruba o refresh", %{client: client, tokens: tokens} do
      assert build_conn()
             |> post(~p"/oauth/revoke", %{"token" => tokens["access_token"]})
             |> json_response(200)

      assert mcp_status(tokens["access_token"]) == 401

      refresh =
        build_conn()
        |> post(~p"/oauth/token", %{
          "grant_type" => "refresh_token",
          "refresh_token" => tokens["refresh_token"],
          "client_id" => client["client_id"]
        })

      assert %{"error" => "invalid_grant"} = json_response(refresh, 400)
    end

    test "revogar o refresh token derruba o access token", %{tokens: tokens} do
      assert build_conn()
             |> post(~p"/oauth/revoke", %{"token" => tokens["refresh_token"]})
             |> json_response(200)

      assert mcp_status(tokens["access_token"]) == 401
    end

    test "revogar token desconhecido não falha" do
      assert build_conn()
             |> post(~p"/oauth/revoke", %{"token" => "qualquer-coisa"})
             |> json_response(200)
    end
  end

  defp challenge, do: :crypto.hash(:sha256, @verifier) |> Base.url_encode64(padding: false)

  defp authorize_params(client) do
    %{
      "response_type" => "code",
      "client_id" => client["client_id"],
      "redirect_uri" => @redirect_uri,
      "code_challenge" => challenge(),
      "code_challenge_method" => "S256",
      "state" => "abc123"
    }
  end

  defp refresh_params(client, tokens) do
    %{
      "grant_type" => "refresh_token",
      "refresh_token" => tokens["refresh_token"],
      "client_id" => client["client_id"]
    }
  end

  defp token_params(client, code) do
    %{
      "grant_type" => "authorization_code",
      "code" => code,
      "code_verifier" => @verifier,
      "client_id" => client["client_id"],
      "redirect_uri" => @redirect_uri
    }
  end

  defp approve(conn, user, client, granted \\ Accounts.api_scopes()) do
    params =
      authorize_params(client)
      |> Map.put("decision", "approve")
      |> Map.put("granted_scopes", granted)

    conn = conn |> log_in_user(user) |> post(~p"/oauth/authorize", params)

    %URI{query: query} = conn |> redirected_to() |> URI.parse()
    %{"code" => code, "state" => "abc123"} = URI.decode_query(query)
    code
  end

  defp mcp_status(access_token) do
    build_conn()
    |> put_req_header("authorization", "Bearer #{access_token}")
    |> put_req_header("accept", "application/json")
    |> post(~p"/api/mcp", %{"jsonrpc" => "2.0", "id" => 1, "method" => "tools/list"})
    |> Map.fetch!(:status)
  end
end
