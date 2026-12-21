defmodule QuizProject.Routines do
  @moduledoc """
  Rotinas: pacotes de contexto (instruções + associações) que uma IA via MCP
  ou o usuário segue. Este domínio só guarda e valida; o que a rotina "faz"
  fica por conta de quem a lê.
  """
  use Ash.Domain
  require Ash.Query

  alias QuizProject.Accounts.User
  alias QuizProject.AdaptiveStudy
  alias QuizProject.Plans
  alias QuizProject.Priorities
  alias QuizProject.Quizzes
  alias QuizProject.Routines.Association
  alias QuizProject.Routines.Routine

  resources do
    resource Routine
    resource Association
  end

  @targets [:plan, :item, :category, :material, :quiz]

  @doc "Rotinas do usuário, em ordem de nome, com as associações carregadas."
  def list_routines(%User{id: user_id}) do
    Routine
    |> Ash.Query.filter(user_id == ^user_id)
    |> Ash.Query.sort(name: :asc)
    |> Ash.Query.load(associations: association_query())
    |> Ash.read!(authorize?: false)
  end

  @doc "Busca uma rotina do usuário, com as associações carregadas."
  def get_routine(id, %User{id: user_id}) do
    Routine
    |> Ash.Query.filter(id == ^id and user_id == ^user_id)
    |> Ash.Query.load(associations: association_query())
    |> Ash.read_one(authorize?: false)
    |> case do
      {:ok, %Routine{} = routine} -> {:ok, routine}
      {:ok, nil} -> {:error, :not_found}
      {:error, _} -> {:error, :not_found}
    end
  end

  def create_routine(%User{id: user_id}, attrs) do
    Routine
    |> Ash.Changeset.for_create(:create, Map.put(attrs, :user_id, user_id), authorize?: false)
    |> Ash.create()
  end

  def update_routine(%Routine{} = routine, %User{} = user, attrs) do
    with :ok <- authorize(routine, user) do
      routine
      |> Ash.Changeset.for_update(:update, attrs, authorize?: false)
      |> Ash.update()
    end
  end

  def delete_routine(%Routine{} = routine, %User{} = user) do
    with :ok <- authorize(routine, user) do
      Ash.destroy(routine, authorize?: false)
    end
  end

  @doc """
  Rotinas do usuário que usam o plano, cada uma com a descrição da associação:
  `[%{routine: routine, description: texto}]`.
  """
  def list_routines_for_plan(plan_id, %User{id: user_id}) do
    Association
    |> Ash.Query.filter(plan_id == ^plan_id and routine.user_id == ^user_id)
    |> Ash.Query.load(:routine)
    |> Ash.read!(authorize?: false)
    |> Enum.map(&%{routine: &1.routine, description: &1.description})
    |> Enum.sort_by(& &1.routine.name)
  end

  @doc "Converte o tipo recebido como texto (ex.: do MCP) sem criar átomos novos."
  def parse_type(type) when is_atom(type) and type in [:plan, :priority, :category, :book, :quiz],
    do: {:ok, type}

  def parse_type(type) when is_binary(type) do
    case Enum.find(Association.types(), &(Atom.to_string(&1) == type)) do
      nil -> :error
      found -> {:ok, found}
    end
  end

  def parse_type(_type), do: :error

  @doc """
  Cria a rotina e suas associações de uma vez, tudo ou nada. Cada associação é
  `%{type: atom, target_id: id | nil, description: texto}`.
  """
  def create_routine_with_associations(%User{} = user, attrs, associations) do
    with :ok <- authorize_associations(associations, user),
         {:ok, routine} <- create_routine(user, attrs) do
      case add_all(routine, user, associations) do
        :ok ->
          {:ok, routine}

        {:error, reason} ->
          Ash.destroy(routine, authorize?: false)
          {:error, reason}
      end
    end
  end

  # Confere o dono dos alvos antes de criar qualquer coisa, para o caso comum
  # de falha não chegar a deixar rotina pela metade.
  defp authorize_associations(associations, user) do
    Enum.reduce_while(associations, :ok, fn item, :ok ->
      attrs = if item[:target_id], do: %{target_key(item.type) => item.target_id}, else: %{}

      case authorize_targets(attrs, user) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  defp add_all(routine, user, associations) do
    Enum.reduce_while(associations, :ok, fn %{type: type} = item, :ok ->
      attrs =
        %{type: type, description: item.description}
        |> then(fn base ->
          if item[:target_id], do: Map.put(base, target_key(type), item.target_id), else: base
        end)

      case add_association(routine, user, attrs) do
        {:ok, _} -> {:cont, :ok}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  @doc """
  Acrescenta uma associação ao fim da rotina. `attrs` leva `:type`,
  `:description` e, opcionalmente, o alvo na chave do tipo (`:plan_id`,
  `:item_id`, `:category_id`, `:material_id` ou `:quiz_id`). O alvo precisa ser
  do próprio usuário.
  """
  def add_association(%Routine{} = routine, %User{} = user, attrs) do
    with :ok <- authorize(routine, user),
         :ok <- authorize_targets(attrs, user) do
      position = routine |> existing_associations() |> length()

      attrs =
        attrs
        |> Map.put(:routine_id, routine.id)
        |> Map.put(:position, position)

      Association
      |> Ash.Changeset.for_create(:create, attrs, authorize?: false)
      |> Ash.create()
    end
  end

  def remove_association(association_id, %User{} = user) do
    with {:ok, %Association{} = association} <-
           Ash.get(Association, association_id, authorize?: false, load: [:routine]),
         :ok <- authorize(association.routine, user) do
      Ash.destroy(association, authorize?: false)
    else
      {:error, :unauthorized} = error -> error
      _ -> {:error, :not_found}
    end
  end

  @doc "Nome do alvo de uma associação carregada, ou `nil` se for um slot aberto."
  def target_name(%Association{plan: %{name: name}}), do: name
  def target_name(%Association{item: %{title: title}}), do: title
  def target_name(%Association{category: %{name: name}}), do: name
  def target_name(%Association{material: %{title: title}}), do: title

  def target_name(%Association{quiz: %{versions: [latest | _]}}),
    do: latest.name || "Quiz sem nome"

  def target_name(%Association{quiz: %{}}), do: "Quiz sem nome"
  def target_name(%Association{}), do: nil

  @doc "Chave de alvo (`:plan_id`...) que cada tipo de associação usa."
  def target_key(:plan), do: :plan_id
  def target_key(:priority), do: :item_id
  def target_key(:category), do: :category_id
  def target_key(:book), do: :material_id
  def target_key(:quiz), do: :quiz_id

  @doc "Opções `{rótulo, id}` do que o usuário pode escolher como alvo de um tipo."
  def target_options(:plan, %User{id: id}),
    do: "user:#{id}" |> Plans.list_plans() |> Enum.map(&{&1.name, &1.id})

  def target_options(:priority, %User{} = user) do
    categories = user |> Priorities.list_categories() |> Map.new(&{&1.id, &1.name})

    user
    |> Priorities.list_items_including_general()
    |> Enum.map(fn item ->
      {"#{Map.get(categories, item.category_id, "—")} › #{item.title}", item.id}
    end)
  end

  def target_options(:category, %User{} = user),
    do: user |> Priorities.list_categories() |> Enum.map(&{&1.name, &1.id})

  def target_options(:book, %User{} = user),
    do: user |> AdaptiveStudy.list_books() |> Enum.map(&{&1.title, &1.id})

  def target_options(:quiz, %User{} = user) do
    user
    |> Quizzes.list_created()
    |> Enum.map(fn quiz ->
      {case quiz.versions do
         [latest | _] -> latest.name || "Quiz sem nome"
         _ -> "Quiz sem nome"
       end, quiz.id}
    end)
  end

  defp association_query do
    Association
    |> Ash.Query.sort(position: :asc, inserted_at: :asc)
    |> Ash.Query.load([:plan, :category, :material, item: :category, quiz: :versions])
  end

  defp existing_associations(routine) do
    Association |> Ash.Query.filter(routine_id == ^routine.id) |> Ash.read!(authorize?: false)
  end

  defp authorize(%{user_id: user_id}, %User{id: user_id}), do: :ok
  defp authorize(_resource, _user), do: {:error, :unauthorized}

  # Cada chave de alvo precisa apontar para algo do próprio usuário — sem
  # isso um id de outra conta entraria como associação válida.
  defp authorize_targets(attrs, user) do
    Enum.reduce_while(@targets, :ok, fn key, :ok ->
      case Map.get(attrs, target_attr(key)) do
        nil -> {:cont, :ok}
        "" -> {:cont, :ok}
        id -> if owned?(key, id, user), do: {:cont, :ok}, else: {:halt, {:error, :unauthorized}}
      end
    end)
  end

  defp target_attr(:plan), do: :plan_id
  defp target_attr(:item), do: :item_id
  defp target_attr(:category), do: :category_id
  defp target_attr(:material), do: :material_id
  defp target_attr(:quiz), do: :quiz_id

  defp owned?(:plan, id, %User{id: user_id}) do
    owner_key = "user:#{user_id}"

    case Plans.get_plan(id) do
      {:ok, %{owner_key: ^owner_key}} -> true
      _ -> false
    end
  end

  defp owned?(:item, id, user), do: match?({:ok, _}, Priorities.get_item(id, user))

  defp owned?(:category, id, user) do
    match?({:ok, _}, Priorities.get_category(id, user))
  end

  defp owned?(:material, id, user), do: match?({:ok, _}, AdaptiveStudy.get_material(id, user))

  defp owned?(:quiz, id, user), do: match?({:ok, _}, Quizzes.get_owned_quiz(id, user))
end
