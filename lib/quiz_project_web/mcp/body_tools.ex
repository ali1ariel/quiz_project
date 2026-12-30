defmodule QuizProjectWeb.Mcp.BodyTools do
  @moduledoc """
  Ferramentas MCP da aba Saúde: consultar, analisar, registrar, corrigir,
  apagar e importar medições corporais. As datas são dias de Brasília.
  """

  import QuizProjectWeb.Mcp.Result

  alias QuizProject.BodyMetrics
  alias QuizProject.BodyMetrics.Analysis
  alias QuizProject.BodyMetrics.Measurement
  alias QuizProject.BodyMetrics.Series
  alias QuizProjectWeb.Api.Serializer
  alias QuizProjectWeb.Mcp.Args

  @read_scope "body_metrics:read"
  @write_scope "body_metrics:write"
  @source "MCP"
  @groups %{"measurement" => :measurement, "day" => :day, "week" => :week, "month" => :month}

  @period %{
    "from" => %{type: "string", description: "Primeiro dia, AAAA-MM-DD"},
    "to" => %{type: "string", description: "Último dia, AAAA-MM-DD"}
  }

  @metrics_property %{
    "metrics" => %{
      type: "array",
      items: %{type: "string", enum: Enum.map(Analysis.keys(), &Atom.to_string/1)},
      description: "Métricas desejadas; padrão: todas"
    }
  }

  @descriptions %{
    weight: "Peso em kg",
    bmi: "IMC",
    body_fat: "Gordura corporal em %",
    water: "Água corporal em %",
    muscle: "Músculo em % do peso",
    protein: "Proteína em %",
    bone: "Massa óssea em kg",
    visceral_fat: "Índice de gordura visceral",
    bmr: "Taxa metabólica basal em kcal",
    metabolic_age: "Idade metabólica em anos",
    muscle_mass: "Massa muscular em kg",
    subcutaneous_fat: "Gordura subcutânea em %"
  }

  # Campos que dá para gravar; os derivados (massa gorda etc.) saem destes.
  @values Map.new(Measurement.metrics(), fn key ->
            {Atom.to_string(key), %{type: "number", description: @descriptions[key]}}
          end)

  def definitions do
    %{
      "list_body_measurements" => %{
        description:
          "Medições corporais (aba Saúde) da conta: peso e massas em kg, percentuais em %, " <>
            "TMB em kcal. Traz também os derivados (fat_mass, muscle_mass, " <>
            "subcutaneous_mass); subcutaneous_estimated indica gordura subcutânea calculada. " <>
            "from, to, limit e order são opcionais; total conta o intervalo inteiro.",
        scope: @read_scope,
        properties:
          Map.merge(@period, %{
            "order" => %{
              type: "string",
              enum: ["asc", "desc"],
              description: "Padrão: asc (da mais antiga para a mais nova)"
            },
            "limit" => %{type: "integer", description: "Máximo de medições devolvidas"}
          }),
        required: []
      },
      "get_body_measurement" => %{
        description:
          "Uma medição pelo id, com a diferença para a medição anterior (change_from_previous).",
        scope: @read_scope,
        properties: %{"measurement_id" => %{type: "string"}},
        required: ["measurement_id"]
      },
      "get_body_summary" => %{
        description:
          "Resumo de um intervalo (padrão: tudo): para cada métrica, primeiro e último valor, " <>
            "variação (total e por semana), mínimo e máximo com datas, média e se melhorou " <>
            "(trend). Lista também as pausas de 14 dias ou mais sem pesagem.",
        scope: @read_scope,
        properties: Map.merge(@period, @metrics_property),
        required: []
      },
      "get_body_trend" => %{
        description:
          "Série das métricas no tempo, por medição ou em médias por dia, semana (começa na " <>
            "segunda) ou mês. average_7d suaviza a série por medição.",
        scope: @read_scope,
        properties:
          @period
          |> Map.merge(@metrics_property)
          |> Map.merge(%{
            "group_by" => %{
              type: "string",
              enum: ["measurement", "day", "week", "month"],
              description: "Padrão: week"
            },
            "average_7d" => %{type: "boolean", description: "Só com group_by=measurement"}
          }),
        required: []
      },
      "compare_body_periods" => %{
        description:
          "Compara as médias de dois intervalos, com a diferença do primeiro (before) para o " <>
            "segundo (after).",
        scope: @read_scope,
        properties:
          Map.merge(@metrics_property, %{
            "before_from" => %{type: "string", description: "AAAA-MM-DD"},
            "before_to" => %{type: "string", description: "AAAA-MM-DD"},
            "after_from" => %{type: "string", description: "AAAA-MM-DD"},
            "after_to" => %{type: "string", description: "AAAA-MM-DD"}
          }),
        required: ["before_from", "before_to", "after_from", "after_to"]
      },
      "create_body_measurement" => %{
        description:
          "Registra uma medição. Exige peso e ao menos um dado de composição; só cabe uma por " <>
            "minuto.",
        scope: @write_scope,
        properties:
          Map.put(@values, "measured_at", %{
            type: "string",
            description:
              "ISO 8601. Sem fuso, é horário de Brasília (ex.: 2026-03-01T08:30). Padrão: agora"
          }),
        required: ["weight"]
      },
      "update_body_measurement" => %{
        description:
          "Corrige os valores de uma medição; só os campos enviados mudam, e null apaga o " <>
            "campo. A data não muda. Nas de source openScale, um novo envio do aparelho " <>
            "substitui a correção.",
        scope: @write_scope,
        properties: Map.put(@values, "measurement_id", %{type: "string"}),
        required: ["measurement_id"]
      },
      "delete_body_measurement" => %{
        description: "Apaga uma medição. Não há como desfazer.",
        scope: @write_scope,
        properties: %{"measurement_id" => %{type: "string"}},
        required: ["measurement_id"]
      },
      "import_body_measurements" => %{
        description:
          "Importa um CSV no formato do openScale (DATE, TIME e WEIGHT, em horário de " <>
            "Brasília). Medições de minutos já registrados e linhas só com peso são " <>
            "ignoradas. Com dry_run=true, só mostra o que entraria.",
        scope: @write_scope,
        properties: %{
          "csv" => %{type: "string", description: "Conteúdo do arquivo"},
          "dry_run" => %{type: "boolean", description: "Padrão: false"}
        },
        required: ["csv"]
      }
    }
  end

  def run("list_body_measurements", args, user) do
    with {:ok, from, to} <- period(args["from"], args["to"]),
         {:ok, order} <- order(args["order"]),
         {:ok, limit} <- limit(args["limit"]) do
      list = BodyMetrics.list_measurements(user, from: from, to: to)
      total = length(list)
      list = if order == :desc, do: Enum.reverse(list), else: list
      list = if limit, do: Enum.take(list, limit), else: list

      ok(%{total: total, measurements: Enum.map(list, &measurement/1)})
    else
      {:error, errors} -> domain_error(errors)
    end
  end

  def run("get_body_measurement", %{"measurement_id" => id}, user) do
    case BodyMetrics.get_measurement(user, id) do
      {:ok, found} ->
        previous =
          user
          |> BodyMetrics.list_measurements()
          |> Enum.filter(&DateTime.before?(&1.measured_at, found.measured_at))
          |> List.last()

        ok(Map.put(measurement(found), :change_from_previous, change(previous, found)))

      {:error, error} ->
        domain_error(error)
    end
  end

  def run("get_body_summary", args, user) do
    with {:ok, from, to} <- period(args["from"], args["to"]),
         {:ok, keys} <- keys(args["metrics"]) do
      user
      |> BodyMetrics.list_measurements(from: from, to: to)
      |> Analysis.summary(keys)
      |> ok()
    else
      {:error, errors} -> domain_error(errors)
    end
  end

  def run("get_body_trend", args, user) do
    average? = Map.get(args, "average_7d", false)

    with {:ok, from, to} <- period(args["from"], args["to"]),
         {:ok, keys} <- keys(args["metrics"]),
         {:ok, group} <- group(args["group_by"]),
         true <- is_boolean(average?) || {:error, ["average_7d precisa ser true ou false"]} do
      all = BodyMetrics.list_measurements(user)
      visible = BodyMetrics.list_measurements(user, from: from, to: to)

      ok(%{group_by: group, points: Analysis.trend(visible, all, keys, group, average?)})
    else
      {:error, errors} -> domain_error(errors)
    end
  end

  def run("compare_body_periods", args, user) do
    with {:ok, before_from, before_to} <- required_period(args, "before"),
         {:ok, after_from, after_to} <- required_period(args, "after"),
         {:ok, keys} <- keys(args["metrics"]) do
      before = BodyMetrics.list_measurements(user, from: before_from, to: before_to)
      later = BodyMetrics.list_measurements(user, from: after_from, to: after_to)

      ok(%{
        before: %{from: before_from, to: before_to, count: length(before)},
        after: %{from: after_from, to: after_to, count: length(later)},
        metrics: Analysis.compare(before, later, keys)
      })
    else
      {:error, errors} -> domain_error(errors)
    end
  end

  def run("create_body_measurement", args, user) do
    with {:ok, measured_at} <- BodyMetrics.parse_measured_at(args["measured_at"]),
         attrs =
           Map.merge(BodyMetrics.values_from_params(args), %{
             measured_at: measured_at,
             source: @source
           }),
         {:ok, created} <- BodyMetrics.create_measurement(user, attrs) do
      ok(measurement(created))
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run("update_body_measurement", %{"measurement_id" => id} = args, user) do
    changes = BodyMetrics.values_from_params(args)

    with true <- changes != %{} || {:error, ["informe ao menos um valor para mudar"]},
         {:ok, updated} <- BodyMetrics.update_measurement(user, id, changes) do
      ok(measurement(updated))
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run("delete_body_measurement", %{"measurement_id" => id}, user) do
    case BodyMetrics.delete_measurement(user, id) do
      :ok -> ok(%{deleted: true, id: id})
      {:error, error} -> domain_error(error)
    end
  end

  def run("import_body_measurements", %{"csv" => csv} = args, user) when is_binary(csv) do
    dry_run = Map.get(args, "dry_run", false)

    with true <- is_boolean(dry_run) || {:error, ["dry_run precisa ser true ou false"]},
         {:ok, preview} <- BodyMetrics.preview_import(user, csv),
         {:ok, imported} <- if(dry_run, do: {:ok, 0}, else: import_preview(user, preview)) do
      ok(%{
        dry_run: dry_run,
        new: length(preview.new),
        imported: imported,
        already_registered: preview.existing,
        merged_same_minute: preview.merged,
        weight_only_ignored: preview.weight_only
      })
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run(_name, _args, _user), do: validation(["argumentos inválidos"])

  defp import_preview(user, preview) do
    case BodyMetrics.import_measurements(user, preview) do
      {:ok, count} -> {:ok, count}
      {:error, _} -> {:error, ["não foi possível gravar as medições"]}
    end
  end

  defp measurement(m), do: Serializer.body_measurement(m)

  defp change(nil, _current), do: nil

  defp change(previous, current) do
    Map.new(Analysis.keys(), fn key ->
      {a, b} = {Series.value(previous, key), Series.value(current, key)}
      {key, if(a && b, do: rounded(b - a))}
    end)
  end

  defp rounded(value), do: Float.round(value / 1, 2)

  defp period(from, to) do
    with {:ok, from} <- Args.date(from, nil),
         {:ok, to} <- Args.date(to, nil) do
      if from && to && Date.after?(from, to),
        do: {:error, ["o primeiro dia precisa vir antes do último"]},
        else: {:ok, from, to}
    end
  end

  defp required_period(args, prefix) do
    with {:ok, from} <- Args.required_date(args[prefix <> "_from"]),
         {:ok, to} <- Args.required_date(args[prefix <> "_to"]) do
      period(Date.to_iso8601(from), Date.to_iso8601(to))
    end
  end

  defp keys(nil), do: {:ok, Analysis.keys()}

  defp keys(names) when is_list(names) and names != [] do
    known = Map.new(Analysis.keys(), &{Atom.to_string(&1), &1})

    case Enum.reject(names, &Map.has_key?(known, &1)) do
      [] -> {:ok, Enum.map(names, &known[&1])}
      unknown -> {:error, ["métricas desconhecidas: #{Enum.map_join(unknown, ", ", &inspect/1)}"]}
    end
  end

  defp keys(_names), do: {:error, ["metrics precisa ser uma lista de métricas"]}

  defp group(nil), do: {:ok, :week}

  defp group(value) do
    case Map.fetch(@groups, value) do
      {:ok, group} -> {:ok, group}
      :error -> {:error, ["group_by precisa ser measurement, day, week ou month"]}
    end
  end

  defp order(value) when value in [nil, "asc"], do: {:ok, :asc}
  defp order("desc"), do: {:ok, :desc}
  defp order(_value), do: {:error, ["order precisa ser asc ou desc"]}

  defp limit(nil), do: {:ok, nil}
  defp limit(value) when is_integer(value) and value > 0, do: {:ok, value}
  defp limit(_value), do: {:error, ["limit precisa ser um inteiro positivo"]}
end
