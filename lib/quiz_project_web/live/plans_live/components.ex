defmodule QuizProjectWeb.PlansLive.Components do
  @moduledoc "Peças de tela compartilhadas entre a visualização e o editor de planos."
  use QuizProjectWeb, :html

  alias QuizProject.Plans.Duration
  alias QuizProject.Plans.Palette

  def short(ms), do: Duration.short(ms)
  def clock(ms), do: Duration.clock(ms)

  @doc "Texto de apoio de um bloco: tempo de uma repetição e total."
  def block_summary(%{"repeat" => repeat, "children" => children}) do
    one = QuizProject.Plans.Tree.duration_ms(children)

    if repeat > 1,
      do: "#{short(one)} por repetição · #{short(one * repeat)} no total",
      else: "#{short(one)} por repetição"
  end

  attr :views, :list, required: true
  attr :view, :map, required: true
  attr :segments, :list, required: true
  attr :spans, :list, required: true
  attr :total_ms, :integer, required: true
  attr :selected_id, :string, default: nil
  attr :selection_note, :string, default: nil

  def timeline(assigns) do
    ~H"""
    <section
      id="plan-timeline"
      class="rounded-2xl border border-base-300 bg-base-100 px-5 py-4 shadow-sm"
    >
      <div class="flex flex-wrap items-center justify-between gap-3">
        <div class="flex flex-wrap items-center gap-3">
          <h2 class="text-xs font-bold uppercase tracking-[0.08em] opacity-70">Linha do tempo</h2>
          <div id="timeline-views" class="flex rounded-xl bg-base-200 p-0.5 text-sm">
            <button
              :for={view <- @views}
              id={"timeline-view-#{view.key}"}
              type="button"
              phx-click="set_view"
              phx-value-view={view.key}
              aria-pressed={to_string(view.key == @view.key)}
              class={[
                "rounded-lg px-3 py-1.5 transition",
                if(view.key == @view.key,
                  do: "bg-base-100 font-semibold shadow-sm",
                  else: "opacity-70 hover:opacity-100"
                )
              ]}
            >
              {view.label}
            </button>
          </div>
        </div>
        <p :if={@selection_note} id="timeline-selection" class="text-sm opacity-70">
          {@selection_note}
        </p>
      </div>

      <div :if={@segments == []} id="timeline-empty" class="mt-4 text-sm opacity-70">
        Adicione cronômetros para ver a linha do tempo.
      </div>

      <div :if={@segments != []}>
        <div id="timeline-bar" class="mt-3 flex h-10 gap-[3px]">
          <div
            :for={{seg, i} <- Enum.with_index(@segments)}
            id={"timeline-seg-#{i}"}
            title={"#{seg.label} · #{short(seg.duration_ms)}"}
            class={[
              "min-w-[3px] flex-none overflow-hidden rounded transition-opacity",
              seg.tinted? && "flex items-center justify-center",
              @selected_id && @selected_id not in seg.node_ids && "opacity-35"
            ]}
            style={segment_style(seg)}
          >
            <span :if={seg.tinted?} class="truncate px-1 text-xs font-semibold">{seg.label}</span>
          </div>
        </div>

        <div id="timeline-spans" class="mt-2 flex gap-[3px] text-xs">
          <div
            :for={span <- @spans}
            class="min-w-0 border-t-[3px] pt-1 opacity-80"
            style={"flex: #{span.duration_ms} 1 0; border-color: #{Palette.hex(span.color)}"}
          >
            <span class="block truncate font-semibold">
              {span_label(span)}
            </span>
          </div>
        </div>
      </div>
    </section>
    """
  end

  defp span_label(%{kind: "block", repeat: repeat, name: name, duration_ms: ms}) when repeat > 1,
    do: "#{name} ×#{repeat} · #{short(ms)}"

  defp span_label(%{name: name, duration_ms: ms}), do: "#{name} · #{short(ms)}"

  defp segment_style(%{tinted?: true, color: color, duration_ms: ms}) do
    "flex-grow: #{ms}; flex-basis: 0; background: #{Palette.rgba(color, 0.28)}; border: 1.5px solid #{Palette.hex(color)}"
  end

  defp segment_style(%{color: color, duration_ms: ms}) do
    "flex-grow: #{ms}; flex-basis: 0; background: #{Palette.hex(color)}"
  end

  attr :steps, :list, required: true

  @doc "Legenda de cores dos cronômetros (nome e cor, sem repetir)."
  def legend(assigns) do
    assigns =
      assign(assigns, :items, assigns.steps |> Enum.map(&{&1.name, &1.color}) |> Enum.uniq())

    ~H"""
    <ul :if={@items != []} id="timeline-legend" class="mt-3 flex flex-wrap gap-x-4 gap-y-1 text-sm">
      <li :for={{name, color} <- @items} class="flex items-center gap-1.5">
        <span class="size-3 rounded-[4px]" style={"background: #{Palette.hex(color)}"}></span>{name}
      </li>
    </ul>
    """
  end

  attr :color, :string, required: true
  attr :class, :string, default: "size-3"

  def dot(assigns) do
    ~H"""
    <span
      class={["inline-block shrink-0 rounded-[4px]", @class]}
      style={"background: #{Palette.hex(@color)}"}
    ></span>
    """
  end

  attr :repeat, :integer, required: true
  attr :color, :string, required: true

  def repeat_pill(assigns) do
    ~H"""
    <span
      class="shrink-0 rounded-full border bg-base-100 px-2.5 py-0.5 text-xs font-semibold"
      style={"border-color: #{Palette.hex(@color)}"}
    >
      ×{@repeat}
    </span>
    """
  end

  def block_style(color) do
    "background: #{Palette.rgba(color, 0.08)}; border-left: 5px solid #{Palette.hex(color)}"
  end
end
