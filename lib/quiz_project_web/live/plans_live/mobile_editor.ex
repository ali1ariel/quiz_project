defmodule QuizProjectWeb.PlansLive.MobileEditor do
  @moduledoc """
  Edição no celular: um nível por vez. A raiz (ou o bloco aberto) lista seus
  itens; blocos aparecem como dropdowns só de leitura e abrem em "Editar";
  tocar num cronômetro abre a folha inferior de edição.
  """
  use QuizProjectWeb, :html

  alias QuizProject.Plans.Tree
  import QuizProjectWeb.PlansLive.Components
  import QuizProjectWeb.PlansLive.EditParts

  attr :nodes, :list, required: true
  attr :focus_id, :string, default: nil
  attr :selected_id, :string, default: nil
  attr :collapsed, :any, required: true
  attr :colors, :list, required: true

  def mobile_level(assigns) do
    trail = if assigns.focus_id, do: Tree.ancestors(assigns.nodes, assigns.focus_id), else: []
    focus = List.last(trail)

    assigns =
      assign(assigns,
        focus: focus,
        children: if(focus, do: focus["children"], else: assigns.nodes),
        parent_id: parent_id(trail),
        trail_text: Enum.map_join(["Plano" | Enum.map(trail, & &1["name"])], " › ", & &1)
      )

    ~H"""
    <div
      id="plan-level"
      class="space-y-3 rounded-2xl border border-base-300 bg-base-100 p-3 shadow-sm"
    >
      <div :if={@focus} class="space-y-3">
        <div class="flex items-center gap-2">
          <button
            id="level-back"
            type="button"
            phx-click="focus"
            phx-value-id={@parent_id}
            aria-label="Voltar um nível"
            class="grid size-11 shrink-0 place-items-center rounded-xl border border-base-300"
          >
            <.icon name="hero-arrow-left" class="size-5" />
          </button>
          <div class="min-w-0 flex-1">
            <p id="level-trail" class="truncate text-xs opacity-70">{@trail_text}</p>
            <input
              id={"name-#{@focus["id"]}"}
              name={"nodes[#{@focus["id"]}][name]"}
              value={@focus["name"]}
              maxlength={Tree.max_name()}
              aria-label="Nome do bloco"
              autocomplete="off"
              class="block w-full border-0 border-b border-base-300 bg-transparent py-1 text-lg font-bold outline-none focus:border-primary"
            />
          </div>
          <.node_menu node={@focus} colors={@colors} />
        </div>
        <input
          id={"description-#{@focus["id"]}"}
          name={"nodes[#{@focus["id"]}][description]"}
          value={@focus["description"]}
          maxlength={Tree.max_description()}
          placeholder="Descrição (opcional)"
          aria-label="Descrição do bloco"
          autocomplete="off"
          class="h-11 w-full rounded-xl border border-base-300 bg-base-100 px-3 text-sm"
        />
        <div
          class="flex items-center justify-between rounded-xl border border-base-300 px-3 py-2"
          style={block_style(@focus["color"])}
        >
          <span class="text-sm font-semibold">Repetir este bloco</span>
          <div class="flex items-center gap-2">
            <button
              id={"repeat-dec-#{@focus["id"]}"}
              type="button"
              phx-click="repeat"
              phx-value-id={@focus["id"]}
              phx-value-step="dec"
              aria-label="Diminuir repetições"
              class="size-11 rounded-xl border border-base-300 bg-base-100 text-lg"
            >
              −
            </button>
            <b id={"repeat-#{@focus["id"]}"} class="w-7 text-center text-lg tabular-nums">
              {@focus["repeat"]}
            </b>
            <button
              id={"repeat-inc-#{@focus["id"]}"}
              type="button"
              phx-click="repeat"
              phx-value-id={@focus["id"]}
              phx-value-step="inc"
              aria-label="Aumentar repetições"
              class="size-11 rounded-xl border border-base-300 bg-base-100 text-lg"
            >
              +
            </button>
          </div>
        </div>
      </div>

      <p :if={@children == []} id="level-empty" class="py-1 text-sm opacity-70">
        Nada neste nível ainda.
      </p>
      <.level_item
        :for={node <- @children}
        node={node}
        selected_id={@selected_id}
        collapsed={@collapsed}
        colors={@colors}
      />
      <.add_buttons parent={@focus_id || ""} />
    </div>
    """
  end

  defp parent_id([]), do: ""
  defp parent_id([_]), do: ""
  defp parent_id(trail), do: trail |> Enum.at(-2) |> Map.fetch!("id")

  attr :node, :map, required: true
  attr :selected_id, :string, default: nil
  attr :collapsed, :any, required: true
  attr :colors, :list, required: true

  defp level_item(%{node: %{"kind" => "block"}} = assigns) do
    assigns = assign(assigns, :open?, not MapSet.member?(assigns.collapsed, assigns.node["id"]))

    ~H"""
    <div
      id={"node-#{@node["id"]}"}
      class="rounded-xl border border-base-300"
      style={block_style(@node["color"])}
    >
      <div class="flex items-center gap-2 px-3 pt-2">
        <button
          id={"toggle-#{@node["id"]}"}
          type="button"
          phx-click="toggle"
          phx-value-id={@node["id"]}
          aria-expanded={to_string(@open?)}
          class="flex min-h-11 min-w-0 flex-1 items-center gap-2 text-left"
        >
          <.icon
            name={if(@open?, do: "hero-chevron-down", else: "hero-chevron-right")}
            class="size-3.5 shrink-0 opacity-70"
          />
          <span class="truncate font-semibold">{@node["name"]}</span>
          <.repeat_pill repeat={@node["repeat"]} color={@node["color"]} />
        </button>
        <button
          id={"open-#{@node["id"]}"}
          type="button"
          phx-click="focus"
          phx-value-id={@node["id"]}
          class="h-10 rounded-xl border border-primary/40 bg-primary/10 px-3 text-sm font-semibold text-primary"
        >
          Editar
        </button>
        <.node_menu node={@node} colors={@colors} />
      </div>
      <p :if={@node["description"]} class="px-3 pb-1 pl-8 text-xs opacity-70">
        {@node["description"]}
      </p>
      <div :if={@open?} class="mx-3 mb-3 ml-5 space-y-1 border-l-2 border-base-content/15 pl-3 pt-1">
        <.peek_node :for={child <- @node["children"]} node={child} />
      </div>
      <div :if={!@open?} class="pb-2"></div>
    </div>
    """
  end

  defp level_item(assigns) do
    ~H"""
    <div
      id={"node-#{@node["id"]}"}
      class="flex min-h-12 items-center gap-1 rounded-xl border border-base-300 bg-base-100 pl-3 pr-1"
    >
      <button
        id={"select-#{@node["id"]}"}
        type="button"
        phx-click="select"
        phx-value-id={@node["id"]}
        class="flex min-h-12 min-w-0 flex-1 items-center gap-3 text-left"
      >
        <.dot color={@node["color"]} class="size-3" />
        <span class="min-w-0 flex-1">
          <span class="block truncate font-semibold">{@node["name"]}</span>
          <span :if={@node["description"]} class="block truncate text-xs opacity-70">
            {@node["description"]}
          </span>
        </span>
        <span class="font-mono font-semibold tabular-nums">{clock(@node["duration_ms"])}</span>
        <.icon name="hero-chevron-right" class="size-4 opacity-50" />
      </button>
      <.node_menu node={@node} colors={@colors} />
    </div>
    """
  end

  attr :node, :map, required: true

  # Leitura do conteúdo de um bloco dentro do dropdown (sem controles).
  defp peek_node(%{node: %{"kind" => "block"}} = assigns) do
    ~H"""
    <div id={"peek-#{@node["id"]}"} class="space-y-1">
      <p class="flex items-center gap-2 text-sm font-semibold">
        {@node["name"]} <.repeat_pill repeat={@node["repeat"]} color={@node["color"]} />
      </p>
      <div class="ml-2 space-y-1 border-l-2 border-base-content/15 pl-3">
        <.peek_node :for={child <- @node["children"]} node={child} />
      </div>
    </div>
    """
  end

  defp peek_node(assigns) do
    ~H"""
    <div id={"peek-#{@node["id"]}"} class="flex min-h-8 items-center gap-2 text-sm">
      <.dot color={@node["color"]} class="size-2.5" />
      <span class="flex-1 truncate">{@node["name"]}</span>
      <span class="font-mono tabular-nums">{clock(@node["duration_ms"])}</span>
    </div>
    """
  end

  attr :node, :map, required: true
  attr :drafts, :map, required: true
  attr :colors, :list, required: true

  def timer_sheet(assigns) do
    ~H"""
    <div id="timer-sheet" class="fixed inset-0 z-40">
      <div id="timer-sheet-backdrop" class="absolute inset-0 bg-black/40" phx-click="done"></div>
      <div
        role="dialog"
        aria-label="Editar cronômetro"
        class="absolute inset-x-0 bottom-0 max-h-[88vh] space-y-3 overflow-y-auto rounded-t-3xl bg-base-100 p-5 shadow-2xl"
      >
        <div class="flex items-center justify-between">
          <h2 class="text-lg font-bold">Editar cronômetro</h2>
          <.node_menu node={@node} colors={@colors} scope="sheet-" />
        </div>
        <.timer_fields node={@node} drafts={@drafts} colors={@colors} />
      </div>
    </div>
    """
  end
end
