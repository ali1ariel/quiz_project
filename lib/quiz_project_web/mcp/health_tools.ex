defmodule QuizProjectWeb.Mcp.HealthTools do
  @moduledoc """
  Ferramentas MCP dos registros do Samsung Health. A lista omite as leituras
  minuto a minuto e os estágios do sono, que só o detalhe traz.
  """

  import QuizProjectWeb.Mcp.Result

  alias QuizProject.BodyMetrics
  alias QuizProject.BodyMetrics.HealthRecord
  alias QuizProjectWeb.Api.Serializer
  alias QuizProjectWeb.Mcp.Args

  @read_scope "body_metrics:read"
  @default_limit 20
  @max_limit 100

  def definitions do
    %{
      "list_health_records" => %{
        description:
          "Registros do Samsung Health (relógio), do mais recente para o mais antigo: sono, " <>
            "exercícios, frequência cardíaca, Energy Score e temperatura da pele. start e end " <>
            "são UTC e offset é o fuso da medição. As séries (series) e os estágios do sono " <>
            "(stages) vêm só como contagem; use get_health_record para vê-los. total conta o " <>
            "filtro inteiro.",
        scope: @read_scope,
        properties: %{
          "type" => %{type: "string", enum: HealthRecord.types()},
          "from" => %{type: "string", description: "Primeiro dia, AAAA-MM-DD"},
          "to" => %{type: "string", description: "Último dia, AAAA-MM-DD"},
          "limit" => %{type: "integer", description: "Padrão: 20; máximo: 100"},
          "offset" => %{type: "integer", description: "Registros a pular"}
        },
        required: []
      },
      "get_health_record" => %{
        description: "Um registro do Samsung Health pelo id, com séries e estágios completos.",
        scope: @read_scope,
        properties: %{"record_id" => %{type: "string"}},
        required: ["record_id"]
      }
    }
  end

  def run("list_health_records", args, user) do
    with {:ok, type} <- type(args["type"]),
         {:ok, from} <- Args.date(args["from"], nil),
         {:ok, to} <- Args.date(args["to"], nil),
         {:ok, limit} <- integer(args["limit"], @default_limit, 1),
         {:ok, offset} <- integer(args["offset"], 0, 0) do
      {records, total} =
        BodyMetrics.list_health_records(user,
          type: type,
          from: from,
          to: to,
          order: :desc,
          limit: min(limit, @max_limit),
          offset: offset
        )

      ok(%{total: total, records: Enum.map(records, &summary/1)})
    else
      {:error, errors} -> domain_error(errors)
    end
  end

  def run("get_health_record", %{"record_id" => id}, user) do
    case BodyMetrics.get_health_record(user, id) do
      {:ok, record} -> ok(Serializer.health_record(record))
      {:error, error} -> domain_error(error)
    end
  end

  defp summary(record) do
    record
    |> Serializer.health_record()
    |> Map.update!(:data, &compact/1)
  end

  # Troca as listas longas pela contagem, inclusive dentro de cada sessão.
  defp compact(data) do
    Map.new(data, fn
      {key, items} when key in ["series", "stages"] and is_list(items) ->
        {key <> "_count", length(items)}

      {"sessions", sessions} when is_list(sessions) ->
        {"sessions", Enum.map(sessions, &compact/1)}

      pair ->
        pair
    end)
  end

  defp type(nil), do: {:ok, nil}

  defp type(value) do
    if value in HealthRecord.types(),
      do: {:ok, value},
      else: {:error, ["type precisa ser um de: " <> Enum.join(HealthRecord.types(), ", ")]}
  end

  defp integer(nil, default, _min), do: {:ok, default}
  defp integer(value, _default, min) when is_integer(value) and value >= min, do: {:ok, value}

  defp integer(_value, _default, _min),
    do: {:error, ["limit precisa ser positivo e offset não pode ser negativo"]}
end
