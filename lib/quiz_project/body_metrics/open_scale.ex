defmodule QuizProject.BodyMetrics.OpenScale do
  @moduledoc """
  Eventos do webhook do openScale-sync aplicados às medições de um usuário.

  Pesagens sem composição são ignoradas, sem erro, para o app não ficar
  reenviando. Uma medição é identificada pelo minuto (UTC). Só as que nasceram aqui
  (`source` "openScale") são substituídas ou apagadas; o que veio de importação
  apenas recebe os valores enviados e nunca é removido pelo celular.
  """
  require Ash.Query
  require Logger

  alias QuizProject.BodyMetrics.Measurement

  @source "openScale"

  # Campos fixos do envio.
  @top_level %{
    "weight" => :weight,
    "body_fat" => :body_fat,
    "water" => :water,
    "muscle" => :muscle
  }

  # Lista `values`, que só traz o que o openScale tiver.
  @extra Map.new(~w(bmi protein bone visceral_fat bmr metabolic_age)a, &{Atom.to_string(&1), &1})

  @doc """
  Aplica um evento. `only_user` limita a um perfil do openScale (o `userId`
  dele, como texto); `nil` aceita todos. Devolve `{:ok, quantidade}` ou
  `{:error, mensagem}`, e neste caso nada é gravado.
  """
  def handle(user, params, only_user \\ nil)

  def handle(_user, %{"event" => "test"}, _only_user), do: {:ok, 0}

  def handle(user, %{"event" => event, "measurements" => list}, only_user)
      when event in ~w(insert update) and is_list(list),
      do: save(user, list, only_user)

  def handle(user, %{"event" => event} = params, only_user) when event in ~w(insert update),
    do: save(user, [params], only_user)

  def handle(user, %{"event" => "delete"} = params, only_user) do
    with {:ok, measured_at} <- parse_date(params["date"]) do
      if wanted?(params, only_user),
        do: destroy(own(user) |> Ash.Query.filter(measured_at == ^measured_at)),
        else: {:ok, 0}
    end
  end

  def handle(user, %{"event" => "clear"} = params, only_user) do
    if wanted?(params, only_user), do: destroy(own(user)), else: {:ok, 0}
  end

  def handle(_user, _params, _only_user), do: {:error, "Evento desconhecido."}

  defp save(user, list, only_user) do
    with {:ok, parsed} <- parse_all(Enum.filter(list, &wanted?(&1, only_user))) do
      parsed = Enum.filter(parsed, fn {_at, values} -> Measurement.composition?(values) end)

      Ash.transaction(Measurement, fn ->
        Enum.each(parsed, &upsert(user, &1))
        length(parsed)
      end)
    end
  end

  defp wanted?(_params, nil), do: true
  defp wanted?(%{"userId" => id}, only_user), do: to_string(id) == only_user
  defp wanted?(_params, _only_user), do: false

  defp parse_all(list) do
    Enum.reduce_while(list, {:ok, []}, fn item, {:ok, acc} ->
      case parse(item) do
        {:ok, measurement} -> {:cont, {:ok, [measurement | acc]}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, parsed} -> {:ok, Enum.reverse(parsed)}
      error -> error
    end
  end

  defp parse(%{} = item) do
    extra = if is_list(item["values"]), do: item["values"], else: []
    log_unknown(extra)

    from_list =
      for %{"key" => key, "value" => value} <- extra,
          field = @extra[key],
          number?(value),
          into: %{},
          do: {field, value / 1}

    values =
      for {key, field} <- @top_level,
          value = item[key],
          number?(value),
          into: from_list,
          do: {field, value / 1}

    with {:ok, measured_at} <- parse_date(item["date"]),
         true <- Map.get(values, :weight, 0) > 0 || {:error, "Medição sem peso."} do
      {:ok, {measured_at, values}}
    end
  end

  defp parse(_item), do: {:error, "Medição inválida."}

  defp number?(value), do: is_number(value) and value >= 0

  # Ajuda a descobrir com que nome o openScale envia uma métrica ainda não lida.
  defp log_unknown(extra) do
    known = Map.keys(@extra) ++ Map.keys(@top_level)

    case for(%{"key" => key} <- extra, key not in known, do: key) do
      [] -> :ok
      keys -> Logger.info("openScale: métricas não lidas: #{inspect(keys)}")
    end
  end

  defp parse_date(text) when is_binary(text) do
    case DateTime.from_iso8601(text) do
      {:ok, date, _offset} -> {:ok, %{DateTime.truncate(date, :second) | second: 0}}
      _ -> {:error, "Data inválida."}
    end
  end

  defp parse_date(_text), do: {:error, "Data inválida."}

  defp upsert(user, {measured_at, values}) do
    user
    |> by_user()
    |> Ash.Query.filter(measured_at == ^measured_at)
    |> Ash.read_one!(authorize?: false)
    |> case do
      nil ->
        attrs = Map.merge(values, %{user_id: user.id, measured_at: measured_at, source: @source})

        Measurement
        |> Ash.Changeset.for_create(:create, attrs, authorize?: false)
        |> Ash.create!()

      existing ->
        existing
        |> Ash.Changeset.for_update(:update, replacement(existing, values), authorize?: false)
        |> Ash.update!()
    end
  end

  # Numa medição do próprio openScale, o que deixou de vir foi apagado lá.
  defp replacement(%{source: @source}, values),
    do: Map.merge(Map.new(Measurement.metrics(), &{&1, nil}), values)

  defp replacement(_imported, values), do: values

  defp by_user(user), do: Ash.Query.filter(Measurement, user_id == ^user.id)
  defp own(user), do: user |> by_user() |> Ash.Query.filter(source == @source)

  defp destroy(query) do
    records = Ash.read!(query, authorize?: false)
    Enum.each(records, &Ash.destroy!(&1, authorize?: false))
    {:ok, length(records)}
  end
end
