defmodule QuizProject.Plans.Tree do
  @moduledoc """
  Árvore de um plano: lista de nós com chaves em texto (como voltam do JSONB).

  Dois tipos de nó:

    * cronômetro: `id`, `kind: "timer"`, `name`, `description`, `color`, `duration_ms`
      (e, opcionais, `sound`, `mute_countdown` e `pause_at_end`)
    * bloco: `id`, `kind: "block"`, `name`, `description`, `color`, `repeat`, `children`

  Todo bloco repete (padrão 1); só há countdown, então o cronômetro não
  guarda modo. Funções puras, sem banco.
  """

  alias QuizProject.Plans.Palette
  alias QuizProject.Plans.Sounds

  @max_repeat 99
  @max_depth 5
  @max_steps 500
  @min_duration_ms 1_000
  @max_duration_ms 24 * 3_600_000
  @max_name 80
  @max_description 300

  def max_repeat, do: @max_repeat
  def max_steps, do: @max_steps
  def max_name, do: @max_name
  def max_description, do: @max_description

  def new_timer(attrs \\ %{}) do
    Map.merge(
      %{
        "id" => new_id(),
        "kind" => "timer",
        "name" => "Cronômetro",
        "description" => nil,
        "color" => "blue",
        "duration_ms" => 30_000
      },
      stringify(attrs)
    )
  end

  def new_block(attrs \\ %{}) do
    Map.merge(
      %{
        "id" => new_id(),
        "kind" => "block",
        "name" => "Bloco",
        "description" => nil,
        "color" => "slate",
        "repeat" => 1,
        "children" => []
      },
      stringify(attrs)
    )
  end

  defp new_id, do: 6 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)

  defp stringify(attrs), do: Map.new(attrs, fn {k, v} -> {to_string(k), v} end)

  # -- consulta --------------------------------------------------------------

  def find(nodes, id) do
    Enum.find_value(nodes, fn
      %{"id" => ^id} = node -> node
      %{"kind" => "block", "children" => children} -> find(children, id)
      _ -> nil
    end)
  end

  @doc "Caminho da raiz até o nó `id` (inclusive); lista vazia se não existir."
  def ancestors(nodes, id) do
    Enum.find_value(nodes, [], fn
      %{"id" => ^id} = node ->
        [node]

      %{"kind" => "block", "children" => children} = block ->
        case ancestors(children, id) do
          [] -> nil
          path -> [block | path]
        end

      _ ->
        nil
    end)
  end

  @doc "Duração de uma passada pelos nós (blocos multiplicam pela repetição)."
  def duration_ms(nodes) do
    Enum.reduce(nodes, 0, fn
      %{"kind" => "timer", "duration_ms" => ms}, acc -> acc + ms
      %{"kind" => "block"} = b, acc -> acc + b["repeat"] * duration_ms(b["children"])
    end)
  end

  @doc "Quantidade de etapas na execução (cada repetição conta)."
  def step_count(nodes) do
    Enum.reduce(nodes, 0, fn
      %{"kind" => "timer"}, acc -> acc + 1
      %{"kind" => "block"} = b, acc -> acc + b["repeat"] * step_count(b["children"])
    end)
  end

  def timer_count(nodes), do: count_kind(nodes, "timer")
  def block_count(nodes), do: count_kind(nodes, "block")

  defp count_kind(nodes, kind) do
    Enum.reduce(nodes, 0, fn node, acc ->
      own = if node["kind"] == kind, do: 1, else: 0

      case node do
        %{"kind" => "block", "children" => c} -> acc + own + count_kind(c, kind)
        _ -> acc + own
      end
    end)
  end

  # -- edição ----------------------------------------------------------------

  @doc "Substitui o nó `id` pelo que `fun` devolver (lista de 0..n nós)."
  def replace(nodes, id, fun) do
    Enum.flat_map(nodes, fn
      %{"id" => ^id} = node ->
        fun.(node)

      %{"kind" => "block", "children" => children} = block ->
        [%{block | "children" => replace(children, id, fun)}]

      node ->
        [node]
    end)
  end

  def update_node(nodes, id, fun), do: replace(nodes, id, &[fun.(&1)])

  def put_field(nodes, id, field, value), do: update_node(nodes, id, &Map.put(&1, field, value))

  def remove(nodes, id), do: replace(nodes, id, fn _ -> [] end)

  def duplicate(nodes, id), do: replace(nodes, id, fn node -> [node, reid(node)] end)

  @doc """
  Dá um id novo a todos os nós (blocos e filhos), descartando os que vieram de
  fora. Nó que não é mapa passa intacto: a validação o recusa depois.
  """
  def regenerate_ids(nodes) when is_list(nodes) do
    Enum.map(nodes, fn
      %{"children" => children} = node when is_list(children) ->
        node |> Map.put("id", new_id()) |> Map.put("children", regenerate_ids(children))

      %{} = node ->
        Map.put(node, "id", new_id())

      other ->
        other
    end)
  end

  def regenerate_ids(other), do: other

  defp reid(%{"kind" => "block", "children" => children} = node) do
    %{node | "id" => new_id(), "children" => Enum.map(children, &reid/1)}
  end

  defp reid(node), do: %{node | "id" => new_id()}

  @doc "Acrescenta `node` ao fim da raiz (`parent_id` nil) ou de um bloco."
  def append(nodes, nil, node), do: nodes ++ [node]

  def append(nodes, parent_id, node) do
    update_node(nodes, parent_id, fn
      %{"kind" => "block"} = block -> %{block | "children" => block["children"] ++ [node]}
      other -> other
    end)
  end

  @doc "Envolve o nó num bloco novo (repetição 1) que herda nome e cor dele."
  def wrap(nodes, id) do
    replace(nodes, id, fn node ->
      [new_block(%{"name" => node["name"], "color" => node["color"], "children" => [node]})]
    end)
  end

  @doc "Desfaz o bloco: os filhos sobem para o nível de cima."
  def unwrap(nodes, id) do
    replace(nodes, id, fn
      %{"kind" => "block", "children" => children} -> children
      node -> [node]
    end)
  end

  @doc "Move o nó uma posição dentro do mesmo nível (`:up` ou `:down`)."
  def move(nodes, id, dir) when dir in [:up, :down] do
    case Enum.find_index(nodes, &(&1["id"] == id)) do
      nil ->
        Enum.map(nodes, fn
          %{"kind" => "block", "children" => c} = b -> %{b | "children" => move(c, id, dir)}
          node -> node
        end)

      index ->
        target = if dir == :up, do: index - 1, else: index + 1

        if target < 0 or target >= length(nodes) do
          nodes
        else
          node = Enum.at(nodes, index)
          nodes |> List.delete_at(index) |> List.insert_at(target, node)
        end
    end
  end

  @doc "Soma `delta` à repetição do bloco, entre 1 e o máximo."
  def bump_repeat(nodes, id, delta) do
    update_node(nodes, id, fn
      %{"kind" => "block", "repeat" => r} = block ->
        %{block | "repeat" => min(@max_repeat, max(1, r + delta))}

      other ->
        other
    end)
  end

  # -- validação -------------------------------------------------------------

  @doc "Limites estruturais; vale também durante a edição."
  def validate(nodes) when is_list(nodes) do
    with :ok <- validate_nodes(nodes, 1),
         :ok <- check(step_count(nodes) <= @max_steps, :too_many_steps) do
      check(duration_ms(nodes) <= @max_duration_ms, :too_long)
    end
  end

  def validate(_), do: {:error, :invalid_tree}

  @doc "Regras de salvamento: nomes preenchidos, ao menos um cronômetro e sem bloco vazio."
  def validate_for_save(nodes) do
    with :ok <- validate(nodes),
         :ok <- check(timer_count(nodes) > 0, :no_timers) do
      validate_complete(nodes)
    end
  end

  defp validate_nodes(nodes, depth) do
    Enum.reduce_while(nodes, :ok, fn node, :ok ->
      case validate_node(node, depth) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  defp validate_node(%{"kind" => "timer"} = node, _depth) do
    with :ok <- check(is_binary(node["id"]), :invalid_tree),
         :ok <- check(Map.get(node, "mode", "countdown") == "countdown", :countup_not_allowed),
         :ok <- check(Palette.valid?(node["color"]), :invalid_color),
         :ok <-
           check(
             is_binary(node["name"]) and String.length(node["name"]) <= @max_name,
             :name_too_long
           ),
         :ok <- check(description_ok?(node["description"]), :description_too_long),
         :ok <- check(sound_ok?(node["sound"]), :invalid_sound),
         :ok <- check(node["mute_countdown"] in [nil, true, false], :invalid_tree),
         :ok <- check(node["pause_at_end"] in [nil, true, false], :invalid_tree) do
      check(
        is_integer(node["duration_ms"]) and node["duration_ms"] >= @min_duration_ms and
          node["duration_ms"] <= @max_duration_ms,
        :invalid_duration
      )
    end
  end

  defp validate_node(%{"kind" => "block"} = node, depth) do
    with :ok <- check(is_binary(node["id"]), :invalid_tree),
         :ok <- check(depth <= @max_depth, :too_deep),
         :ok <- check(Palette.valid?(node["color"]), :invalid_color),
         :ok <-
           check(
             is_binary(node["name"]) and String.length(node["name"]) <= @max_name,
             :name_too_long
           ),
         :ok <- check(description_ok?(node["description"]), :description_too_long),
         :ok <- check(sound_ok?(node["sound"]), :invalid_sound),
         :ok <-
           check(is_integer(node["repeat"]) and node["repeat"] in 1..@max_repeat, :invalid_repeat),
         :ok <- check(is_list(node["children"]), :invalid_tree) do
      validate_nodes(node["children"], depth + 1)
    end
  end

  defp validate_node(_, _), do: {:error, :invalid_tree}

  defp validate_complete(nodes) do
    Enum.reduce_while(nodes, :ok, fn node, :ok ->
      result =
        cond do
          String.trim(node["name"]) == "" -> {:error, :blank_name}
          node["kind"] == "block" and node["children"] == [] -> {:error, :empty_block}
          node["kind"] == "block" -> validate_complete(node["children"])
          true -> :ok
        end

      if result == :ok, do: {:cont, :ok}, else: {:halt, result}
    end)
  end

  defp sound_ok?(nil), do: true
  defp sound_ok?(sound), do: is_binary(sound) and Sounds.valid?(sound)

  defp description_ok?(nil), do: true
  defp description_ok?(text), do: is_binary(text) and String.length(text) <= @max_description

  defp check(true, _), do: :ok
  defp check(false, error), do: {:error, error}

  # -- normalização ----------------------------------------------------------

  @doc "Mantém só os campos conhecidos e normaliza textos (vazio vira nil)."
  def sanitize(nodes) when is_list(nodes), do: Enum.map(nodes, &sanitize_node/1)
  def sanitize(_), do: []

  defp sanitize_node(%{"kind" => "block"} = node) do
    %{
      "id" => node["id"],
      "kind" => "block",
      "name" => clean(node["name"]) || "",
      "description" => clean(node["description"]),
      "color" => node["color"],
      "repeat" => node["repeat"],
      "children" => sanitize(node["children"])
    }
    |> put_sound(node["sound"])
  end

  defp sanitize_node(%{"kind" => "timer"} = node) do
    base = %{
      "id" => node["id"],
      "kind" => "timer",
      "name" => clean(node["name"]) || "",
      "description" => clean(node["description"]),
      "color" => node["color"],
      "duration_ms" => node["duration_ms"]
    }

    base =
      base
      |> put_sound(node["sound"])
      |> put_mute_countdown(node["mute_countdown"])
      |> put_pause_at_end(node["pause_at_end"])

    if Map.has_key?(node, "mode"), do: Map.put(base, "mode", node["mode"]), else: base
  end

  defp sanitize_node(other), do: other

  # Som escolhido para o fim do item; ausente (ou desconhecido) = padrão da posição.
  defp put_sound(map, sound) do
    if is_binary(sound) and Sounds.valid?(sound), do: Map.put(map, "sound", sound), else: map
  end

  # Só `true` é guardado: ausente = o cronômetro faz a contagem dos 3 últimos segundos.
  defp put_mute_countdown(map, true), do: Map.put(map, "mute_countdown", true)
  defp put_mute_countdown(map, _), do: map

  # Só `true` é guardado: ausente = a execução emenda no próximo cronômetro.
  defp put_pause_at_end(map, true), do: Map.put(map, "pause_at_end", true)
  defp put_pause_at_end(map, _), do: map

  defp clean(text) when is_binary(text) do
    case String.trim(text) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp clean(_), do: nil
end
