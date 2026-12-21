defmodule QuizProject.Plans do
  @moduledoc """
  Planos de cronômetros: sequências de cronômetros countdown em blocos
  aninhados e repetíveis. Este domínio persiste e valida; a autorização de
  dono fica com o consumidor (como em `QuizProject.Clocks`).
  """
  use Ash.Domain
  require Ash.Query

  alias QuizProject.Plans.Notifier
  alias QuizProject.Plans.Plan
  alias QuizProject.Plans.Sounds
  alias QuizProject.Plans.Tree

  resources do
    resource Plan
  end

  @doc """
  Cria um plano para a chave opaca `owner_key`. Com `template: true` ele nasce
  como template (modelo imutável).
  """
  def create_plan(owner_key, attrs) when is_binary(owner_key) and is_map(attrs) do
    with {:ok, prepared} <- prepare(attrs) do
      params =
        prepared
        |> Map.put(:owner_key, owner_key)
        |> Map.put(:template, fetch(attrs, :template) == true)

      Plan
      |> Ash.Changeset.for_create(:create, params, authorize?: false)
      |> Ash.create()
      |> broadcast_saved()
    end
  end

  @doc """
  Atualiza nome, descrição, árvore e sons. Um template nunca é editável:
  devolve `{:error, :template_readonly}`. Um plano arquivado também não:
  `{:error, :archived}`.
  """
  def update_plan(%Plan{template: true}, _attrs), do: {:error, :template_readonly}
  def update_plan(%Plan{archived_at: %DateTime{}}, _attrs), do: {:error, :archived}

  def update_plan(%Plan{} = plan, attrs) when is_map(attrs) do
    with {:ok, attrs} <- prepare(attrs) do
      plan
      |> Ash.Changeset.for_update(:update, attrs, authorize?: false)
      |> Ash.update()
      |> broadcast_saved()
    end
  end

  @doc """
  Muda só nome e descrição. É a única edição que um template aceita; vale também
  para um plano comum, mas lá o caminho normal é `update_plan/2`.
  """
  def update_details(%Plan{archived_at: %DateTime{}}, _attrs), do: {:error, :archived}

  def update_details(%Plan{} = plan, attrs) when is_map(attrs) do
    name = attrs |> fetch(:name) |> to_text() |> String.trim()
    description = attrs |> fetch(:description) |> to_text() |> String.trim()

    with :ok <- validate_name(name),
         :ok <- validate_description(description) do
      plan
      |> Ash.Changeset.for_update(
        :update_details,
        %{name: name, description: if(description == "", do: nil, else: description)},
        authorize?: false
      )
      |> Ash.update()
      |> broadcast_saved()
    end
  end

  @doc """
  Arquiva o plano: ele some das listas, mas as execuções e o histórico ficam.
  Os outros aparelhos do dono recebem `{:plan_archived, plan}`.
  """
  def archive_plan(%Plan{} = plan) do
    case plan |> Ash.Changeset.for_update(:archive, %{}, authorize?: false) |> Ash.update() do
      {:ok, archived} = result ->
        Notifier.broadcast_archived(archived)
        result

      error ->
        error
    end
  end

  @doc "Desarquiva: o plano volta às listas (e aparece nos outros aparelhos)."
  def unarchive_plan(%Plan{} = plan) do
    plan
    |> Ash.Changeset.for_update(:unarchive, %{}, authorize?: false)
    |> Ash.update()
    |> broadcast_saved()
  end

  defp broadcast_saved({:ok, plan} = result) do
    Notifier.broadcast_saved(plan)
    result
  end

  defp broadcast_saved(error), do: error

  @doc """
  Nome de uma cópia. Só muda em caso de conflito: se nenhum plano do dono tem
  esse nome, ele fica como está. Se tem, vira `"<nome> - Copia x"`, com x
  começando em 1 e sendo o menor número ainda livre; um sufixo `- Copia n` que o
  nome já tenha é trocado, não empilhado. Nome em branco continua em branco (a
  validação de salvar reclama).
  """
  def copy_name(owner_key, name) when is_binary(owner_key) and is_binary(name) do
    name = String.trim(name)
    taken = owner_key |> list_plans() |> MapSet.new(& &1.name)

    cond do
      name == "" ->
        ""

      not MapSet.member?(taken, name) ->
        name

      true ->
        base = name |> String.replace(~r/ - Copia \d+$/, "") |> String.trim()

        Stream.iterate(1, &(&1 + 1))
        |> Stream.map(&suffixed(base, &1))
        |> Enum.find(&(not MapSet.member?(taken, &1)))
    end
  end

  # Corta o nome-base para o total caber no limite de nome do plano.
  defp suffixed(base, n) do
    suffix = " - Copia #{n}"
    String.slice(base, 0, Tree.max_name() - String.length(suffix)) <> suffix
  end

  def get_plan(id), do: Ash.get(Plan, id, authorize?: false)

  @doc "O plano está arquivado? Arquivado só pode ser visto e desarquivado."
  def archived?(%Plan{archived_at: at}), do: not is_nil(at)

  @doc "Planos arquivados da chave, os arquivados há menos tempo primeiro."
  def list_archived_plans(owner_key) when is_binary(owner_key) do
    Plan
    |> Ash.Query.filter(owner_key == ^owner_key and not is_nil(archived_at))
    |> Ash.Query.sort(archived_at: :desc)
    |> Ash.read!(authorize?: false)
  end

  @doc "Planos da chave (sem os arquivados), mais recentes primeiro."
  def list_plans(owner_key) when is_binary(owner_key) do
    Plan
    |> Ash.Query.filter(owner_key == ^owner_key and is_nil(archived_at))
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

  defp validate_description(description) do
    if String.length(description) <= Tree.max_description(),
      do: :ok,
      else: {:error, :description_too_long}
  end

  defp validate_name(""), do: {:error, :blank_name}

  defp validate_name(name) do
    if String.length(name) <= Tree.max_name(), do: :ok, else: {:error, :name_too_long}
  end

  defp fetch(attrs, key), do: Map.get(attrs, key) || Map.get(attrs, Atom.to_string(key))

  defp to_text(nil), do: ""
  defp to_text(text) when is_binary(text), do: text
end
