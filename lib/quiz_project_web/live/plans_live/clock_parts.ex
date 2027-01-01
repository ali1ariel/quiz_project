defmodule QuizProjectWeb.PlansLive.ClockParts do
  @moduledoc """
  Tela do cronômetro simples (aba da listagem). Um cronômetro por usuário,
  sincronizado entre aparelhos: à esquerda a configuração (parado) ou o resumo
  (rodando, pausado, finalizado); à direita o palco com o anel. O palco usa as
  mesmas peças da execução de plano (`RunParts`); o hook `.ClockRun` anda o
  tempo no navegador a partir do snapshot do servidor.
  """
  use QuizProjectWeb, :html

  alias QuizProject.Plans.Duration
  alias QuizProject.Plans.Palette
  alias QuizProject.Plans.Sounds

  import QuizProjectWeb.PlansLive.EditParts,
    only: [countdown_button: 1, duration_field: 1, sound_field: 1, swatches: 1]

  import QuizProjectWeb.PlansLive.RunParts,
    only: [play_pause: 1, ring_face: 1, status_chip: 1, vars: 1]

  attr :clock, :map, required: true, doc: "snapshot de `QuizProject.Clocks`"
  attr :duration_text, :string, required: true
  attr :duration_error?, :boolean, default: false
  attr :focus?, :boolean, default: false

  def screen(assigns) do
    assigns = assign(assigns, :countdown?, assigns.clock.mode == :countdown)

    ~H"""
    <div
      id="clock-screen"
      phx-hook=".ClockRun"
      data-status={@clock.status}
      data-mode={@clock.mode}
      data-elapsed-ms={@clock.elapsed_ms}
      data-duration-ms={@clock.duration_ms}
      data-snapshot-at={DateTime.to_unix(@clock.server_now, :microsecond)}
      data-alert-sound={Sounds.playable(@clock.sound)}
      data-countdown-sound={if(@countdown? and !@clock.mute_countdown, do: Sounds.countdown())}
      class="flex flex-wrap items-start justify-center gap-5"
    >
      <.config_form
        :if={@clock.status == :idle}
        clock={@clock}
        duration_text={@duration_text}
        duration_error?={@duration_error?}
      />
      <.summary :if={@clock.status != :idle} clock={@clock} />
      <.stage clock={@clock} />
      <.focus :if={@focus? and @clock.status in [:running, :paused]} clock={@clock} />
    </div>

    <script :type={Phoenix.LiveView.ColocatedHook} name=".ClockRun">
      export default {
        mounted() {
          this.beeper = window.QuizTimer.beeper()
          this.wakeLock = window.QuizTimer.wakeLock()
          this.cancelAlert = null
          this.lastPush = 0
          this.handleEvent("play_sound", ({id}) => window.QuizAlarm?.play(id))
          this.syncFromDataset()
          this.interval = setInterval(() => this.tick(), 250)
          // Voltar para a aba reavalia o alerta: se o fim passou enquanto ela
          // estava oculta, o agendamento cai em vez de soar tarde.
          this.onVisible = () => {
            if (document.visibilityState === "visible") {
              this.tick()
              this.armAlert()
              this.wakeLock.sync(this.status === "running")
            }
          }
          document.addEventListener("visibilitychange", this.onVisible)
          this.tick()
          this.startPaint()
          this.wakeLock.sync(this.status === "running")
        },
        updated() {
          this.syncFromDataset()
          this.tick()
          this.wakeLock.sync(this.status === "running")
        },
        destroyed() {
          cancelAnimationFrame(this.frame)
          clearInterval(this.interval)
          document.removeEventListener("visibilitychange", this.onVisible)
          this.cancelAlert?.()
          window.QuizAlarm?.keepAwake(this.el.id, false)
          this.wakeLock.release()
        },
        syncFromDataset() {
          const d = this.el.dataset
          this.status = d.status
          this.mode = d.mode
          // Re-renders sem snapshot novo (foco, formulário) não mexem na âncora.
          const anchor = `${d.snapshotAt}|${d.status}|${d.elapsedMs}`
          if (anchor !== this.anchor) {
            this.anchor = anchor
            this.baseElapsed = parseInt(d.elapsedMs, 10)
            this.syncedAt = Date.now()
          }
          this.duration = d.durationMs === "" ? null : parseInt(d.durationMs, 10)
          this.alertSound = d.alertSound
          this.countdownSound = d.countdownSound
          if (this.status !== "running") this.beeper.reset()
          window.QuizAlarm?.preload([this.alertSound, this.countdownSound])
          this.armAlert()
        },
        // O alerta do fim não espera o `tick`: fica agendado no relógio do
        // AudioContext, que não é throttled em aba oculta. Count-up sem limite
        // não tem fim para agendar.
        armAlert() {
          this.cancelAlert?.()
          this.cancelAlert = null
          window.QuizAlarm?.keepAwake(this.el.id, this.status === "running")
          if (this.status !== "running" || !this.duration) return
          const remaining = this.duration - (this.baseElapsed + Math.max(0, Date.now() - this.syncedAt))
          if (remaining <= 0) return
          this.cancelAlert = window.QuizAlarm?.schedule(this.alertSound, remaining)
        },
        tick() {
          const down = this.mode === "countdown"
          let elapsed = this.baseElapsed
          if (this.status === "running") elapsed += Math.max(0, Date.now() - this.syncedAt)
          if (this.duration) elapsed = Math.min(elapsed, this.duration)

          const remaining = this.duration ? Math.max(0, this.duration - elapsed) : null
          const secs = down ? Math.ceil(remaining / 1000) : Math.floor(elapsed / 1000)
          this.setText("step-time", window.QuizTimer.clock(secs))

          this.paint()

          if (this.status !== "running" || remaining === null) return

          if (down) this.beeper.tick(remaining, this.countdownSound)
          if (remaining === 0) this.ended()
        },
        // Anel e barra andam a cada quadro (60 fps); o `tick` (250 ms) cuida do
        // texto, do bip e do fim, e segue rodando em aba oculta.
        startPaint() {
          const loop = () => {
            if (this.status === "running") this.paint()
            this.frame = requestAnimationFrame(loop)
          }
          this.frame = requestAnimationFrame(loop)
        },
        paint() {
          if (!this.duration) return
          let elapsed = this.baseElapsed
          if (this.status === "running") elapsed += Math.max(0, Date.now() - this.syncedAt)
          elapsed = Math.min(elapsed, this.duration)

          const fraction =
            this.mode === "countdown" ? (this.duration - elapsed) / this.duration : elapsed / this.duration
          this.each("ring", (el) => el.setAttribute("stroke-dasharray", `${fraction * 100} 100`))
          this.each("step-bar", (el) => (el.style.width = `${fraction * 100}%`))
        },
        // O som já saiu (ou foi cancelado) por `armAlert`; aqui só falta avisar
        // o servidor.
        ended() {
          // O relógio do servidor pode estar uns ms atrás: repete até virar finalizado.
          const now = Date.now()
          if (now - this.lastPush > 600) {
            this.lastPush = now
            this.pushEvent("sync_clock", {})
          }
        },
        setText(role, text) {
          this.each(role, (el) => {
            if (el.textContent !== text) el.textContent = text
          })
        },
        each(role, fn) {
          this.el.querySelectorAll(`[data-role="${role}"]`).forEach(fn)
        }
      }
    </script>
    """
  end

  attr :clock, :map, required: true
  attr :duration_text, :string, required: true
  attr :duration_error?, :boolean, required: true

  defp config_form(assigns) do
    assigns = assign(assigns, :countdown?, assigns.clock.mode == :countdown)

    ~H"""
    <section
      id="clock-config"
      class="flex min-w-0 max-w-[32.5rem] flex-[1_1_22rem] flex-col gap-5 rounded-3xl border border-base-300 bg-base-100 p-6 shadow-sm"
    >
      <.form for={%{}} as={:clock} id="clock-form" phx-change="configure" phx-submit="configure">
        <div class="flex flex-col gap-5">
          <div>
            <p class="text-xs font-bold uppercase tracking-[0.08em] opacity-70">Configuração</p>
            <input
              id="clock-name"
              name="clock[name]"
              value={@clock.name}
              maxlength="80"
              placeholder="Nome do cronômetro"
              aria-label="Nome do cronômetro"
              autocomplete="off"
              phx-debounce="400"
              class="mt-1.5 block w-full border-0 border-b-2 border-base-300 bg-transparent py-1 text-2xl font-bold tracking-tight outline-none transition focus:border-primary"
            />
          </div>

          <div class="flex flex-col gap-2">
            <span class="text-sm font-semibold opacity-80">Modo</span>
            <div id="clock-modes" class="flex w-fit rounded-xl bg-base-200 p-0.5 text-sm">
              <button
                :for={{mode, label} <- [countdown: "Countdown", countup: "Count-up"]}
                id={"clock-mode-#{mode}"}
                type="button"
                phx-click="set_mode"
                phx-value-mode={mode}
                aria-pressed={to_string(mode == @clock.mode)}
                class={[
                  "rounded-lg px-4 py-2 transition",
                  if(mode == @clock.mode,
                    do: "bg-base-100 font-semibold shadow-sm",
                    else: "opacity-70 hover:opacity-100"
                  )
                ]}
              >
                {label}
              </button>
            </div>
          </div>

          <div class="flex flex-col gap-2">
            <label for="clock-duration" class="text-sm font-semibold opacity-80">
              {if(@countdown?, do: "Duração", else: "Limite (opcional)")}
            </label>
            <div class="flex items-center gap-3">
              <.duration_field
                id="clock-duration"
                name="clock[duration]"
                value={@duration_text}
                invalid?={@duration_error?}
                placeholder="Sem limite"
                class="h-10 w-28 text-base"
              />
              <span class="text-sm opacity-70">
                {if(@countdown?,
                  do: "Digite só números: 500 vira 05:00",
                  else: "Vazio: conta sem parar"
                )}
              </span>
            </div>
            <p :if={@duration_error?} id="clock-duration-error" class="text-sm text-error">
              Use segundos (40) ou minutos e segundos (1:30).
            </p>
          </div>

          <div class="flex flex-col gap-2">
            <span class="text-sm font-semibold opacity-80">Cor</span>
            <.swatches id="clock" current={@clock.color} colors={Palette.keys()} size="size-7" />
          </div>

          <div class="flex flex-col gap-2">
            <span class="text-sm font-semibold opacity-80">Som ao terminar</span>
            <div class="flex flex-wrap items-center gap-2">
              <div class="min-w-0 max-w-72 flex-1 basis-56">
                <.sound_field
                  id="clock"
                  name="clock[sound]"
                  value={@clock.sound}
                  label="Som ao terminar"
                  class="select select-sm w-full"
                />
              </div>
              <.countdown_button
                :if={@countdown?}
                id="clock"
                muted?={@clock.mute_countdown}
                class="h-10"
              />
            </div>
            <span class="text-sm opacity-70">
              O ícone 123 liga ou desliga o bip dos 3 últimos segundos.
            </span>
          </div>
        </div>
      </.form>
      <.history_button />
    </section>
    """
  end

  attr :clock, :map, required: true

  defp summary(assigns) do
    ~H"""
    <section
      id="clock-summary"
      class="flex min-w-0 max-w-sm flex-[1_1_18rem] flex-col gap-4 rounded-3xl border border-base-300 bg-base-100 p-6 shadow-sm"
    >
      <p class="text-xs font-bold uppercase tracking-[0.08em] opacity-70">Em uso</p>
      <dl class="grid grid-cols-[auto_1fr] gap-x-4 gap-y-3 text-sm">
        <dt class="opacity-70">Modo</dt>
        <dd class="text-right font-semibold">{mode_label(@clock.mode)}</dd>
        <dt class="opacity-70">{if(@clock.mode == :countdown, do: "Duração", else: "Limite")}</dt>
        <dd class="text-right font-mono font-semibold">{duration_label(@clock)}</dd>
        <dt class="opacity-70">Cor</dt>
        <dd class="flex justify-end">
          <span class="size-5 rounded-md" style={"background: #{Palette.hex(@clock.color)}"}></span>
        </dd>
        <dt class="opacity-70">Som</dt>
        <dd class="text-right font-semibold">{sound_label(@clock.sound)}</dd>
      </dl>
      <button
        id="clock-edit"
        type="button"
        phx-click="reset"
        data-confirm={
          if(@clock.status in [:running, :paused], do: "Parar o cronômetro e voltar à configuração?")
        }
        class="inline-flex h-11 items-center justify-center rounded-xl border border-base-300 px-4 text-sm font-semibold transition hover:border-primary hover:text-primary"
      >
        {if(@clock.status == :finished, do: "Editar configuração", else: "Parar e editar")}
      </button>
      <.history_button />
    </section>
    """
  end

  defp history_button(assigns) do
    ~H"""
    <button
      id="clock-history-open"
      type="button"
      phx-click="open_history"
      class="inline-flex h-11 items-center justify-center rounded-xl border border-base-300 px-4 text-sm font-semibold transition hover:border-primary hover:text-primary"
    >
      Histórico
    </button>
    """
  end

  attr :rows, :any, required: true, doc: "stream de `QuizProject.Clocks.Session`"

  @doc "Modal com as execuções passadas do cronômetro simples."
  def history_modal(assigns) do
    ~H"""
    <div
      id="clock-history"
      class="fixed inset-0 z-50 flex items-center justify-center p-4"
      phx-window-keydown="close_history"
      phx-key="escape"
    >
      <div class="absolute inset-0 bg-black/50" phx-click="close_history"></div>
      <section
        role="dialog"
        aria-modal="true"
        aria-labelledby="clock-history-title"
        class="relative flex max-h-[85vh] w-full max-w-lg flex-col gap-4 rounded-3xl border border-base-300 bg-base-100 p-6 shadow-xl"
      >
        <div class="flex items-center justify-between gap-4">
          <h2 id="clock-history-title" class="text-xl font-bold tracking-tight">Histórico</h2>
          <button
            id="clock-history-close"
            type="button"
            phx-click="close_history"
            class="inline-flex h-10 items-center rounded-xl border border-base-300 px-4 text-sm font-semibold transition hover:border-primary hover:text-primary"
          >
            Fechar
          </button>
        </div>
        <ul
          id="clock-history-list"
          phx-update="stream"
          class="-mx-1 flex flex-col overflow-y-auto px-1"
        >
          <li
            id="clock-history-empty"
            class="hidden rounded-2xl border border-dashed border-base-300 p-6 text-center text-sm opacity-70 only:block"
          >
            Nenhuma execução ainda. Elas aparecem aqui depois que você iniciar o cronômetro.
          </li>
          <li
            :for={{id, session} <- @rows}
            id={id}
            class="flex items-center gap-3 border-b border-base-300 py-3 last:border-b-0"
          >
            <span
              class="size-3 shrink-0 rounded-full"
              style={"background: #{Palette.hex(session.color)}"}
            ></span>
            <div class="min-w-0 flex-1">
              <p class="truncate font-semibold">{session.name || "Cronômetro"}</p>
              <p class="text-xs opacity-70">
                {started_label(session)} · {mode_label(session.mode)} · {planned_label(session)}
              </p>
            </div>
            <p class={[
              "shrink-0 text-right text-sm font-semibold",
              session.outcome == :in_progress && "opacity-70"
            ]}>
              {outcome_label(session)}
            </p>
          </li>
        </ul>
      </section>
    </div>
    """
  end

  # Horário de Brasília, UTC-3 fixo (ver `QuizProject.Priorities.Clock`).
  defp started_label(%{started_at: at}),
    do: at |> DateTime.add(-3, :hour) |> Calendar.strftime("%d/%m %H:%M")

  defp planned_label(%{planned_ms: nil}), do: "sem limite"
  defp planned_label(%{planned_ms: ms}), do: Duration.clock(ms)

  defp outcome_label(%{outcome: :in_progress}), do: "Ainda não concluído"

  defp outcome_label(%{outcome: :completed, elapsed_ms: ms}),
    do: "Concluído · #{Duration.clock(ms)}"

  defp outcome_label(%{outcome: :concluded, elapsed_ms: ms}),
    do: "Concluído antes do fim · #{Duration.clock(ms)}"

  defp outcome_label(%{outcome: :stopped, elapsed_ms: ms}), do: "Parado em #{Duration.clock(ms)}"

  attr :clock, :map, required: true

  defp stage(assigns) do
    clock = assigns.clock

    assigns =
      assign(assigns,
        percent: ring_percent(clock),
        time: ring_time(clock),
        caption:
          if(clock.duration_ms, do: "de #{Duration.clock(clock.duration_ms)}", else: "sem limite"),
        name: clock.name || "Cronômetro"
      )

    ~H"""
    <section
      id="clock-stage"
      class="flex min-w-0 max-w-[37.5rem] flex-[1.4_1_26rem] flex-col items-center gap-5 rounded-[2rem] border border-base-300 bg-base-100 px-4 py-8 shadow-sm sm:px-6"
      style={vars(if(@clock.status == :finished, do: "green", else: @clock.color))}
    >
      <div class="flex flex-wrap items-center justify-center gap-2">
        <span class="rounded-full bg-base-200 px-3.5 py-1.5 text-xs font-semibold">
          {mode_label(@clock.mode)}
        </span>
        <.status_chip id="clock-status" status={@clock.status} />
      </div>

      <h2
        id="clock-title"
        class="max-w-full truncate text-3xl font-bold tracking-tight text-(color:--c) sm:text-4xl dark:text-(color:--c-dark)"
      >
        {@name}
      </h2>

      <.ring_face
        percent={@percent}
        time={@time}
        caption={@caption}
        dotted?={is_nil(@clock.duration_ms)}
      />

      <button
        :if={@clock.status == :idle}
        id="clock-start"
        type="button"
        phx-click="play"
        class="inline-flex h-14 w-full max-w-md items-center justify-center gap-2.5 rounded-2xl bg-primary text-lg font-bold text-primary-content shadow-sm transition hover:opacity-90"
      >
        <.icon name="hero-play-solid" class="size-5" /> Iniciar cronômetro
      </button>

      <div
        :if={@clock.status in [:running, :paused]}
        id="clock-controls"
        class="flex items-center gap-6"
      >
        <button
          id="clock-reset"
          type="button"
          phx-click="reset"
          aria-label="Parar e voltar à configuração"
          data-confirm="Parar o cronômetro e voltar à configuração?"
          class="inline-flex size-14 items-center justify-center rounded-full border border-base-300 bg-base-200 transition hover:border-primary hover:text-primary"
        >
          <.icon name="hero-arrow-path" class="size-6" />
        </button>
        <.play_pause id="clock-toggle" status={@clock.status} />
        <button
          id="clock-focus-open"
          type="button"
          phx-click="toggle_focus"
          aria-label="Modo foco"
          class="inline-flex size-14 items-center justify-center rounded-full border border-base-300 bg-base-200 transition hover:border-primary hover:text-primary"
        >
          <.icon name="hero-arrows-pointing-out" class="size-6" />
        </button>
      </div>

      <div :if={@clock.status == :finished} class="flex w-full flex-col items-center gap-2">
        <button
          id="clock-restart"
          type="button"
          phx-click="restart"
          class="inline-flex h-14 w-full max-w-md items-center justify-center gap-2.5 rounded-2xl bg-primary text-lg font-bold text-primary-content shadow-sm transition hover:opacity-90"
        >
          <.icon name="hero-arrow-path" class="size-5" /> Iniciar de novo
        </button>
      </div>

      <p class="flex items-center gap-1.5 text-sm opacity-70">
        <span class="size-[7px] rounded-full bg-success"></span>
        Sincronizado com seus outros aparelhos
      </p>
    </section>
    """
  end

  attr :clock, :map, required: true

  defp focus(assigns) do
    assigns =
      assign(assigns,
        time: ring_time(assigns.clock),
        name: assigns.clock.name || "Cronômetro"
      )

    ~H"""
    <div
      id="clock-focus"
      class="fixed inset-0 z-50 flex flex-col gap-4 px-5 py-5 text-white sm:px-14 sm:py-9"
      style={"background: #{Palette.hex(@clock.color)}"}
    >
      <div class="flex items-start justify-between gap-4">
        <p class="truncate text-lg font-semibold">{@name}</p>
        <button
          id="clock-focus-close"
          type="button"
          phx-click="toggle_focus"
          class="inline-flex h-12 shrink-0 items-center gap-2.5 rounded-2xl border border-white/40 bg-black/20 px-5 text-sm font-semibold transition hover:bg-black/30"
        >
          <.icon name="hero-arrows-pointing-in" class="size-5" /> Sair do foco
        </button>
      </div>
      <div class="flex flex-1 flex-col items-center justify-center gap-4 text-center">
        <p
          id="clock-focus-time"
          data-role="step-time"
          class="font-mono text-[clamp(5.5rem,27vw,21rem)] font-bold leading-none tracking-tighter tabular-nums"
        >
          {@time}
        </p>
        <div
          :if={@clock.duration_ms}
          class="h-3 w-full max-w-3xl overflow-hidden rounded-full bg-black/30"
        >
          <div
            data-role="step-bar"
            class="h-full rounded-full bg-white"
            style={"width: #{ring_percent(@clock)}%"}
          >
          </div>
        </div>
      </div>
      <div class="flex justify-center pb-2">
        <button
          id="clock-focus-toggle"
          type="button"
          phx-click={if(@clock.status == :running, do: "pause", else: "play")}
          aria-label={if(@clock.status == :running, do: "Pausar", else: "Retomar")}
          class="inline-flex size-20 items-center justify-center rounded-full bg-white text-neutral transition hover:scale-105 sm:size-24"
        >
          <.icon
            name={if(@clock.status == :running, do: "hero-pause-solid", else: "hero-play-solid")}
            class="size-1/2"
          />
        </button>
      </div>
    </div>
    """
  end

  def mode_label(:countdown), do: "Countdown"
  def mode_label(:countup), do: "Count-up"

  defp duration_label(%{duration_ms: nil}), do: "Sem limite"
  defp duration_label(%{duration_ms: ms}), do: Duration.clock(ms)

  defp sound_label("none"), do: "Sem som"

  defp sound_label(id) do
    case Enum.find(Sounds.catalog(), &(&1.id == id)) do
      nil -> "Padrão"
      %{label: label} -> label
    end
  end

  # Countdown mostra o que falta (cheio ao começar); count-up com limite, o que passou.
  defp ring_percent(%{duration_ms: nil}), do: 0.0

  defp ring_percent(%{mode: :countdown, duration_ms: d, remaining_ms: r}),
    do: Float.round(r / d * 100, 2)

  defp ring_percent(%{duration_ms: d, elapsed_ms: e}), do: Float.round(min(e, d) / d * 100, 2)

  defp ring_time(%{mode: :countdown, remaining_ms: r}), do: ceil_clock(r)
  defp ring_time(%{elapsed_ms: e}), do: Duration.clock(e)

  defp ceil_clock(ms), do: Duration.clock(div(ms + 999, 1000) * 1000)
end
