defmodule QuizProjectWeb.Mcp.RoutineTools do
  @moduledoc """
  Ferramentas MCP de rotinas (`QuizProject.Routines`). Uma rotina é um
  roteiro (`instructions`) mais associações; cada associação aponta para um
  plano, prioridade, categoria, livro ou quiz — ou fica como espaço aberto,
  que quem executa a rotina preenche. A resposta traz o alvo de cada
  associação já detalhado e, nos espaços abertos, qual ferramenta usar para
  descobrir o id.
  """

  import QuizProjectWeb.Mcp.Result

  alias QuizProject.Priorities
  alias QuizProject.Routines
  alias QuizProjectWeb.Api.Serializer

  @write_scope "routines:write"

  @how_to_fill %{
    plan: "list_plans (ou import_plan para criar um)",
    priority: "list_categories (cada categoria traz suas prioridades)",
    category: "list_categories",
    book: "list_books",
    quiz: "list_quizzes"
  }

  @association_schema %{
    type: "object",
    properties: %{
      "type" => %{
        type: "string",
        enum: ["plan", "priority", "category", "book", "quiz"],
        description: "O que está sendo associado"
      },
      "target_id" => %{
        type: "string",
        description:
          "ID do alvo (plano, prioridade, categoria, livro ou quiz, conforme o tipo). " <>
            "Omita para deixar um espaço aberto, a ser preenchido na hora de executar a rotina."
      },
      "description" => %{
        type: "string",
        description: "Para que serve esta associação (até 200 caracteres)"
      }
    },
    required: ["type", "description"]
  }

  def definitions do
    %{
      "list_routines" => %{
        description:
          "Lista as rotinas do usuário com instruções e associações. Cada associação traz o " <>
            "alvo detalhado (plano, prioridade, categoria, livro ou quiz) ou, se for um " <>
            "espaço aberto, a ferramenta que descobre o id para preenchê-lo.",
        scope: nil,
        properties: %{},
        required: []
      },
      "get_routine" => %{
        description: "Uma rotina com instruções e associações detalhadas.",
        scope: nil,
        properties: %{"routine_id" => %{type: "string", description: "ID da rotina"}},
        required: ["routine_id"]
      },
      "create_routine" => %{
        description:
          "Cria uma rotina, opcionalmente já com as associações (tudo ou nada). As instruções " <>
            "são o roteiro em linguagem natural que quem executar a rotina deve seguir.",
        scope: @write_scope,
        properties: %{
          "name" => %{type: "string", description: "Nome da rotina (até 80 caracteres)"},
          "instructions" => %{
            type: "string",
            description: "Roteiro em texto livre (até 2000 caracteres)"
          },
          "associations" => %{type: "array", items: @association_schema}
        },
        required: ["name"]
      },
      "update_routine" => %{
        description: "Altera nome e/ou instruções de uma rotina. Não mexe nas associações.",
        scope: @write_scope,
        properties: %{
          "routine_id" => %{type: "string", description: "ID da rotina"},
          "name" => %{type: "string", description: "Novo nome"},
          "instructions" => %{type: "string", description: "Novas instruções"}
        },
        required: ["routine_id"]
      },
      "delete_routine" => %{
        description: "Apaga uma rotina e suas associações. Não apaga o que ela apontava.",
        scope: @write_scope,
        properties: %{"routine_id" => %{type: "string", description: "ID da rotina"}},
        required: ["routine_id"]
      },
      "add_routine_association" => %{
        description: "Acrescenta uma associação ao fim de uma rotina.",
        scope: @write_scope,
        properties:
          Map.put(@association_schema.properties, "routine_id", %{
            type: "string",
            description: "ID da rotina"
          }),
        required: ["routine_id", "type", "description"]
      },
      "remove_routine_association" => %{
        description: "Remove uma associação de uma rotina. Não apaga o alvo.",
        scope: @write_scope,
        properties: %{"association_id" => %{type: "string", description: "ID da associação"}},
        required: ["association_id"]
      }
    }
  end

  def run("list_routines", _args, user) do
    ok(%{routines: user |> Routines.list_routines() |> Enum.map(&routine/1)})
  end

  def run("get_routine", %{"routine_id" => id}, user) do
    case Routines.get_routine(id, user) do
      {:ok, routine} -> ok(routine(routine))
      {:error, error} -> domain_error(error)
    end
  end

  def run("create_routine", %{"name" => name} = args, user) do
    with {:ok, associations} <- parse_associations(Map.get(args, "associations", [])),
         attrs = %{name: String.trim(name), instructions: Map.get(args, "instructions", "")},
         {:ok, created} <- Routines.create_routine_with_associations(user, attrs, associations),
         {:ok, routine} <- Routines.get_routine(created.id, user) do
      ok(routine(routine))
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run("update_routine", %{"routine_id" => id} = args, user) do
    attrs =
      args
      |> Map.take(["name", "instructions"])
      |> Map.new(fn {k, v} -> {String.to_existing_atom(k), v} end)

    with {:ok, routine} <- Routines.get_routine(id, user),
         {:ok, _} <- Routines.update_routine(routine, user, attrs),
         {:ok, reloaded} <- Routines.get_routine(id, user) do
      ok(routine(reloaded))
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run("delete_routine", %{"routine_id" => id}, user) do
    with {:ok, routine} <- Routines.get_routine(id, user),
         :ok <- Routines.delete_routine(routine, user) do
      ok(%{deleted: true, id: id})
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run("add_routine_association", %{"routine_id" => id} = args, user) do
    with {:ok, [association]} <- parse_associations([args]),
         {:ok, routine} <- Routines.get_routine(id, user),
         {:ok, _} <- add(routine, user, association),
         {:ok, reloaded} <- Routines.get_routine(id, user) do
      ok(routine(reloaded))
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run("remove_routine_association", %{"association_id" => id}, user) do
    case Routines.remove_association(id, user) do
      :ok -> ok(%{deleted: true, id: id})
      {:error, error} -> domain_error(error)
    end
  end

  def run(_name, _args, _user), do: validation(["argumentos inválidos"])

  defp add(routine, user, %{type: type} = association) do
    attrs = %{type: type, description: association.description}

    attrs =
      if association.target_id,
        do: Map.put(attrs, Routines.target_key(type), association.target_id),
        else: attrs

    Routines.add_association(routine, user, attrs)
  end

  defp parse_associations(list) when is_list(list) do
    results = Enum.map(list, &parse_association/1)

    case Enum.find(results, &match?({:error, _}, &1)) do
      nil -> {:ok, Enum.map(results, fn {:ok, association} -> association end)}
      {:error, _} = error -> error
    end
  end

  defp parse_associations(_other), do: {:error, ["associations precisa ser uma lista"]}

  defp parse_association(%{"type" => type, "description" => description} = item)
       when is_binary(description) do
    case Routines.parse_type(type) do
      {:ok, parsed} ->
        {:ok,
         %{
           type: parsed,
           description: String.trim(description),
           target_id: blank(item["target_id"])
         }}

      :error ->
        {:error, ["tipo de associação inválido: #{inspect(type)}"]}
    end
  end

  defp parse_association(_item), do: {:error, ["cada associação precisa de type e description"]}

  defp blank(value) when value in [nil, ""], do: nil
  defp blank(value), do: value

  defp routine(routine) do
    %{
      id: routine.id,
      name: routine.name,
      instructions: routine.instructions,
      associations: Enum.map(routine.associations, &association/1),
      inserted_at: datetime(routine.inserted_at),
      updated_at: datetime(routine.updated_at)
    }
  end

  defp association(association) do
    target = target(association)

    %{
      id: association.id,
      type: to_string(association.type),
      description: association.description,
      position: association.position,
      open_slot: is_nil(target),
      target: target,
      how_to_fill: if(is_nil(target), do: Map.fetch!(@how_to_fill, association.type))
    }
  end

  defp target(%{plan: %{} = plan}), do: Serializer.plan(plan)

  defp target(%{item: %{} = item}) do
    {:percent, percent} = Priorities.progress_for_item(item)

    %{
      id: item.id,
      title: item.title,
      item_type: to_string(item.item_type),
      general: item.general,
      progress_percent: percent,
      category: %{id: item.category.id, name: item.category.name}
    }
  end

  defp target(%{category: %{} = category}), do: %{id: category.id, name: category.name}

  defp target(%{material: %{} = material}) do
    %{
      id: material.id,
      title: material.title,
      format: to_string(material.format),
      status: material.status
    }
  end

  defp target(%{quiz: %{} = quiz}), do: Serializer.quiz(quiz)
  defp target(_association), do: nil
end
