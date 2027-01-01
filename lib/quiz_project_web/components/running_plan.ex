defmodule QuizProjectWeb.RunningPlan do
  @moduledoc """
  Atalho da execução de plano na barra de navegação e o resumo que ele abre.

  O servidor renderiza o estado (assign `running_plan` do hook
  `:notify_running_plan`); o tempo corre no cliente (hook `.RunningPlan`), que
  também toca os alertas de som em qualquer tela enquanto não estiver mudo. O
  mudo vale só para o aparelho (`localStorage`) e é o mesmo da tela de execução.
  """
  use QuizProjectWeb, :html

  import QuizProjectWeb.PlansLive.RunParts, only: [run_bar: 1, vars: 1, step_clock: 1]

  attr :run, :map, required: true

  def widget(%{run: %{status: :finished}} = assigns) do
    ~H"""
    <.link
      id="running-plan-done"
      navigate={~p"/plans/#{@run.plan_id}/run"}
      phx-hook=".PlanDone"
      data-clock-id={@run.clock_id}
      title={"Ver a tela final de #{@run.name}"}
      class="inline-flex h-11 max-w-56 flex-none items-center gap-2 rounded-full border border-success/60 bg-success/15 px-4 text-sm font-semibold text-success transition hover:bg-success/25 md:h-10"
    >
      <.icon name="hero-check-circle-solid" class="size-4 shrink-0" />
      <span class="truncate">Plano concluído</span>
    </.link>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".PlanDone">
      const KEY = "quiz:plan-done-seen"

      export default {
        mounted() {
          this.el.addEventListener("click", () => localStorage.setItem(KEY, this.el.dataset.clockId))
          this.sync()
        },
        updated() {
          this.sync()
        },
        // Já aberto neste aparelho: o atalho não volta.
        sync() {
          this.el.hidden = localStorage.getItem(KEY) === this.el.dataset.clockId
        }
      }
    </script>
    """
  end

  def widget(assigns) do
    run = assigns.run

    step =
      run.step || %{index: 0, name: run.name, color: "gray", start_ms: 0, end_ms: run.total_ms}

    span = max(step.end_ms - step.start_ms, 1)

    assigns =
      assigns
      |> assign(:step, step)
      |> assign(:left_ms, max(step.end_ms - run.elapsed_ms, 0))
      |> assign(:fraction, min(max((run.elapsed_ms - step.start_ms) / span, 0.0), 1.0))
      |> assign(:plan_pct, if(run.total_ms > 0, do: run.elapsed_ms / run.total_ms * 100, else: 0))
      |> assign(:done_count, Enum.count(run.activities, & &1.done?))

    ~H"""
    <div
      id="running-plan"
      phx-hook=".RunningPlan"
      class="group/rp relative flex-none"
      style={vars(@step.color)}
      data-status={@run.status}
      data-elapsed-ms={@run.elapsed_ms}
      data-total-ms={@run.total_ms}
      data-step-index={@step.index}
      data-step-end={@step.end_ms}
      data-alerts={Jason.encode!(@run.alerts)}
      data-countdown-sound={@run.countdown_sound}
    >
      <div
        id="running-plan-pill"
        class={[
          "relative flex h-11 items-center overflow-hidden rounded-full border pr-1 text-sm transition md:h-10",
          if(@run.status == :running,
            do: "border-primary/60 bg-primary/10 text-primary",
            else: "border-base-300 bg-base-100 opacity-90"
          )
        ]}
        style={vars(@step.color)}
      >
        <button
          id="running-plan-toggle"
          type="button"
          phx-click={if(@run.status == :running, do: "rp_pause", else: "rp_play")}
          aria-label={if(@run.status == :running, do: "Pausar o plano", else: "Retomar o plano")}
          class="inline-flex size-10 shrink-0 items-center justify-center rounded-full transition hover:text-primary md:size-9"
        >
          <.icon
            name={if(@run.status == :running, do: "hero-pause-solid", else: "hero-play-solid")}
            class="size-4"
          />
        </button>
        <button
          id="running-plan-open"
          type="button"
          phx-click="rp_open"
          aria-label={"Abrir o resumo de #{@run.name}"}
          class="flex h-full min-w-0 items-center gap-2 px-1 text-left font-semibold"
        >
          <span data-role="step-time" class="font-mono tabular-nums">{step_clock(@left_ms)}</span>
        </button>
        <.mute_button id="running-plan-mute" class="size-8 md:size-7" />
        <span
          data-role="plan-line"
          class="pointer-events-none absolute bottom-0 left-0 h-0.5 bg-current opacity-60"
          style={"width: #{Float.round(@plan_pct * 1.0, 2)}%"}
        ></span>
      </div>

      <%!-- o nome e a etapa abrem abaixo da pílula: alargá-la cobria os botões do header --%>
      <div
        :if={!@run.open?}
        id="running-plan-peek"
        class="pointer-events-none absolute right-0 top-full z-50 mt-2 hidden w-56 flex-col rounded-xl border border-base-300 bg-base-100 px-3 py-2 text-left text-xs leading-tight shadow-lg md:group-focus-within/rp:flex md:group-hover/rp:flex"
      >
        <span id="running-plan-name" class="truncate font-semibold">{@run.name}</span>
        <span class="truncate opacity-80">
          <span class="mr-1 inline-block size-1.5 rounded-full bg-(color:--c) dark:bg-(color:--c-dark)">
          </span>
          {@step.name} · etapa {@step.index + 1} de {@run.step_count}
        </span>
      </div>

      <div
        :if={@run.open?}
        id="running-plan-modal"
        class="fixed inset-0 z-[70]"
        phx-window-keydown="rp_close"
        phx-key="escape"
      >
        <div class="absolute inset-0 bg-black/30" phx-click="rp_close"></div>
        <section
          id="running-plan-summary"
          role="dialog"
          aria-label={"Resumo de #{@run.name}"}
          class={[
            "absolute overflow-hidden rounded-2xl border border-base-300 bg-base-100 shadow-2xl transition-[width] duration-200",
            "max-sm:inset-x-0 max-sm:bottom-0 max-sm:rounded-b-none sm:right-6 sm:top-16 lg:right-8",
            if(@run.panel?, do: "sm:w-[800px]", else: "sm:w-[440px]")
          ]}
        >
          <div class={[
            "grid sm:h-[300px]",
            @run.panel? && "sm:grid-cols-2"
          ]}>
            <div class="flex min-h-0 flex-col gap-3 p-5" style={vars(@step.color)}>
              <div class="flex items-center gap-2">
                <span
                  id="running-plan-chip"
                  class={[
                    "rounded-full px-2.5 py-1 text-xs font-semibold",
                    if(@run.status == :running,
                      do: "bg-primary/15 text-primary",
                      else: "bg-base-200 opacity-80"
                    )
                  ]}
                >
                  <%= cond do %>
                    <% @run.status == :running -> %>
                      Rodando
                    <% @run[:auto_paused?] -> %>
                      Pausa ao terminar
                    <% true -> %>
                      Pausado
                  <% end %>
                </span>
                <h2 id="running-plan-title" class="min-w-0 flex-1 truncate font-bold">{@run.name}</h2>
                <button
                  type="button"
                  phx-click="rp_close"
                  aria-label="Fechar"
                  class="inline-flex size-8 items-center justify-center rounded-full transition hover:bg-base-200 sm:hidden"
                >
                  <.icon name="hero-x-mark" class="size-5" />
                </button>
              </div>

              <div class="rounded-xl bg-base-200 px-4 py-3">
                <p class="truncate text-sm font-semibold text-(color:--c) dark:text-(color:--c-dark)">
                  {@step.name} · etapa {@step.index + 1} de {@run.step_count}
                </p>
                <p
                  id="running-plan-time"
                  data-role="step-time"
                  class="font-mono text-4xl font-bold tabular-nums"
                >
                  {step_clock(@left_ms)}
                </p>
              </div>

              <.run_bar
                segments={@run.segments}
                current={@step.index}
                fraction={@fraction}
                playhead={Float.round(@plan_pct * 1.0, 2)}
                class="h-2.5"
              />

              <div
                :if={@run.upcoming != []}
                id="running-plan-upcoming"
                class="min-h-0 space-y-1 text-sm"
              >
                <p class="text-xs font-semibold uppercase tracking-wide opacity-60">A seguir</p>
                <p
                  :for={next <- @run.upcoming}
                  class="flex items-center gap-2 truncate"
                  style={vars(next.color)}
                >
                  <span class="size-2 shrink-0 rounded-full bg-(color:--c) dark:bg-(color:--c-dark)"></span>
                  {next.name}
                </p>
              </div>

              <div class="mt-auto flex items-center justify-between gap-2 text-xs opacity-80">
                <span :if={@run.more > 0}>e mais {@run.more} {if(@run.more == 1,
                  do: "etapa",
                  else: "etapas"
                )}</span>
                <span :if={@run.more == 0}></span>
                <button
                  :if={@run.activities != []}
                  id="running-plan-panel-toggle"
                  type="button"
                  phx-click="rp_panel"
                  aria-expanded={to_string(@run.panel?)}
                  class="inline-flex items-center gap-1 rounded-full bg-primary/10 px-3 py-1.5 font-semibold text-primary transition hover:bg-primary/20"
                >
                  Atividades {@done_count}/{length(@run.activities)}
                  <.icon
                    name={if(@run.panel?, do: "hero-chevron-left", else: "hero-chevron-right")}
                    class="size-3.5"
                  />
                </button>
              </div>
            </div>

            <div
              :if={@run.panel?}
              id="running-plan-activities"
              class="flex min-h-0 flex-col overflow-hidden border-t border-base-300 p-5 sm:border-l sm:border-t-0"
            >
              <div class="mb-1 flex items-baseline justify-between gap-2">
                <h3 class="font-bold">Atividades do plano</h3>
                <span class="text-xs opacity-70">
                  {@done_count} de {length(@run.activities)} concluídas
                </span>
              </div>
              <div class="mb-3 h-1.5 overflow-hidden rounded-full bg-base-200">
                <div
                  class="h-full rounded-full bg-primary transition-all"
                  style={"width: #{@done_count / max(length(@run.activities), 1) * 100}%"}
                >
                </div>
              </div>
              <.activity_list
                id="plan-activities"
                prefix="rp"
                activities={@run.activities}
                activity_event="rp_activity"
                task_event="rp_task"
                class="min-h-0 flex-1 overflow-y-auto max-sm:max-h-60"
              />
            </div>
          </div>

          <div class="flex items-center gap-2 border-t border-base-300 p-3">
            <button
              id="running-plan-modal-toggle"
              type="button"
              phx-click={if(@run.status == :running, do: "rp_pause", else: "rp_play")}
              class="inline-flex h-10 items-center gap-1.5 rounded-xl border border-base-300 px-4 text-sm font-semibold transition hover:border-primary hover:text-primary"
            >
              <.icon
                name={if(@run.status == :running, do: "hero-pause-solid", else: "hero-play-solid")}
                class="size-4"
              />
              {if(@run.status == :running, do: "Pausar", else: "Retomar")}
            </button>
            <.mute_button id="running-plan-modal-mute" labeled class="h-10 gap-1.5 px-4" />
            <.link
              id="running-plan-go"
              navigate={~p"/plans/#{@run.plan_id}/run"}
              class="inline-flex h-10 flex-1 items-center justify-center gap-1.5 rounded-xl bg-primary px-4 text-sm font-semibold text-primary-content transition hover:opacity-90"
            >
              Ir para o plano <.icon name="hero-arrow-right" class="size-4" />
            </.link>
          </div>
        </section>
      </div>

      <script :type={Phoenix.LiveView.ColocatedHook} name=".RunningPlan">
        const KEY = "quiz:plan-sound"

        export default {
          mounted() {
            this.beeper = window.QuizTimer.beeper()
            this.cancelAlert = null
            this.lastPush = 0
            this.sync()
            this.applyMute()
            this.onClick = (event) => {
              if (!event.target.closest("[data-role='mute']")) return
              event.preventDefault()
              localStorage.setItem(KEY, this.muted() ? "on" : "off")
              this.applyMute()
              this.armAlert()
              this.tick()
            }
            this.onStorage = (event) => {
              if (event.key !== KEY) return
              this.applyMute()
              this.armAlert()
            }
            this.onGesture = () => this.tick()
            // Voltar para a aba reavalia o alerta: se o fim da etapa passou
            // enquanto ela estava oculta, o agendamento cai em vez de soar tarde.
            this.onVisible = () => {
              if (document.visibilityState === "visible") {
                this.tick()
                this.armAlert()
              }
            }
            this.el.addEventListener("click", this.onClick)
            window.addEventListener("storage", this.onStorage)
            window.addEventListener("pointerdown", this.onGesture, {passive: true})
            window.addEventListener("keydown", this.onGesture, {passive: true})
            document.addEventListener("visibilitychange", this.onVisible)
            this.interval = setInterval(() => this.tick(), 250)
            this.tick()
          },
          updated() {
            this.sync()
            this.applyMute()
            this.tick()
          },
          destroyed() {
            clearInterval(this.interval)
            this.el.removeEventListener("click", this.onClick)
            window.removeEventListener("storage", this.onStorage)
            window.removeEventListener("pointerdown", this.onGesture)
            window.removeEventListener("keydown", this.onGesture)
            document.removeEventListener("visibilitychange", this.onVisible)
            this.cancelAlert?.()
            window.QuizAlarm?.keepAwake(this.el.id, false)
          },
          muted() {
            return localStorage.getItem(KEY) === "off"
          },
          applyMute() {
            this.el.dataset.muted = String(this.muted())
          },
          sync() {
            const d = this.el.dataset
            this.running = d.status === "running"
            // Re-render sem snapshot novo (resumo, mudo) não mexe na âncora.
            const anchor = `${d.status}|${d.elapsedMs}|${d.stepIndex}`
            if (anchor !== this.anchor) {
              this.anchor = anchor
              this.base = parseInt(d.elapsedMs, 10)
              this.syncedAt = Date.now()
            }
            this.total = parseInt(d.totalMs, 10)
            this.stepIndex = parseInt(d.stepIndex, 10)
            this.stepEnd = parseInt(d.stepEnd, 10)
            this.alerts = JSON.parse(d.alerts || "[]")
            this.countdownSound = d.countdownSound
            if (!this.running) this.beeper.reset()
            const sounds = this.alerts.map((a) => a[1])
            window.QuizAlarm?.preload([...sounds, this.countdownSound])
            this.armAlert()
          },
          // O alerta do fim da etapa não espera o `tick`: fica agendado no
          // relógio do AudioContext, que não é throttled em aba oculta.
          armAlert() {
            this.cancelAlert?.()
            this.cancelAlert = null
            window.QuizAlarm?.keepAwake(this.el.id, this.running)
            if (!this.running || this.muted()) return
            const elapsed = Math.min(this.base + Math.max(0, Date.now() - this.syncedAt), this.total)
            const remaining = this.stepEnd - elapsed
            if (remaining <= 0) return
            const alert = this.alerts[this.stepIndex] || []
            this.cancelAlert = window.QuizAlarm?.schedule(alert[1], remaining)
          },
          tick() {
            let elapsed = this.base
            if (this.running) elapsed += Math.max(0, Date.now() - this.syncedAt)
            elapsed = Math.min(elapsed, this.total)

            const remaining = Math.max(0, this.stepEnd - elapsed)
            const text = window.QuizTimer.clock(Math.ceil(remaining / 1000))
            this.el.querySelectorAll("[data-role='step-time']").forEach((el) => {
              if (el.textContent !== text) el.textContent = text
            })
            this.paint(elapsed)

            const blocked = !this.muted() && window.QuizAlarm?.blocked?.()
            this.el.querySelectorAll("[data-role='blocked']").forEach((el) => {
              el.classList.toggle("hidden", !blocked)
            })

            if (!this.running) return

            const alert = this.alerts[this.stepIndex] || []
            if (!this.muted() && alert[2]) this.beeper.tick(remaining, this.countdownSound)
            if (elapsed >= this.stepEnd) this.stepEnded()
          },
          paint(elapsed) {
            const line = this.el.querySelector("[data-role='plan-line']")
            if (line && this.total > 0) line.style.width = `${(elapsed / this.total) * 100}%`
            const head = this.el.querySelector("[data-role='playhead']")
            if (head && this.total > 0) head.style.left = `${(elapsed / this.total) * 100}%`
          },
          // O som já saiu (ou foi cancelado) por `armAlert`; aqui só falta avisar
          // o servidor de que a etapa virou.
          stepEnded() {
            // O relógio do servidor pode estar uns ms atrás: repete até a etapa virar.
            const now = Date.now()
            if (now - this.lastPush > 600) {
              this.lastPush = now
              this.pushEvent("running_plan_check", {})
            }
          }
        }
      </script>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :class, :string, default: nil
  attr :labeled, :boolean, default: false

  defp mute_button(assigns) do
    ~H"""
    <button
      id={@id}
      type="button"
      data-role="mute"
      class={[
        "relative inline-flex shrink-0 items-center justify-center rounded-full transition hover:text-primary",
        @labeled && "rounded-xl border border-base-300 text-sm font-semibold hover:border-primary",
        @class
      ]}
    >
      <span class="inline-flex items-center gap-1.5 group-data-[muted=true]/rp:hidden">
        <.icon name="hero-speaker-wave" class="size-4" />
        <span :if={@labeled}>Desligar som</span>
        <span class="sr-only">Desligar o som</span>
      </span>
      <span class="hidden items-center gap-1.5 group-data-[muted=true]/rp:inline-flex">
        <.icon name="hero-speaker-x-mark" class="size-4" />
        <span :if={@labeled}>Ligar som</span>
        <span class="sr-only">Ligar o som</span>
      </span>
      <span
        data-role="blocked"
        class="absolute right-1 top-1 hidden size-2 rounded-full bg-error"
        title="O navegador pode bloquear o som até o primeiro toque"
      ></span>
    </button>
    """
  end

  attr :id, :string, required: true
  attr :prefix, :string, required: true
  attr :activities, :list, required: true
  attr :activity_event, :string, required: true
  attr :task_event, :string, required: true
  attr :class, :string, default: nil

  @doc "Atividades do plano com checkbox, cada uma com seu checklist."
  def activity_list(assigns) do
    ~H"""
    <ul id={@id} class={["space-y-2", @class]}>
      <li :for={activity <- @activities} id={"#{@prefix}-activity-#{activity.id}"}>
        <.check
          id={"#{@prefix}-activity-check-#{activity.id}"}
          checked={activity.done?}
          label={activity.title}
          click={@activity_event}
          values={%{id: activity.id}}
          strong
        />
        <ul :if={activity.tasks != []} class="mt-1 space-y-1 pl-7">
          <li :for={task <- activity.tasks}>
            <.check
              id={"#{@prefix}-task-check-#{task.id}"}
              checked={task.done?}
              label={task.title}
              click={@task_event}
              values={%{activity: activity.id, task: task.id}}
            />
          </li>
        </ul>
      </li>
    </ul>
    """
  end

  attr :id, :string, required: true
  attr :checked, :boolean, required: true
  attr :label, :string, required: true
  attr :click, :string, required: true
  attr :values, :map, required: true
  attr :strong, :boolean, default: false

  defp check(assigns) do
    ~H"""
    <button
      id={@id}
      type="button"
      role="checkbox"
      aria-checked={to_string(@checked)}
      phx-click={@click}
      phx-value-id={@values[:id]}
      phx-value-activity={@values[:activity]}
      phx-value-task={@values[:task]}
      class="flex w-full items-start gap-2 rounded-lg px-1 py-0.5 text-left text-sm transition hover:bg-base-200"
    >
      <span class={[
        "mt-0.5 inline-flex size-4 shrink-0 items-center justify-center rounded border",
        if(@checked, do: "border-primary bg-primary text-primary-content", else: "border-base-300")
      ]}>
        <.icon :if={@checked} name="hero-check-micro" class="size-3" />
      </span>
      <span class={[@strong && "font-semibold", @checked && "line-through opacity-60"]}>{@label}</span>
    </button>
    """
  end
end
