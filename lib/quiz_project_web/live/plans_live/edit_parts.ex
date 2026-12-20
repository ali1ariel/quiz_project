defmodule QuizProjectWeb.PlansLive.EditParts do
  @moduledoc "Peças do editor de planos usadas na árvore (desktop) e nos níveis (mobile)."
  use QuizProjectWeb, :html

  alias QuizProject.Plans.Palette
  alias QuizProject.Plans.Tree
  import QuizProjectWeb.PlansLive.Components, only: [clock: 1]

  attr :parent, :string, required: true

  def add_buttons(assigns) do
    ~H"""
    <div class="flex flex-wrap gap-2">
      <button
        id={"add-timer-#{if(@parent == "", do: "root", else: @parent)}"}
        type="button"
        phx-click="add_timer"
        phx-value-parent={@parent}
        class="h-9 rounded-xl border border-dashed border-base-content/30 px-3.5 text-sm font-semibold text-primary transition hover:border-primary"
      >
        + cronômetro
      </button>
      <button
        id={"add-block-#{if(@parent == "", do: "root", else: @parent)}"}
        type="button"
        phx-click="add_block"
        phx-value-parent={@parent}
        class="h-9 rounded-xl border border-dashed border-base-content/30 px-3.5 text-sm font-semibold text-primary transition hover:border-primary"
      >
        + bloco
      </button>
    </div>
    """
  end

  attr :node, :map, required: true
  attr :drafts, :map, required: true
  attr :class, :string, default: "h-10 w-24 text-base"

  @doc """
  Campo de duração com comportamento de input numérico: só dígitos, que entram
  da direita para a esquerda (`100` = 1:00, `230` = 2:30). O servidor aplica a
  mesma regra (`QuizProject.Plans.Duration.parse/1`) se o JavaScript faltar.
  """
  def duration_input(assigns) do
    ~H"""
    <input
      id={"duration-#{@node["id"]}"}
      name={"nodes[#{@node["id"]}][duration]"}
      value={Map.get(@drafts, @node["id"], clock(@node["duration_ms"]))}
      phx-hook=".DurationInput"
      phx-debounce="blur"
      inputmode="numeric"
      autocomplete="off"
      aria-label="Duração"
      aria-invalid={to_string(Map.has_key?(@drafts, @node["id"]))}
      class={[
        "rounded-lg border bg-base-100 px-3 text-center font-mono font-semibold",
        @class,
        if(Map.has_key?(@drafts, @node["id"]), do: "border-error", else: "border-base-300")
      ]}
    />
    <script :type={Phoenix.LiveView.ColocatedHook} name=".DurationInput">
      const pad2 = (text) => text.padStart(2, "0")
      const digitsOf = (text) => text.replace(/\D/g, "").replace(/^0+/, "").slice(0, 6)
      const positional = (digits) => {
        const hours = digits.slice(0, -4)
        const minutes = pad2(digits.slice(-4, -2))
        const seconds = pad2(digits.slice(-2))
        return hours ? `${hours}:${minutes}:${seconds}` : `${minutes}:${seconds}`
      }

      export default {
        mounted() {
          this.el.addEventListener("focus", () => this.el.select())
          this.el.addEventListener("input", (event) => {
            if (!event.isTrusted) return
            this.el.value = positional(digitsOf(this.el.value))
            this.el.setSelectionRange(this.el.value.length, this.el.value.length)
            this.el.dispatchEvent(new Event("input", {bubbles: true}))
          })
        }
      }
    </script>
    """
  end

  attr :node, :map, required: true
  attr :drafts, :map, required: true
  attr :colors, :list, required: true

  @doc "Campos de edição de um cronômetro (nome, duração, descrição, cor, remover e pronto)."
  def timer_fields(assigns) do
    ~H"""
    <div class="flex flex-wrap items-center gap-2">
      <input
        id={"name-#{@node["id"]}"}
        name={"nodes[#{@node["id"]}][name]"}
        value={@node["name"]}
        maxlength={Tree.max_name()}
        aria-label="Nome do cronômetro"
        autocomplete="off"
        class="h-10 min-w-0 flex-1 basis-40 rounded-lg border border-base-300 bg-base-100 px-3 font-semibold"
      />
      <input
        id={"mode-#{@node["id"]}"}
        value="Countdown"
        disabled
        aria-label="Tipo (planos só aceitam countdown)"
        class="h-10 w-32 rounded-lg border border-base-300 bg-base-200 px-3 text-sm opacity-80"
      />
      <.duration_input node={@node} drafts={@drafts} />
    </div>
    <p
      :if={Map.has_key?(@drafts, @node["id"])}
      id={"duration-error-#{@node["id"]}"}
      class="text-sm text-error"
    >
      Use segundos (40) ou minutos e segundos (1:30).
    </p>
    <input
      id={"description-#{@node["id"]}"}
      name={"nodes[#{@node["id"]}][description]"}
      value={@node["description"]}
      maxlength={Tree.max_description()}
      placeholder="Descrição (opcional)"
      aria-label="Descrição do cronômetro"
      autocomplete="off"
      class="h-10 w-full rounded-lg border border-base-300 bg-base-100 px-3 text-sm"
    />
    <div class="flex flex-wrap items-center gap-2">
      <span class="mr-1 text-sm font-semibold opacity-80">Cor</span>
      <.swatches id={@node["id"]} current={@node["color"]} colors={@colors} />
      <span class="flex-1"></span>
      <button
        id={"editor-remove-#{@node["id"]}"}
        type="button"
        phx-click="remove"
        phx-value-id={@node["id"]}
        class="h-9 rounded-xl border border-error px-3.5 text-sm font-semibold text-error transition hover:bg-error/10"
      >
        Remover
      </button>
      <button
        id={"editor-done-#{@node["id"]}"}
        type="button"
        phx-click="done"
        class="h-9 rounded-xl bg-primary px-3.5 text-sm font-semibold text-primary-content transition hover:opacity-90"
      >
        Pronto
      </button>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :current, :string, required: true
  attr :colors, :list, required: true
  attr :size, :string, default: "size-6"
  attr :prefix, :string, default: "color"

  def swatches(assigns) do
    ~H"""
    <div class="flex items-center gap-2">
      <button
        :for={color <- @colors}
        id={"#{@prefix}-#{@id}-#{color}"}
        type="button"
        phx-click="set_color"
        phx-value-id={@id}
        phx-value-color={color}
        aria-label={Palette.label(color)}
        aria-pressed={to_string(color == @current)}
        class={[
          @size,
          "rounded-lg transition",
          color == @current && "ring-2 ring-primary ring-offset-2 ring-offset-base-100"
        ]}
        style={"background: #{Palette.hex(color)}"}
      ></button>
    </div>
    """
  end

  attr :node, :map, required: true
  attr :colors, :list, required: true
  attr :scope, :string, default: ""

  def node_menu(assigns) do
    ~H"""
    <div class="relative">
      <button
        id={"#{@scope}menu-button-#{@node["id"]}"}
        type="button"
        phx-click={JS.toggle(to: "##{@scope}menu-#{@node["id"]}")}
        aria-label="Mais opções"
        aria-haspopup="menu"
        class="grid size-9 place-items-center rounded-lg opacity-70 transition hover:bg-base-200 hover:opacity-100"
      >
        <.icon name="hero-ellipsis-horizontal" class="size-5" />
      </button>
      <div
        id={"#{@scope}menu-#{@node["id"]}"}
        role="menu"
        phx-click-away={JS.hide(to: "##{@scope}menu-#{@node["id"]}")}
        class="absolute right-0 top-full z-30 mt-1 hidden w-56 rounded-xl border border-base-300 bg-base-100 p-1.5 shadow-lg"
      >
        <.menu_item scope={@scope} event="wrap" node={@node} label="Envolver em bloco" />
        <.menu_item
          :if={@node["kind"] == "block"}
          scope={@scope}
          event="unwrap"
          node={@node}
          label="Desfazer bloco"
        />
        <.menu_item scope={@scope} event="duplicate" node={@node} label="Duplicar" />
        <.menu_item scope={@scope} event="move" node={@node} label="Mover para cima" extra="up" />
        <.menu_item scope={@scope} event="move" node={@node} label="Mover para baixo" extra="down" />
        <div :if={@node["kind"] == "block"} class="px-2.5 py-2">
          <p class="mb-1.5 text-xs font-semibold opacity-70">Cor do bloco</p>
          <.swatches id={@node["id"]} current={@node["color"]} colors={@colors} />
        </div>
        <.menu_item scope={@scope} event="remove" node={@node} label="Remover" danger />
      </div>
    </div>
    """
  end

  attr :event, :string, required: true
  attr :node, :map, required: true
  attr :label, :string, required: true
  attr :extra, :string, default: nil
  attr :danger, :boolean, default: false
  attr :scope, :string, default: ""

  defp menu_item(assigns) do
    ~H"""
    <button
      id={"#{@scope}#{@event}#{if(@extra, do: "-" <> @extra, else: "")}-#{@node["id"]}"}
      type="button"
      role="menuitem"
      phx-click={
        JS.push(@event, value: item_value(@node["id"], @extra))
        |> JS.hide(to: "##{@scope}menu-#{@node["id"]}")
      }
      class={[
        "block w-full rounded-lg px-2.5 py-2 text-left text-sm transition hover:bg-base-200",
        @danger && "text-error"
      ]}
    >
      {@label}
    </button>
    """
  end

  defp item_value(id, nil), do: %{id: id}
  defp item_value(id, dir), do: %{id: id, dir: dir}
end
