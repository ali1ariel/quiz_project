defmodule QuizProjectWeb.PlansLive.IndexParts do
  @moduledoc "Cards da listagem de planos e templates, com miniatura da árvore."
  use QuizProjectWeb, :html

  alias QuizProject.Plans.Duration
  alias QuizProject.Plans.Palette
  alias QuizProject.Plans.Preview
  alias QuizProject.Plans.Tree

  attr :id, :string, required: true
  attr :item, :map, required: true

  def card(assigns) do
    plan = assigns.item

    assigns =
      assign(assigns,
        preview: Preview.build(plan.tree),
        total: Duration.short(Tree.duration_ms(plan.tree)),
        meta: "#{Tree.timer_count(plan.tree)} cronômetros · #{Tree.step_count(plan.tree)} etapas"
      )

    ~H"""
    <div id={@id} class="group relative h-[292px] focus-within:z-20 hover:z-20">
      <.link
        id={"#{@id}-link"}
        navigate={~p"/plans/#{@item.id}"}
        class="flex h-full flex-col overflow-hidden rounded-2xl border border-base-300 bg-base-100 shadow-sm transition group-hover:-translate-y-0.5 group-hover:shadow-md"
      >
        <div aria-hidden="true" class="relative h-[184px] shrink-0 overflow-hidden bg-base-200 p-3">
          <div class="flex h-full flex-col gap-1.5 overflow-hidden rounded-lg border border-base-300 bg-base-100 p-2">
            <div class="mr-[30px] flex h-3 shrink-0 gap-px">
              <div
                :for={seg <- @preview.segments}
                class="min-w-px rounded-[2px]"
                style={"flex: #{seg.duration_ms} 1 0; background: #{Palette.hex(seg.color)}"}
              >
              </div>
            </div>
            <.preview_row :for={row <- @preview.rows} row={row} />
          </div>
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
      <.card_menu id={@id}>
        <.menu_link href={~p"/plans/#{@item.id}"} label="Abrir" />
        <.menu_link :if={!@item.template} href={~p"/plans/#{@item.id}/run"} label="Executar" />
        <.menu_link :if={!@item.template} href={~p"/plans/#{@item.id}/edit"} label="Editar" />
      </.card_menu>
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
  slot :inner_block, required: true

  defp card_menu(assigns) do
    ~H"""
    <div class="absolute right-1 top-1">
      <button
        id={"#{@id}-menu-button"}
        type="button"
        phx-click={JS.toggle(to: "##{@id}-menu")}
        aria-label="Opções"
        aria-haspopup="menu"
        class="grid size-11 place-items-center"
      >
        <span class="grid size-6 place-items-center rounded-full border border-base-300 bg-base-100 transition hover:bg-base-200">
          <.icon name="hero-ellipsis-vertical-solid" class="size-4" />
        </span>
      </button>
      <div
        id={"#{@id}-menu"}
        role="menu"
        phx-click-away={JS.hide(to: "##{@id}-menu")}
        class="absolute right-1 top-full z-30 hidden w-40 rounded-xl border border-base-300 bg-base-100 p-1.5 shadow-lg"
      >
        {render_slot(@inner_block)}
      </div>
    </div>
    """
  end

  attr :href, :string, required: true
  attr :label, :string, required: true

  defp menu_link(assigns) do
    ~H"""
    <.link
      navigate={@href}
      role="menuitem"
      class="block rounded-lg px-2.5 py-2 text-sm transition hover:bg-base-200"
    >
      {@label}
    </.link>
    """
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
