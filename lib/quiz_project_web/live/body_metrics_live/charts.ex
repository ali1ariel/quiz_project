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
  attr :xs, :list, default: nil, doc: "posições X das medições; liga a escolha da data"

  attr :points, :list,
    default: nil,
    doc: "textos de cada medição, na ordem de `xs`, para o cabeçalho sob o mouse"

  attr :overlay_labels, :boolean, default: false, doc: "no celular, rótulos sobre o desenho"
  attr :height, :string, default: "h-72"
  attr :x_labels, :list, required: true
  slot :inner_block, required: true

  def chart(assigns) do
    ~H"""
    <div class="relative flex gap-2 pt-2">
      <div class={[
        "w-9 flex-none text-[11px] opacity-60",
        @height,
        if(@overlay_labels,
          do: "pointer-events-none z-10 max-md:absolute max-md:left-0 max-md:top-2 md:relative",
          else: "relative"
        )
      ]}>
        <span
          :for={mark <- @scale.marks}
          class={[
            "absolute tabular-nums",
            if(@overlay_labels,
              do:
                "max-md:left-0 max-md:-translate-y-full max-md:rounded max-md:bg-base-100/80 max-md:px-0.5 md:right-0 md:-translate-y-1/2",
              else: "right-0 -translate-y-1/2"
            )
          ]}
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
          class={["block w-full overflow-visible", @height, @xs && "cursor-crosshair touch-pan-y"]}
          role="img"
          aria-label={@label}
          phx-hook=".PickPoint"
          data-xs={@xs && Jason.encode!(@xs)}
          data-points={@points && Jason.encode!(@points)}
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
          <line
            :if={@xs}
            data-hover-line
            y1="0"
            y2="300"
            style="display: none"
            class="pointer-events-none stroke-base-content/40"
            vector-effect="non-scaling-stroke"
          />
        </svg>
        <div class="flex justify-between text-[11px] opacity-60">
          <span :for={label <- @x_labels}>{label}</span>
        </div>
      </div>
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".PickPoint">
      // O hover é todo no navegador, para acompanhar o mouse sem ida ao
      // servidor. Só o clique fixa a data.
      export default {
        mounted() {
          // Os gráficos sem data-xs não escolhem data.
          if (!this.el.dataset.xs) return
          this.pointer = null
          // Posição do ponteiro nas unidades do viewBox (1000 x 300).
          const position = e => {
            const box = this.el.getBoundingClientRect()
            const clamp = (value, max) => Math.min(max, Math.max(0, value))
            return {
              x: clamp((e.clientX - box.left) / box.width * 1000, 1000),
              y: clamp((e.clientY - box.top) / box.height * 300, 300)
            }
          }
          // Só o mouse passa por cima; o toque fixa a data pelo clique.
          this.el.addEventListener("pointermove", e => {
            if (e.pointerType !== "mouse") return
            this.pointer = position(e)
            this.draw()
          })
          this.el.addEventListener("pointerleave", e => {
            if (e.pointerType !== "mouse") return
            this.pointer = null
            this.restore()
          })
          this.el.addEventListener("click", e => this.pushEvent("pick", {index: this.nearest(position(e).x)}))
        },
        // O servidor redesenha por cima do hover; reaplica se o mouse continua ali.
        updated() {
          this.saved = null
          if (this.pointer != null) this.draw()
        },
        nearest(x) {
          const xs = JSON.parse(this.el.dataset.xs)
          return xs.reduce((best, value, i) => Math.abs(value - x) < Math.abs(xs[best] - x) ? i : best, 0)
        },
        targets() {
          return this.el.closest("[data-hover-scope]").querySelectorAll("[data-hover]")
        },
        // A série sob o mouse: a área que o contém ou a linha a até 14px.
        seriesAt({x, y}) {
          const box = this.el.getBoundingClientRect()
          const [sx, sy] = [box.width / 1000, box.height / 300]
          let found = null
          let best = 14
          for (const path of this.el.querySelectorAll("path[data-series-id]")) {
            if (path.dataset.series === "area") {
              if (path.isPointInFill(new DOMPoint(x, y))) return path.dataset.seriesId
              continue
            }
            let from = null
            for (const [, command, args] of path.getAttribute("d").matchAll(/([ML])([^MLhZ]+)/g)) {
              const [px, py] = args.trim().split(" ").map(Number)
              const to = [(px - x) * sx, (py - y) * sy]
              // Distância do mouse (na origem) ao trecho entre `from` e `to`.
              const [ax, ay] = command === "L" ? from : to
              const [dx, dy] = [to[0] - ax, to[1] - ay]
              const t = Math.min(1, Math.max(0, -(ax * dx + ay * dy) / (dx * dx + dy * dy || 1)))
              const distance = Math.hypot(ax + t * dx, ay + t * dy)
              if (distance < best) [best, found] = [distance, path.dataset.seriesId]
              from = to
            }
          }
          return found
        },
        highlight(id) {
          for (const path of this.el.querySelectorAll("path[data-series-id]")) {
            const active = path.dataset.seriesId === id
            path.style.transition = "opacity 150ms, stroke-width 150ms"
            path.style.opacity = id && !active ? "0.25" : ""
            // Nas linhas; os pontos isolados já são grossos e crescem um pouco mais.
            const width = path.dataset.series === "line" ? "4px" : path.dataset.series ? "" : "7px"
            path.style.strokeWidth = active ? width : ""
          }
          const scope = this.el.closest("[data-hover-scope]")
          for (const card of scope.querySelectorAll("[data-series-card]")) {
            card.toggleAttribute("data-active", card.dataset.seriesCard === id)
          }
        },
        draw() {
          const line = this.el.querySelector("[data-hover-line]")
          line.setAttribute("x1", this.pointer.x)
          line.setAttribute("x2", this.pointer.x)
          line.style.display = ""

          const point = JSON.parse(this.el.dataset.points)[this.nearest(this.pointer.x)]
          this.saved ||= new Map([...this.targets()].map(el => [el, el.textContent]))
          this.targets().forEach(el => el.textContent = point[el.dataset.hover] ?? "")
          this.highlight(this.seriesAt(this.pointer))
        },
        restore() {
          this.el.querySelector("[data-hover-line]").style.display = "none"
          this.saved?.forEach((text, el) => el.textContent = text)
          this.saved = null
          this.highlight(null)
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
