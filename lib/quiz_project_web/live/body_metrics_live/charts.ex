defmodule QuizProjectWeb.BodyMetricsLive.Charts do
  @moduledoc """
  Moldura SVG dos gráficos da aba Saúde: grade, rótulos e cursor. As
  séries entram pelo slot. As contas vêm de `QuizProject.BodyMetrics.Series`.
  """
  use QuizProjectWeb, :html

  alias QuizProject.BodyMetrics.Series

  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :scale, :map, required: true
  attr :cursor, :any, default: nil, doc: "posição X do cursor; só nos gráficos grandes"
  attr :pickable, :boolean, default: false
  attr :height, :string, default: "h-72"
  attr :x_labels, :list, required: true
  slot :inner_block, required: true

  def chart(assigns) do
    ~H"""
    <div class="flex gap-2 pt-2">
      <div class={["relative w-9 flex-none text-[11px] opacity-60", @height]}>
        <span
          :for={mark <- @scale.marks}
          class="absolute right-0 -translate-y-1/2 tabular-nums"
          style={"top: #{percent(Series.y(@scale, mark), 300)}"}
        >
          {number(mark)}
        </span>
      </div>
      <div class="min-w-0 flex-1">
        <svg
          id={@id}
          viewBox="0 0 1000 300"
          preserveAspectRatio="none"
          class={["block w-full overflow-visible", @height, @pickable && "cursor-crosshair"]}
          role="img"
          aria-label={@label}
          phx-hook={@pickable && ".PickPoint"}
        >
          <line
            :for={mark <- @scale.marks}
            x1="0"
            x2="1000"
            y1={Series.fixed(Series.y(@scale, mark))}
            y2={Series.fixed(Series.y(@scale, mark))}
            class="stroke-base-300"
            vector-effect="non-scaling-stroke"
          />
          {render_slot(@inner_block)}
          <line
            :if={@cursor}
            x1={Series.fixed(@cursor)}
            x2={Series.fixed(@cursor)}
            y1="0"
            y2="300"
            class="stroke-base-content/60"
            vector-effect="non-scaling-stroke"
          />
        </svg>
        <div class="flex justify-between text-[11px] opacity-60">
          <span :for={label <- @x_labels}>{label}</span>
        </div>
      </div>
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".PickPoint">
      export default {
        mounted() {
          this.el.addEventListener("click", e => {
            const box = this.el.getBoundingClientRect()
            this.pushEvent("pick", {x: (e.clientX - box.left) / box.width * 1000})
          })
        }
      }
    </script>
    """
  end

  defp percent(value, total), do: "#{Series.fixed(value / total * 100)}%"

  defp number(value) do
    value = Float.round(value / 1, 2)

    if value == trunc(value),
      do: Integer.to_string(trunc(value)),
      else: value |> Float.to_string() |> String.replace(".", ",")
  end
end
