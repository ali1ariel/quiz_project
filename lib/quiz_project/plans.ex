defmodule QuizProject.Plans do
  @moduledoc """
  Planos de cronômetros: sequências de cronômetros countdown em blocos
  aninhados e repetíveis. Este domínio persiste e valida; a autorização de
  dono fica com o consumidor (como em `QuizProject.Clocks`).
  """
  use Ash.Domain
  require Ash.Query

  alias QuizProject.Plans.Plan
  alias QuizProject.Plans.Sounds
  alias QuizProject.Plans.Tree

  resources do
    resource Plan
  end

  @doc "Cria um plano para a chave opaca `owner_key`."
  def create_plan(owner_key, attrs) when is_binary(owner_key) and is_map(attrs) do
    with {:ok, attrs} <- prepare(attrs) do
      Plan
      |> Ash.Changeset.for_create(:create, Map.put(attrs, :owner_key, owner_key),
        authorize?: false
      )
      |> Ash.create()
    end
  end

  @doc "Atualiza nome, descrição e árvore."
  def update_plan(%Plan{} = plan, attrs) when is_map(attrs) do
    with {:ok, attrs} <- prepare(attrs) do
      plan
      |> Ash.Changeset.for_update(:update, attrs, authorize?: false)
      |> Ash.update()
    end
  end

  def get_plan(id), do: Ash.get(Plan, id, authorize?: false)

  @doc "Planos da chave, mais recentes primeiro."
  def list_plans(owner_key) when is_binary(owner_key) do
    Plan
    |> Ash.Query.filter(owner_key == ^owner_key)
    |> Ash.Query.sort(updated_at: :desc)
    |> Ash.read!(authorize?: false)
  end

  defp prepare(attrs) do
    name = attrs |> fetch(:name) |> to_text() |> String.trim()
    description = attrs |> fetch(:description) |> to_text() |> String.trim()
    tree = attrs |> fetch(:tree) |> Tree.sanitize()

    with :ok <- validate_name(name),
         :ok <- Tree.validate_for_save(tree) do
      {:ok,
       %{name: name, description: if(description == "", do: nil, else: description), tree: tree}
       |> put_sounds(attrs)}
    end
  end

  # Só toca em `sounds` quando o chamador o enviou: salvar nome/árvore não
  # apaga o som de fim de plano. Só essa posição é do plano; as demais são
  # campos dos próprios itens da árvore.
  defp put_sounds(prepared, attrs) do
    case fetch(attrs, :sounds) do
      nil -> prepared
      sounds -> Map.put(prepared, :sounds, sounds |> Sounds.sanitize() |> Map.take(["plan"]))
    end
  end

  defp validate_name(""), do: {:error, :blank_name}

  defp validate_name(name) do
    if String.length(name) <= Tree.max_name(), do: :ok, else: {:error, :name_too_long}
  end

  defp fetch(attrs, key), do: Map.get(attrs, key) || Map.get(attrs, Atom.to_string(key))

  defp to_text(nil), do: ""
  defp to_text(text) when is_binary(text), do: text
end
