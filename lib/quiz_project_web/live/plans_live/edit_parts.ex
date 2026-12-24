defmodule QuizProjectWeb.PlansLive.EditParts do
  @moduledoc "Peças do editor de planos usadas na árvore (desktop) e nos níveis (mobile)."
  use QuizProjectWeb, :html

  alias QuizProject.Plans.Palette
  alias QuizProject.Plans.Sounds
  alias QuizProject.Plans.Tree
  import QuizProjectWeb.PlansLive.Components, only: [clock: 1]

  attr :parent, :string, required: true

  attr :sound_value, :string,
    default: nil,
    doc: "som escolhido do bloco (parent) ou do plano (raiz); vazio = padrão"

  def add_buttons(assigns) do
    assigns =
      assign(assigns,
        sound_id: if(assigns.parent == "", do: "plan", else: assigns.parent),
        sound_name:
          if(assigns.parent == "", do: "sounds[plan]", else: "nodes[#{assigns.parent}][sound]"),
        sound_label:
          if(assigns.parent == "", do: "Som ao fim do plano", else: "Som ao terminar o bloco")
      )

    ~H"""
    <div class="flex flex-wrap items-center gap-2">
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
      <span class="flex-1"></span>
      <.sound_toggle
        id={@sound_id}
        name={@sound_name}
        value={@sound_value}
        label={@sound_label}
      />
    </div>
    """
  end

  attr :muted?, :boolean, default: false, doc: "versão com o símbolo de proibido por cima"
  attr :class, :string, default: "size-5"

  @doc """
  Ícone quadrado "123" (contagem regressiva). Com `muted?`, os números ficam
  esmaecidos sob um símbolo de proibido. Usa `currentColor`.
  """
  def countdown_icon(assigns) do
    ~H"""
    <svg
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      stroke-width="1.6"
      stroke-linecap="round"
      stroke-linejoin="round"
      aria-hidden="true"
      class={@class}
    >
      <g opacity={if(@muted?, do: "0.6")}>
        <rect x="2.5" y="2.5" width="19" height="19" rx="4" />
        <path d="M5.4 9.2 7.4 7.5V16.5" />
        <path d="M10 9.2a2 1.7 0 0 1 4 0c0 1.5-2 2.6-4 7.3h4" />
        <path d="M15.6 8.6C15.9 7.9 16.6 7.5 17.6 7.5C18.8 7.5 19.6 8.2 19.6 9.2C19.6 10.3 18.8 11 17.6 11C18.9 11 19.9 11.9 19.9 13.75C19.9 15.6 18.9 16.5 17.6 16.5C16.6 16.5 15.9 16.1 15.5 15.4" />
      </g>
      <%= if @muted? do %>
        <circle cx="12" cy="12" r="10.6" stroke-width="1.4" />
        <path d="M4.5 4.5 19.5 19.5" stroke-width="1.4" />
      <% end %>
    </svg>
    """
  end

  attr :id, :string, required: true
  attr :muted?, :boolean, required: true
  attr :class, :string, default: "h-8 text-sm"
  attr :icon_class, :string, default: "size-5"

  @doc """
  Liga/desliga o bip dos 3 últimos segundos de um cronômetro (botão com o ícone "123"). O
  alerta de fim não é afetado. Desativada, a contagem aparece como botão
  pressionado (baixo-relevo) em vermelho; a explicação fica no hover (`title`).
  """
  def countdown_button(assigns) do
    ~H"""
    <button
      id={"countdown-#{@id}"}
      type="button"
      phx-click="toggle_countdown"
      phx-value-id={@id}
      aria-pressed={to_string(@muted?)}
      aria-label={countdown_hint(@muted?)}
      title={countdown_hint(@muted?)}
      class={[
        "mb-2 inline-flex shrink-0 items-center justify-center rounded-lg border bg-base-100 px-2.5 transition",
        if(@muted?,
          do: "border-error text-error shadow-[inset_0_2px_5px_rgb(0_0_0/0.3)] translate-y-px",
          else: "border-base-300 hover:border-primary hover:text-primary"
        ),
        @class
      ]}
    >
      <.countdown_icon muted?={@muted?} class={@icon_class} />
    </button>
    """
  end

  defp countdown_hint(true),
    do: "Contagem regressiva desativada: clique para reativar o bip dos 3 últimos segundos"

  defp countdown_hint(false),
    do:
      "Desativar a contagem regressiva: tira o bip dos 3 últimos segundos (o som de fim continua)"

  attr :id, :string, required: true
  attr :on?, :boolean, required: true
  attr :class, :string, default: "size-9"
  attr :icon_class, :string, default: "size-5"
  attr :label, :string, default: nil, doc: "texto ao lado do ícone; nil = só o ícone"

  @doc """
  Liga/desliga a pausa automática ao fim do cronômetro: ligada, a execução para
  ali e só segue no play (`pause_at_end` do nó). Ligada, o botão fica destacado.
  """
  def pause_at_end_button(assigns) do
    ~H"""
    <button
      id={"pause-at-end-#{@id}"}
      type="button"
      phx-click="toggle_pause_at_end"
      phx-value-id={@id}
      aria-pressed={to_string(@on?)}
      aria-label={pause_at_end_hint(@on?)}
      title={pause_at_end_hint(@on?)}
      class={[
        "inline-flex shrink-0 items-center justify-center gap-2 rounded-lg border transition",
        if(@on?,
          do: "border-primary bg-primary/10 text-primary",
          else: "border-transparent opacity-70 hover:border-base-300 hover:opacity-100"
        ),
        @class
      ]}
    >
      <.icon
        name={if(@on?, do: "hero-pause-circle-solid", else: "hero-pause-circle")}
        class={@icon_class}
      />
      <span :if={@label} class="text-sm font-semibold">{@label}</span>
    </button>
    """
  end

  defp pause_at_end_hint(true),
    do: "Pausa ao terminar ligada: a execução espera o play para seguir ao próximo cronômetro"

  defp pause_at_end_hint(false),
    do: "Pausar ao terminar: em vez de emendar, a execução espera o play"

  attr :id, :string, required: true, doc: "id do nó, ou \"plan\""
  attr :name, :string, required: true
  attr :value, :string, default: nil
  attr :label, :string, required: true

  attr :countdown_muted, :boolean,
    default: nil,
    doc: "só cronômetros: mostra o botão da contagem (nil = sem botão)"

  @doc """
  Ícone de som que, ao clicar, abre ali mesmo o seletor e o botão de ouvir
  (só visual: `JS.toggle`, sem ida ao servidor). Aberto, o botão fica preenchido
  (`aria-expanded`); fechado, o ícone fica na cor de destaque quando há um som
  escolhido.
  """
  def sound_toggle(assigns) do
    assigns = assign(assigns, :custom?, assigns.value not in [nil, ""])

    ~H"""
    <div class="flex items-center gap-2">
      <%!-- -mb-2 cancela o mb-2 embutido no select e no botão de ouvir: aberta, a
           caixa não pode ser mais alta que a linha, senão tudo desce ao abrir --%>
      <div id={"sound-box-#{@id}"} class="-mb-2 hidden items-center gap-2">
        <.countdown_button :if={@countdown_muted != nil} id={@id} muted?={@countdown_muted} />
        <.sound_field
          id={@id}
          name={@name}
          value={@value}
          label={@label}
          class="select select-sm w-48 max-w-full"
        />
      </div>
      <button
        id={"sound-toggle-#{@id}"}
        type="button"
        phx-click={
          JS.toggle(to: "#sound-box-#{@id}", display: "flex")
          |> JS.toggle_attribute({"aria-expanded", "true", "false"})
        }
        aria-label={@label}
        aria-expanded="false"
        aria-controls={"sound-box-#{@id}"}
        title={@label}
        class={[
          "grid size-9 shrink-0 place-items-center rounded-lg transition hover:bg-base-200",
          "aria-expanded:bg-primary aria-expanded:text-primary-content aria-expanded:opacity-100",
          "aria-expanded:hover:bg-primary",
          if(@custom?, do: "text-primary", else: "opacity-70 hover:opacity-100")
        ]}
      >
        <.icon name="hero-speaker-wave" class="size-5" />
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
    <.duration_field
      id={"duration-#{@node["id"]}"}
      name={"nodes[#{@node["id"]}][duration]"}
      value={Map.get(@drafts, @node["id"], clock(@node["duration_ms"]))}
      invalid?={Map.has_key?(@drafts, @node["id"])}
      class={@class}
    />
    """
  end

  attr :id, :string, required: true
  attr :name, :string, required: true
  attr :value, :string, required: true
  attr :invalid?, :boolean, default: false
  attr :placeholder, :string, default: nil
  attr :class, :string, default: "h-10 w-24 text-base"

  @doc "O campo em si, sem amarra com um nó: serve ao plano e ao cronômetro simples."
  def duration_field(assigns) do
    ~H"""
    <input
      id={@id}
      name={@name}
      value={@value}
      placeholder={@placeholder}
      phx-hook=".DurationInput"
      phx-debounce="blur"
      inputmode="numeric"
      autocomplete="off"
      aria-label="Duração"
      aria-invalid={to_string(@invalid?)}
      class={[
        "rounded-lg border bg-base-100 px-3 text-center font-mono font-semibold",
        @class,
        if(@invalid?, do: "border-error", else: "border-base-300")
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

  attr :id, :string, required: true, doc: "id do nó, ou \"plan\" para o fim do plano"
  attr :name, :string, required: true
  attr :value, :string, default: nil, doc: "som escolhido; vazio = padrão da posição"
  attr :label, :string, required: true
  attr :class, :string, default: "select select-sm w-full"
  attr :button_class, :string, default: "h-8 text-sm"

  @doc """
  Seletor de som de alerta com botão de ouvir. O tocar passa pelo servidor
  (`preview_sound`), que sabe o padrão da posição quando nada foi escolhido.
  """
  def sound_field(assigns) do
    assigns =
      assign(
        assigns,
        :options,
        [{"Sem som", Sounds.none()} | Enum.map(Sounds.catalog(), &{&1.label, &1.id})]
      )

    ~H"""
    <div class="flex min-w-0 flex-1 items-center gap-2">
      <div class="min-w-0 flex-1">
        <.input
          id={"sound-#{@id}"}
          name={@name}
          type="select"
          value={@value}
          prompt="Padrão"
          options={@options}
          aria-label={@label}
          class={@class}
        />
      </div>
      <button
        id={"sound-play-#{@id}"}
        type="button"
        phx-click="preview_sound"
        phx-value-id={@id}
        disabled={@value == Sounds.none()}
        aria-label={"Ouvir: #{@label}"}
        class={[
          "mb-2 inline-flex shrink-0 items-center gap-1.5 rounded-lg border border-base-300 bg-base-100 px-3 font-semibold transition hover:border-primary hover:text-primary",
          "disabled:cursor-not-allowed disabled:opacity-40 disabled:hover:border-base-300 disabled:hover:text-inherit",
          @button_class
        ]}
      >
        <.icon name="hero-speaker-wave" class="size-4" /> Ouvir
      </button>
    </div>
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
      <.pause_at_end_button id={@node["id"]} on?={@node["pause_at_end"] == true} />
      <.sound_toggle
        id={@node["id"]}
        name={"nodes[#{@node["id"]}][sound]"}
        value={@node["sound"]}
        label="Som ao terminar o cronômetro"
        countdown_muted={@node["mute_countdown"] == true}
      />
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
