defmodule QuizProjectWeb.PlansLive.IndexParts do
  @moduledoc "Cards da listagem de planos e templates, com miniatura da árvore."
  use QuizProjectWeb, :html

  alias QuizProject.Plans.Duration
  alias QuizProject.Plans.Palette
  alias QuizProject.Plans.Preview
  alias QuizProject.Plans.Tree

  attr :id, :string, required: true
  attr :item, :map, required: true
  attr :archived?, :boolean, default: false

  def card(assigns) do
    plan = assigns.item

    assigns =
      assign(assigns,
        preview: Preview.build(plan.tree),
        total: Duration.short(Tree.duration_ms(plan.tree)),
        meta: "#{Tree.timer_count(plan.tree)} cronômetros · #{Tree.step_count(plan.tree)} etapas"
      )

    ~H"""
    <div id={@id} class="flex flex-col gap-3">
      <div class="group relative h-[292px]">
        <.link
          id={"#{@id}-link"}
          navigate={~p"/plans/#{@item.id}"}
          class="flex h-full flex-col overflow-hidden rounded-2xl border border-base-300 bg-base-100 shadow-sm transition group-hover:-translate-y-0.5 group-hover:shadow-md"
        >
          <div aria-hidden="true" class="relative h-[184px] shrink-0 overflow-hidden bg-base-200 p-3">
            <.thumb preview={@preview} />
            <div
              class="pointer-events-none absolute inset-x-3 bottom-3 h-9 rounded-b-lg"
              style="background: linear-gradient(to bottom, transparent, var(--color-base-100))"
            >
            </div>
            <span
              :if={@item.template}
              class="absolute bottom-5 left-5 rounded-full border border-base-300 bg-base-200 px-2 py-0.5 text-[0.65rem] font-bold uppercase tracking-wide"
            >
              Template
            </span>
          </div>
          <.card_text name={@item.name} total={@total} description={@item.description} meta={@meta} />
        </.link>
      </div>
      <.card_actions id={@id} item={@item} archived?={@archived?} />
    </div>
    """
  end

  attr :preview, :map, required: true

  @doc "Miniatura da árvore (`Preview.build/1`): barra de etapas e as primeiras linhas."
  def thumb(assigns) do
    ~H"""
    <div class="flex h-full flex-col gap-1.5 overflow-hidden rounded-lg border border-base-300 bg-base-100 p-2">
      <div class="flex h-3 shrink-0 gap-px">
        <div
          :for={seg <- @preview.segments}
          class="min-w-px rounded-[2px]"
          style={"flex: #{seg.duration_ms} 1 0; background: #{Palette.hex(seg.color)}"}
        >
        </div>
      </div>
      <.preview_row :for={row <- @preview.rows} row={row} />
    </div>
    """
  end

  attr :name, :string, required: true
  attr :total, :string, required: true
  attr :description, :string, default: nil
  attr :meta, :string, required: true

  # Altura fixa: a descrição reserva duas linhas (cortada com "…") e a meta fica
  # sempre no rodapé, então os cards da grade alinham mesmo sem descrição.
  defp card_text(assigns) do
    ~H"""
    <div class="flex min-h-0 flex-1 flex-col gap-0.5 px-3.5 pb-3.5 pt-3">
      <div class="flex items-baseline justify-between gap-2.5">
        <span class="truncate font-semibold">{@name}</span>
        <span class="shrink-0 font-mono text-sm font-semibold tabular-nums">{@total}</span>
      </div>
      <span class="line-clamp-2 h-8 text-xs leading-4 opacity-70">{@description}</span>
      <span class="mt-auto truncate text-xs opacity-70">{@meta}</span>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :item, :map, required: true
  attr :archived?, :boolean, default: false

  # Arquivado: só abrir e desarquivar.
  defp card_actions(%{archived?: true} = assigns) do
    ~H"""
    <div id={"#{@id}-actions"} class="flex items-center justify-center gap-3">
      <.circle_link
        id={"#{@id}-open"}
        href={~p"/plans/#{@item.id}"}
        label="Abrir"
        icon="hero-eye-solid"
        tone={:open}
      />
      <button
        id={"#{@id}-unarchive"}
        type="button"
        phx-click="unarchive"
        phx-value-id={@item.id}
        aria-label={"Desarquivar #{@item.name}"}
        title="Desarquivar"
        class={circle_class(:neutral)}
      >
        <.icon name="hero-arrow-uturn-left-solid" class="size-5" />
      </button>
    </div>
    """
  end

  # Cinco círculos sob o card: abrir, editar, executar (verde, no meio),
  # histórico e arquivar. Template só abre e arquiva (não edita nem executa).
  defp card_actions(assigns) do
    ~H"""
    <div id={"#{@id}-actions"} class="flex items-center justify-center gap-3">
      <.circle_link
        id={"#{@id}-open"}
        href={~p"/plans/#{@item.id}"}
        label="Abrir"
        icon="hero-eye-solid"
        tone={:open}
      />
      <.circle_link
        :if={!@item.template}
        id={"#{@id}-edit"}
        href={~p"/plans/#{@item.id}/edit"}
        label="Editar"
        icon="hero-pencil-solid"
        tone={:edit}
      />
      <.circle_link
        :if={!@item.template}
        id={"#{@id}-run"}
        href={~p"/plans/#{@item.id}/run"}
        label="Executar"
        icon="hero-play-solid"
        tone={:run}
      />
      <.circle_link
        :if={!@item.template}
        id={"#{@id}-history"}
        href={~p"/plans/#{@item.id}/history"}
        label="Histórico de execução"
        icon="hero-clock-solid"
        tone={:history}
      />
      <button
        id={"#{@id}-archive"}
        type="button"
        phx-click="archive"
        phx-value-id={@item.id}
        data-confirm={"Arquivar \"#{@item.name}\"? Ele some desta tela e pode ser desarquivado."}
        aria-label={"Arquivar #{@item.name}"}
        title="Arquivar"
        class={circle_class(:archive)}
      >
        <.icon name="hero-trash-solid" class="size-5" />
      </button>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :href, :string, required: true
  attr :label, :string, required: true
  attr :icon, :string, required: true
  attr :tone, :atom, default: :neutral

  defp circle_link(assigns) do
    ~H"""
    <.link
      id={@id}
      navigate={@href}
      aria-label={@label}
      title={@label}
      class={circle_class(@tone)}
    >
      <.icon name={@icon} class="size-5" />
    </.link>
    """
  end

  # 44 px: alvo de toque confortável no celular. Cada ação tem a sua cor
  # (classes por extenso: o Tailwind só gera o que encontra escrito inteiro).
  @circle_base "grid size-11 place-items-center rounded-full text-white shadow-sm transition"

  defp circle_class(:open), do: [@circle_base, "bg-blue-600 hover:bg-blue-700"]
  defp circle_class(:edit), do: [@circle_base, "bg-amber-500 hover:bg-amber-600"]
  defp circle_class(:run), do: [@circle_base, "bg-green-600 hover:bg-green-700"]
  defp circle_class(:history), do: [@circle_base, "bg-purple-600 hover:bg-purple-700"]
  defp circle_class(:archive), do: [@circle_base, "bg-red-600 hover:bg-red-700"]

  defp circle_class(:neutral) do
    "grid size-11 place-items-center rounded-full border border-base-300 bg-base-100 transition hover:border-primary hover:text-primary"
  end

  attr :row, :map, required: true

  defp preview_row(%{row: %{kind: :block}} = assigns) do
    ~H"""
    <div
      class="flex h-[18px] shrink-0 items-center gap-1.5 rounded px-1.5"
      style={"margin-left: #{@row.depth * 10}px; border-left: 3px solid #{Palette.hex(@row.color)}; background: #{Palette.rgba(@row.color, 0.1)}"}
    >
      <span class="min-w-0 flex-1 truncate text-[10px] font-bold">{@row.name}</span>
      <span class="shrink-0 text-[9px] font-bold">×{@row.repeat}</span>
    </div>
    """
  end

  defp preview_row(assigns) do
    ~H"""
    <div
      class="flex h-4 shrink-0 items-center gap-1.5 pr-1"
      style={"padding-left: #{4 + @row.depth * 10}px"}
    >
      <span class="size-1.5 shrink-0 rounded-[2px]" style={"background: #{Palette.hex(@row.color)}"}></span>
      <span class="min-w-0 flex-1 truncate text-[10px] opacity-80">{@row.name}</span>
      <span class="shrink-0 font-mono text-[9px] opacity-70">{Duration.clock(@row.duration_ms)}</span>
    </div>
    """
  end
end
