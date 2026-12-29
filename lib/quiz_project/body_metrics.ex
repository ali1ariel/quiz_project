defmodule QuizProject.BodyMetrics do
  @moduledoc """
  Medições corporais da aba Saúde.
  """
  use Ash.Domain
  require Ash.Query

  alias QuizProject.BodyMetrics.Csv
  alias QuizProject.BodyMetrics.Measurement

  resources do
    resource Measurement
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
