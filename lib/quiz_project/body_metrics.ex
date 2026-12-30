defmodule QuizProject.BodyMetrics do
  @moduledoc """
  Medições corporais da aba Saúde.
  """
  use Ash.Domain
  require Ash.Query

  alias QuizProject.BodyMetrics.Csv
  alias QuizProject.BodyMetrics.FavoritePeriod
  alias QuizProject.BodyMetrics.HealthRecord
  alias QuizProject.BodyMetrics.Measurement

  @percentages ~w(body_fat water muscle protein subcutaneous_fat)a

  resources do
    resource Measurement
    resource HealthRecord
    resource FavoritePeriod
  end

  @doc """
  Medições do usuário, da mais antiga para a mais nova. `:from` e `:to` são
  dias (`Date`) de Brasília, incluídos no intervalo.
  """
  def list_measurements(user, opts \\ []) do
    Measurement
    |> Ash.Query.filter(user_id == ^user.id)
    |> since(opts[:from])
    |> until(opts[:to])
    |> Ash.Query.sort(measured_at: :asc)
    |> Ash.read!(authorize?: false)
  end

  defp since(query, nil), do: query

  defp since(query, date) do
    from = start_of_day(date)
    Ash.Query.filter(query, measured_at >= ^from)
  end

  defp until(query, nil), do: query

  defp until(query, date) do
    before = date |> Date.add(1) |> start_of_day()
    Ash.Query.filter(query, measured_at < ^before)
  end

  # Meia-noite de Brasília (UTC-3 fixo, ver `QuizProject.Priorities.Clock`).
  defp start_of_day(date), do: DateTime.new!(date, ~T[03:00:00])

  @doc """
  Registros do Samsung Health do usuário e o total que o filtro alcança. `:type`,
  `:from` e `:to` (dias de Brasília, pelo início do registro) filtram; `:order`
  (`:asc` ou `:desc`), `:limit` e `:offset` paginam.
  """
  def list_health_records(user, opts \\ []) do
    query =
      HealthRecord
      |> Ash.Query.filter(user_id == ^user.id)
      |> of_type(opts[:type])
      |> starting_from(opts[:from])
      |> starting_until(opts[:to])

    records =
      query
      |> Ash.Query.sort(start_at: opts[:order] || :asc, id: :asc)
      |> Ash.Query.limit(opts[:limit])
      |> Ash.Query.offset(opts[:offset] || 0)
      |> Ash.read!(authorize?: false)

    {records, Ash.count!(query, authorize?: false)}
  end

  def get_health_record(user, id) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         %HealthRecord{} = record <-
           HealthRecord
           |> Ash.Query.filter(id == ^id and user_id == ^user.id)
           |> Ash.read_one!(authorize?: false) do
      {:ok, record}
    else
      _ -> {:error, :not_found}
    end
  end

  defp of_type(query, nil), do: query
  defp of_type(query, type), do: Ash.Query.filter(query, type == ^type)

  # O Energy Score vem carimbado à meia-noite UTC do dia que descreve.
  defp starting_from(query, nil), do: query

  defp starting_from(query, date) do
    local = start_of_day(date)
    utc = DateTime.new!(date, ~T[00:00:00])

    Ash.Query.filter(
      query,
      (type != "energy_score" and start_at >= ^local) or
        (type == "energy_score" and start_at >= ^utc)
    )
  end

  defp starting_until(query, nil), do: query

  defp starting_until(query, date) do
    next = Date.add(date, 1)
    local = start_of_day(next)
    utc = DateTime.new!(next, ~T[00:00:00])

    Ash.Query.filter(
      query,
      (type != "energy_score" and start_at < ^local) or
        (type == "energy_score" and start_at < ^utc)
    )
  end

  @doc "Períodos favoritos do usuário, na ordem em que foram criados."
  def list_favorite_periods(user) do
    FavoritePeriod
    |> Ash.Query.filter(user_id == ^user.id)
    |> Ash.Query.sort(inserted_at: :asc, id: :asc)
    |> Ash.read!(authorize?: false)
  end

  @doc """
  Guarda um favorito (`:name`, `:starts_on`, `:ends_on`); com `id`, altera o que
  já existe.
  """
  def save_favorite_period(user, attrs, id \\ nil)

  def save_favorite_period(user, attrs, nil) do
    FavoritePeriod
    |> Ash.Changeset.for_create(:create, Map.put(attrs, :user_id, user.id), authorize?: false)
    |> Ash.create()
  end

  def save_favorite_period(user, attrs, id) do
    with {:ok, favorite} <- get_favorite_period(user, id) do
      favorite
      |> Ash.Changeset.for_update(:update, attrs, authorize?: false)
      |> Ash.update()
    end
  end

  def delete_favorite_period(user, id) do
    with {:ok, favorite} <- get_favorite_period(user, id) do
      Ash.destroy(favorite, authorize?: false)
    end
  end

  defp get_favorite_period(user, id) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         %FavoritePeriod{} = favorite <-
           FavoritePeriod
           |> Ash.Query.filter(id == ^id and user_id == ^user.id)
           |> Ash.read_one!(authorize?: false) do
      {:ok, favorite}
    else
      _ -> {:error, :not_found}
    end
  end

  @doc "Os valores de métrica presentes em `params` (chaves texto); `nil` fica, para apagar."
  def values_from_params(params) do
    for key <- Measurement.metrics(), Map.has_key?(params, Atom.to_string(key)), into: %{} do
      {key, params[Atom.to_string(key)]}
    end
  end

  @doc """
  Data e hora ISO 8601 de uma medição; sem fuso, é horário de Brasília. Ausente
  vira agora.
  """
  def parse_measured_at(nil), do: {:ok, DateTime.utc_now()}

  def parse_measured_at(text) when is_binary(text) do
    with {:error, _} <- DateTime.from_iso8601(text),
         local = if(String.length(text) == 16, do: text <> ":00", else: text),
         {:ok, naive} <- NaiveDateTime.from_iso8601(local) do
      {:ok, naive |> DateTime.from_naive!("Etc/UTC") |> DateTime.add(3, :hour)}
    else
      {:ok, datetime, _offset} -> {:ok, datetime}
      _ -> {:error, "measured_at inválido, use ISO 8601"}
    end
  end

  def parse_measured_at(_value), do: {:error, "measured_at inválido, use ISO 8601"}

  @doc "Uma medição do usuário."
  def get_measurement(user, id) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         %Measurement{} = measurement <-
           Measurement
           |> Ash.Query.filter(id == ^id and user_id == ^user.id)
           |> Ash.read_one!(authorize?: false) do
      {:ok, measurement}
    else
      _ -> {:error, :not_found}
    end
  end

  @doc """
  Registra uma medição lançada fora da balança. Como na importação, precisa de
  peso e composição, e só cabe uma por minuto.
  """
  def create_measurement(user, %{measured_at: %DateTime{} = at} = attrs) do
    at = %{DateTime.truncate(at, :second) | second: 0}

    with :ok <- check_values(attrs),
         [] <- Ash.read!(at_minute(user, at), authorize?: false) do
      attrs
      |> Map.merge(%{user_id: user.id, measured_at: at})
      |> then(&Ash.Changeset.for_create(Measurement, :create, &1, authorize?: false))
      |> Ash.create()
    else
      {:error, message} -> {:error, message}
      _taken -> {:error, "Já existe uma medição neste minuto."}
    end
  end

  @doc "Corrige os valores de uma medição; `nil` apaga o campo."
  def update_measurement(user, id, changes) do
    with {:ok, measurement} <- get_measurement(user, id),
         :ok <- check_values(Map.merge(Map.take(measurement, Measurement.metrics()), changes)) do
      measurement
      |> Ash.Changeset.for_update(:update, changes, authorize?: false)
      |> Ash.update()
    end
  end

  def delete_measurement(user, id) do
    with {:ok, measurement} <- get_measurement(user, id) do
      Ash.destroy(measurement, authorize?: false)
    end
  end

  defp at_minute(user, at),
    do: Ash.Query.filter(Measurement, user_id == ^user.id and measured_at == ^at)

  defp check_values(values) do
    values = Map.take(values, Measurement.metrics())

    cond do
      Enum.any?(values, fn {_, v} -> v != nil and not (is_number(v) and v >= 0) end) ->
        {:error, "Os valores precisam ser números não negativos."}

      Enum.any?(@percentages, &(is_number(values[&1]) and values[&1] > 100)) ->
        {:error, "Percentuais vão de 0 a 100."}

      not (is_number(values[:weight]) and values[:weight] > 0) ->
        {:error, "Informe o peso."}

      not Measurement.composition?(values) ->
        {:error, "Informe ao menos um dado de composição além do peso."}

      true ->
        :ok
    end
  end

  @doc """
  Lê um CSV e compara com o que já existe, sem gravar nada. Devolve
  `{:ok, preview}` com as medições `:new` e as contagens `:existing`, `:merged`
  (linhas do mesmo minuto) e `:weight_only` (ignoradas por não terem composição), ou `{:error, mensagem}`.
  """
  def preview_import(user, content) do
    with {:ok, %{measurements: measurements} = parsed} <- Csv.parse(content) do
      taken = user |> list_measurements() |> MapSet.new(&DateTime.to_unix(&1.measured_at))

      {existing, new} =
        Enum.split_with(measurements, &(DateTime.to_unix(&1.measured_at) in taken))

      {:ok,
       %{
         new: new,
         existing: length(existing),
         merged: parsed.merged,
         weight_only: parsed.weight_only
       }}
    end
  end

  @doc "Grava as medições `:new` de uma prévia. Tudo ou nada."
  def import_measurements(user, %{new: new}) do
    new
    |> Enum.map(&Map.put(&1, :user_id, user.id))
    |> Ash.bulk_create(Measurement, :create,
      authorize?: false,
      return_errors?: true,
      stop_on_error?: true,
      transaction: :all
    )
    |> case do
      %Ash.BulkResult{status: :success} -> {:ok, length(new)}
      %Ash.BulkResult{errors: errors} -> {:error, errors}
    end
  end
end
