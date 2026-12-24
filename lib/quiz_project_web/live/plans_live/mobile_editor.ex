defmodule QuizProjectWeb.PlansLive.MobileEditor do
  @moduledoc """
  Edição no celular: o plano inteiro numa tela compacta (o aninhamento é só um
  trilho colorido) e, ao tocar num item, a edição dele em tela cheia. Deslizar
  a linha revela Duplicar e Remover; o ⋯ guarda as demais ações.
  """
  use QuizProjectWeb, :html

  alias QuizProject.Plans.Tree
  import QuizProjectWeb.PlansLive.Components

  import QuizProjectWeb.PlansLive.EditParts,
    only: [
      countdown_button: 1,
      duration_input: 1,
      node_menu: 1,
      pause_at_end_button: 1,
      sound_field: 1,
      swatches: 1
    ]

  attr :nodes, :list, required: true
  attr :collapsed, :any, required: true
  attr :colors, :list, required: true

  def mobile_tree(assigns) do
    ~H"""
    <div id="plan-mobile" class="space-y-2">
      <p :if={@nodes == []} id="plan-tree-empty" class="py-1 text-sm opacity-70">
        Plano vazio. Adicione um cronômetro ou um bloco.
      </p>
      <.mobile_item :for={node <- @nodes} node={node} collapsed={@collapsed} colors={@colors} />
    </div>
    <div
      id="mobile-add-bar"
      class="sticky bottom-0 z-20 flex gap-2.5 border-t border-base-300 bg-base-100/95 py-3 backdrop-blur"
    >
      <button
        id="add-timer-root"
        type="button"
        phx-click="add_timer"
        phx-value-parent=""
        class="h-12 flex-1 rounded-xl border border-primary bg-base-100 text-sm font-semibold text-primary"
      >
        + Cronômetro
      </button>
      <button
        id="add-block-root"
        type="button"
        phx-click="add_block"
        phx-value-parent=""
        class="h-12 flex-1 rounded-xl border border-primary bg-base-100 text-sm font-semibold text-primary"
      >
        + Bloco
      </button>
    </div>
    """
  end

  attr :node, :map, required: true
  attr :collapsed, :any, required: true
  attr :colors, :list, required: true

  defp mobile_item(%{node: %{"kind" => "block"}} = assigns) do
    assigns = assign(assigns, :open?, not MapSet.member?(assigns.collapsed, assigns.node["id"]))

    ~H"""
    <div id={"node-#{@node["id"]}"} class="rounded-xl" style={block_style(@node["color"])}>
      <div class="flex items-center pr-1">
        <button
          id={"toggle-#{@node["id"]}"}
          type="button"
          phx-click="toggle"
          phx-value-id={@node["id"]}
          aria-expanded={to_string(@open?)}
          aria-label="Recolher ou expandir bloco"
          class="grid size-11 shrink-0 place-items-center opacity-70"
        >
          <.icon
            name={if(@open?, do: "hero-chevron-down", else: "hero-chevron-right")}
            class="size-3.5"
          />
        </button>
        <.swipe_row id={@node["id"]}>
          <button
            id={"open-#{@node["id"]}"}
            type="button"
            phx-click="select"
            phx-value-id={@node["id"]}
            class="flex min-h-[3.25rem] w-full items-center gap-2 text-left"
          >
            <span class="min-w-0 flex-1">
              <span class="block truncate font-semibold">{@node["name"]}</span>
              <span class="block truncate text-xs opacity-70">{block_summary(@node)}</span>
            </span>
            <.repeat_pill repeat={@node["repeat"]} color={@node["color"]} />
          </button>
        </.swipe_row>
        <.node_menu node={@node} colors={@colors} />
      </div>
      <div :if={@open?} class="space-y-1.5 pb-2 pl-3 pr-2">
        <.mobile_item
          :for={child <- @node["children"]}
          node={child}
          collapsed={@collapsed}
          colors={@colors}
        />
        <div class="flex gap-1">
          <button
            id={"add-timer-#{@node["id"]}"}
            type="button"
            phx-click="add_timer"
            phx-value-parent={@node["id"]}
            class="h-10 rounded-lg px-2.5 text-sm font-semibold text-primary"
          >
            + cronômetro
          </button>
          <button
            id={"add-block-#{@node["id"]}"}
            type="button"
            phx-click="add_block"
            phx-value-parent={@node["id"]}
            class="h-10 rounded-lg px-2.5 text-sm font-semibold text-primary"
          >
            + bloco
          </button>
        </div>
      </div>
    </div>
    """
  end

  defp mobile_item(assigns) do
    ~H"""
    <div
      id={"node-#{@node["id"]}"}
      class="flex items-center rounded-xl border border-base-300 bg-base-100 pl-3.5 pr-1"
    >
      <.swipe_row id={@node["id"]}>
        <button
          id={"open-#{@node["id"]}"}
          type="button"
          phx-click="select"
          phx-value-id={@node["id"]}
          class="flex min-h-[3.25rem] w-full items-center gap-3 text-left"
        >
          <.dot color={@node["color"]} class="size-3" />
          <span class="min-w-0 flex-1">
            <span class="block truncate font-semibold">{@node["name"]}</span>
            <span :if={@node["description"]} class="block truncate text-xs opacity-70">
              {@node["description"]}
            </span>
          </span>
          <span :if={@node["pause_at_end"] == true} title="Pausa ao terminar" class="shrink-0">
            <.icon name="hero-pause-circle-solid" class="size-4 text-primary" />
          </span>
          <span class="font-mono font-semibold tabular-nums">{clock(@node["duration_ms"])}</span>
        </button>
      </.swipe_row>
      <.node_menu node={@node} colors={@colors} />
    </div>
    """
  end

  attr :id, :string, required: true
  slot :inner_block, required: true

  # Rolagem horizontal com encaixe: o conteúdo ocupa a largura toda e,
  # arrastando para o lado, aparecem Duplicar e Remover. Sem JavaScript.
  defp swipe_row(assigns) do
    ~H"""
    <div class="flex min-w-0 flex-1 snap-x snap-mandatory overflow-x-auto [scrollbar-width:none] [&::-webkit-scrollbar]:hidden">
      <div class="flex min-w-full shrink-0 snap-start items-center">
        {render_slot(@inner_block)}
      </div>
      <div class="flex w-40 shrink-0 snap-end self-stretch">
        <button
          id={"swipe-duplicate-#{@id}"}
          type="button"
          phx-click="duplicate"
          phx-value-id={@id}
          class="flex-1 bg-primary text-sm font-semibold text-primary-content"
        >
          Duplicar
        </button>
        <button
          id={"swipe-remove-#{@id}"}
          type="button"
          phx-click="remove"
          phx-value-id={@id}
          class="flex-1 bg-error text-sm font-semibold text-error-content"
        >
          Remover
        </button>
      </div>
    </div>
    """
  end

  attr :node, :map, required: true
  attr :drafts, :map, required: true
  attr :colors, :list, required: true

  @doc "Edição em tela cheia de um cronômetro ou de um bloco."
  def item_editor(assigns) do
    ~H"""
    <div id="item-editor" class="fixed inset-0 z-[60] flex flex-col bg-base-200">
      <div class="flex h-14 shrink-0 items-center gap-1 border-b border-base-300 bg-base-100 px-2">
        <button
          id="editor-back"
          type="button"
          phx-click="done"
          aria-label="Voltar"
          class="grid size-11 place-items-center"
        >
          <.icon name="hero-arrow-left" class="size-5" />
        </button>
        <h2 class="min-w-0 flex-1 truncate text-lg font-semibold">
          {if @node["kind"] == "block", do: "Bloco", else: "Cronômetro"}
        </h2>
        <button
          id="editor-done"
          type="button"
          phx-click="done"
          class="h-11 px-3 font-semibold text-primary"
        >
          Pronto
        </button>
      </div>

      <div class="flex-1 space-y-5 overflow-y-auto p-4">
        <div>
          <label for={"name-#{@node["id"]}"} class="mb-1.5 block text-sm font-semibold">Nome</label>
          <input
            id={"name-#{@node["id"]}"}
            name={"nodes[#{@node["id"]}][name]"}
            value={@node["name"]}
            maxlength={Tree.max_name()}
            autocomplete="off"
            class="h-12 w-full rounded-xl border border-base-300 bg-base-100 px-3.5 text-base"
          />
        </div>

        <div :if={@node["kind"] == "timer"}>
          <label for={"duration-#{@node["id"]}"} class="mb-1.5 block text-sm font-semibold">
            Duração
          </label>
          <.duration_input node={@node} drafts={@drafts} class="h-16 w-full text-3xl" />
          <p
            :if={Map.has_key?(@drafts, @node["id"])}
            id={"duration-error-#{@node["id"]}"}
            class="mt-1.5 text-sm text-error"
          >
            Digite só números: 30 = 0:30, 100 = 1:00, 230 = 2:30.
          </p>
        </div>

        <div :if={@node["kind"] == "block"} class="flex items-center justify-between gap-3">
          <div>
            <p class="text-sm font-semibold">Repetir</p>
            <p class="text-xs opacity-70">{block_summary(@node)}</p>
          </div>
          <div class="flex items-center gap-1.5 rounded-xl border border-base-300 bg-base-100 p-1">
            <button
              id={"repeat-dec-#{@node["id"]}"}
              type="button"
              phx-click="repeat"
              phx-value-id={@node["id"]}
              phx-value-step="dec"
              aria-label="Diminuir repetições"
              class="size-12 rounded-lg bg-base-200 text-xl"
            >
              −
            </button>
            <b id={"repeat-#{@node["id"]}"} class="w-12 text-center text-xl tabular-nums">
              {@node["repeat"]}
            </b>
            <button
              id={"repeat-inc-#{@node["id"]}"}
              type="button"
              phx-click="repeat"
              phx-value-id={@node["id"]}
              phx-value-step="inc"
              aria-label="Aumentar repetições"
              class="size-12 rounded-lg bg-base-200 text-xl"
            >
              +
            </button>
          </div>
        </div>

        <div>
          <label for={"description-#{@node["id"]}"} class="mb-1.5 block text-sm font-semibold">
            Descrição
          </label>
          <input
            id={"description-#{@node["id"]}"}
            name={"nodes[#{@node["id"]}][description]"}
            value={@node["description"]}
            maxlength={Tree.max_description()}
            placeholder="Opcional"
            autocomplete="off"
            class="h-12 w-full rounded-xl border border-base-300 bg-base-100 px-3.5 text-base"
          />
        </div>

        <div>
          <p class="mb-1.5 text-sm font-semibold">Som ao terminar</p>
          <div class="flex items-center gap-2">
            <.countdown_button
              :if={@node["kind"] == "timer"}
              id={@node["id"]}
              muted?={@node["mute_countdown"] == true}
              class="h-12 px-4"
              icon_class="size-6"
            />
            <.sound_field
              id={@node["id"]}
              name={"nodes[#{@node["id"]}][sound]"}
              value={@node["sound"]}
              label={
                if(@node["kind"] == "block",
                  do: "Som ao terminar o bloco",
                  else: "Som ao terminar o cronômetro"
                )
              }
              class="select h-12 w-full"
              button_class="h-12 text-base px-4"
            />
          </div>
        </div>

        <div :if={@node["kind"] == "timer"}>
          <p class="mb-1.5 text-sm font-semibold">Ao terminar</p>
          <.pause_at_end_button
            id={@node["id"]}
            on?={@node["pause_at_end"] == true}
            label={
              if(@node["pause_at_end"] == true,
                do: "Espera o play para seguir",
                else: "Emenda no próximo cronômetro"
              )
            }
            class="h-12 w-full justify-start border-base-300 px-4"
            icon_class="size-6"
          />
        </div>

        <div>
          <p class="mb-1.5 text-sm font-semibold">Cor</p>
          <.swatches
            id={@node["id"]}
            current={@node["color"]}
            colors={@colors}
            size="size-10"
            prefix="editor-color"
          />
        </div>

        <div class="divide-y divide-base-300 overflow-hidden rounded-xl border border-base-300 bg-base-100">
          <div
            :if={@node["kind"] == "timer"}
            id={"mode-#{@node["id"]}"}
            class="flex min-h-12 items-center justify-between px-4"
          >
            <span>Tipo</span><span class="opacity-70">Countdown</span>
          </div>
          <.editor_action id={@node["id"]} event="wrap" label="Envolver em bloco" />
          <.editor_action
            :if={@node["kind"] == "block"}
            id={@node["id"]}
            event="unwrap"
            label="Desfazer bloco"
          />
          <.editor_action id={@node["id"]} event="duplicate" label="Duplicar" />
          <.editor_action id={@node["id"]} event="remove" label="Remover" danger />
        </div>
      </div>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :event, :string, required: true
  attr :label, :string, required: true
  attr :danger, :boolean, default: false

  defp editor_action(assigns) do
    ~H"""
    <button
      id={"editor-#{@event}-#{@id}"}
      type="button"
      phx-click={@event}
      phx-value-id={@id}
      class={[
        "flex min-h-12 w-full items-center justify-between px-4 text-left",
        @danger && "text-error"
      ]}
    >
      {@label}
      <.icon name="hero-chevron-right" class="size-4 opacity-50" />
    </button>
    """
  end
end
