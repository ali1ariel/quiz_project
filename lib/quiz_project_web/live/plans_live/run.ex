defmodule QuizProjectWeb.PlansLive.Run do
  @moduledoc """
  Execução de um plano. O estado vive num contador de `QuizProject.Clocks`
  (ver `QuizProject.Plans.Run`): play, pause e pular passam pelo servidor e o
  PubSub atualiza os outros dispositivos. O tempo corre no cliente (hook
  `.PlanRun`), que só avisa o servidor ao virar de etapa.
  """
  use QuizProjectWeb, :live_view

  alias QuizProject.Clocks
  alias QuizProject.Plans
  alias QuizProject.Plans.Duration
  alias QuizProject.Plans.Flatten
  alias QuizProject.Plans.Progress
  alias QuizProject.Plans.Executions
  alias QuizProject.Plans.Run
  alias QuizProject.Plans.Sounds
  alias QuizProject.Plans.Tree
  import QuizProjectWeb.PlansLive.Components, only: [short: 1]
  import QuizProjectWeb.PlansLive.RunParts

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    with {:ok, plan} <- Plans.get_plan(id),
         true <- plan.owner_key == "user:#{socket.assigns.current_user.id}",
         :ok <- if(Plans.archived?(plan), do: {:archived, plan}, else: :ok),
         false <- plan.template,
         %{steps: [_ | _] = steps, total_ms: total} <- Flatten.run(plan.tree),
         {:ok, snapshot} <- Run.current(plan, total) do
      if connected?(socket), do: Clocks.subscribe(snapshot.id)

      {:ok,
       socket
       |> assign(
         page_title: plan.name,
         plan: plan,
         plan_steps: steps,
         total_ms: total,
         segments: segments(steps),
         sound?: true,
         wake?: true,
         focus?: false,
         queue_open?: false,
         side_tab: :queue,
         activities: Run.activities(plan.id, socket.assigns.current_user)
       )
       |> put_snapshot(snapshot)}
    else
      {:archived, plan} ->
        {:ok,
         socket
         |> put_flash(:error, "Plano arquivado não pode ser executado. Desarquive para executar.")
         |> push_navigate(to: ~p"/plans/#{plan.id}")}

      # `false <- plan.template` falha com `true`; a checagem de dono, com `false`.
      true ->
        {:ok,
         socket
         |> put_flash(:error, "Um template não pode ser executado: crie um plano a partir dele.")
         |> push_navigate(to: ~p"/plans")}

      _ ->
        {:ok,
         socket
         |> put_flash(:error, "Plano não encontrado ou sem cronômetros.")
         |> push_navigate(to: ~p"/plans")}
    end
  end

  defp segments(steps) do
    Enum.map(steps, &%{index: &1.index, color: &1.color, duration_ms: &1.duration_ms})
  end

  # `plan_steps` é o plano; `steps` leva por cima as escolhas de pausa da execução.
  defp put_snapshot(socket, snapshot) do
    steps =
      Progress.apply_pause_overrides(socket.assigns.plan_steps, snapshot.pause_overrides)

    assign(socket,
      steps: steps,
      queue: Progress.queue(steps),
      snapshot: snapshot,
      status: snapshot.status,
      finished_run: finished_run(snapshot),
      elapsed_ms: snapshot.elapsed_ms,
      auto_paused?:
        snapshot.status == :paused and Progress.at_auto_pause?(steps, snapshot.elapsed_ms),
      loc: Progress.locate(steps, snapshot.elapsed_ms),
      focus?: socket.assigns.focus? and snapshot.status in [:running, :paused]
    )
  end

  # A execução que acabou de fechar, para a tela de concluído linkar o detalhe.
  defp finished_run(%{status: :finished, id: clock_id}), do: Executions.latest_for_clock(clock_id)
  defp finished_run(_snapshot), do: nil

  @impl true
  def handle_event("play", _params, socket), do: command(socket, &Run.play/1)
  def handle_event("pause", _params, socket), do: command(socket, &Clocks.pause/1)
  def handle_event("conclude", _params, socket), do: command(socket, &Clocks.conclude/1)

  def handle_event("toggle_pause_at_end", %{"index" => index}, socket) do
    with {i, ""} <- Integer.parse(index),
         %{} = step <- Enum.at(socket.assigns.steps, i) do
      command(socket, &Run.set_pause(&1, i, not step.pause_at_end))
    else
      _ -> {:noreply, socket}
    end
  end

  def handle_event("reset", _params, socket) do
    socket = assign(socket, queue_open?: false)
    command(socket, &Clocks.reset/1)
  end

  def handle_event("again", _params, socket) do
    %{plan: plan, total_ms: total, snapshot: old} = socket.assigns

    case Run.start_over(plan, total) do
      {:ok, snapshot} ->
        Phoenix.PubSub.unsubscribe(QuizProject.PubSub, Clocks.topic(old.id))
        Clocks.subscribe(snapshot.id)
        {:noreply, put_snapshot(socket, snapshot)}

      {:error, _} ->
        {:noreply, socket}
    end
  end

  def handle_event("next", _params, socket) do
    seek(socket, &Progress.next_target(&1, &2))
  end

  def handle_event("prev", _params, socket) do
    seek(socket, &Progress.previous_target(&1, &2))
  end

  def handle_event("restart_step", _params, socket) do
    seek(socket, fn steps, elapsed ->
      case Progress.locate(steps, elapsed) do
        nil -> elapsed
        %{step: step} -> step.starts_at_ms
      end
    end)
  end

  def handle_event("jump", %{"index" => index}, socket) do
    case Integer.parse(index) do
      {i, ""} when i >= 0 ->
        socket = assign(socket, queue_open?: false)
        seek(socket, fn steps, _elapsed -> Progress.start_of(steps, i) end)

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("sync_clock", _params, socket) do
    case Clocks.snapshot(socket.assigns.snapshot.id) do
      {:ok, snapshot} -> {:noreply, put_snapshot(socket, snapshot)}
      {:error, _} -> {:noreply, socket}
    end
  end

  # O mudo vale para o aparelho todo (`localStorage`, lido pelo hook): o servidor
  # só espelha a escolha para desenhar o botão.
  def handle_event("toggle_sound", _params, socket) do
    on? = not socket.assigns.sound?

    {:noreply,
     socket
     |> assign(:sound?, on?)
     |> push_event("plan_sound", %{on: on?})}
  end

  def handle_event("sound_pref", %{"on" => on?}, socket) when is_boolean(on?),
    do: {:noreply, assign(socket, :sound?, on?)}

  def handle_event("toggle_wake", _params, socket),
    do: {:noreply, update(socket, :wake?, &(not &1))}

  def handle_event("toggle_focus", _params, socket),
    do: {:noreply, update(socket, :focus?, &(not &1))}

  def handle_event("side_tab", %{"tab" => tab}, socket) when tab in ~w(queue activities) do
    {:noreply,
     assign(socket,
       side_tab: String.to_existing_atom(tab),
       activities: Run.activities(socket.assigns.plan.id, socket.assigns.current_user)
     )}
  end

  def handle_event("activity", %{"id" => id}, socket) do
    %{plan: plan, current_user: user} = socket.assigns
    Run.toggle_activity(plan.id, id, user)
    {:noreply, assign(socket, :activities, Run.activities(plan.id, user))}
  end

  def handle_event("task", %{"activity" => activity, "task" => task}, socket) do
    %{plan: plan, current_user: user} = socket.assigns
    Run.toggle_task(plan.id, activity, task, user)
    {:noreply, assign(socket, :activities, Run.activities(plan.id, user))}
  end

  def handle_event("toggle_queue", _params, socket),
    do: {:noreply, update(socket, :queue_open?, &(not &1))}

  @impl true
  def handle_info({:clock_updated, snapshot}, socket) do
    {:noreply, put_snapshot(socket, snapshot)}
  end

  # O atalho da barra não aparece na própria tela da execução.
  defp other_run(%{plan_id: id}, %{id: id}), do: nil
  defp other_run(run, _plan), do: run

  defp command(socket, fun) do
    case fun.(socket.assigns.snapshot.id) do
      {:ok, snapshot} -> {:noreply, put_snapshot(socket, snapshot)}
      {:error, _reason} -> {:noreply, socket}
    end
  end

  # O decorrido do snapshot guardado envelhece enquanto roda: o alvo de
  # pular/voltar parte de um snapshot recém-lido.
  defp seek(socket, target_fun) do
    id = socket.assigns.snapshot.id

    with {:ok, fresh} <- Clocks.snapshot(id),
         true <- fresh.status in [:running, :paused],
         target = target_fun.(socket.assigns.steps, fresh.elapsed_ms),
         {:ok, snapshot} <- Run.seek(id, target) do
      {:noreply, put_snapshot(socket, snapshot)}
    else
      {:ok, fresh} -> {:noreply, put_snapshot(socket, fresh)}
      _ -> {:noreply, socket}
    end
  end

  @impl true
  def render(assigns) do
    assigns =
      assigns
      |> assign(:upcoming, upcoming(assigns))
      |> assign(:step_count, length(assigns.steps))

    ~H"""
    <Layouts.app
      flash={@flash}
      current_user={@current_user}
      notifications={@notifications}
      loose_captures_count={@loose_captures_count}
      running_plan={other_run(@running_plan, @plan)}
      active_nav={:plans}
    >
      <div id="plan-run" class="mx-auto max-w-6xl space-y-5">
        <div class="flex flex-wrap items-center justify-between gap-3">
          <div class="min-w-0 text-sm font-semibold">
            <.link navigate={~p"/plans"} class="opacity-70 transition hover:opacity-100">
              Cronômetros / Planos
            </.link>
            <span class="opacity-70"> / </span>
            <.link navigate={~p"/plans/#{@plan.id}"} class="transition hover:text-primary">
              {@plan.name}
            </.link>
          </div>
          <div :if={@status in [:running, :paused]} class="flex flex-wrap items-center gap-2">
            <button
              id="run-conclude"
              type="button"
              phx-click="conclude"
              data-confirm="Concluir o plano agora? Ele fica registrado como concluído antes do fim."
              class="inline-flex h-11 items-center rounded-xl bg-success/15 px-5 text-sm font-semibold text-success transition hover:bg-success/25"
            >
              Concluir plano
            </button>
            <button
              id="run-reset"
              type="button"
              phx-click="reset"
              data-confirm="Encerrar a execução e voltar ao início?"
              class="inline-flex h-11 items-center rounded-xl border border-base-300 px-5 text-sm font-semibold transition hover:border-primary hover:text-primary"
            >
              Encerrar execução
            </button>
          </div>
        </div>

        <%= cond do %>
          <% @status == :idle -> %>
            {ready(assigns)}
          <% @status == :finished -> %>
            {done(assigns)}
          <% true -> %>
            {running(assigns)}
        <% end %>
      </div>

      <script :type={Phoenix.LiveView.ColocatedHook} name=".PlanDoneSeen">
        // Abrir a tela final dispensa o atalho "Plano concluído" da barra.
        export default {
          mounted() {
            localStorage.setItem("quiz:plan-done-seen", this.el.dataset.clockId)
          }
        }
      </script>

      <script :type={Phoenix.LiveView.ColocatedHook} name=".PlanRun">
        // Formato, bip e tela acesa vêm de `assets/js/timer.js` (`window.QuizTimer`),
        // o mesmo do cronômetro simples.
        const fmtClock = (secs) => window.QuizTimer.clock(secs)
        const fmtShort = (secs) => window.QuizTimer.short(secs)

        export default {
          mounted() {
            this.beeper = window.QuizTimer.beeper()
            this.wakeLock = window.QuizTimer.wakeLock()
            this.cancelAlert = null
            this.lastPush = 0
            // Mudo compartilhado com o atalho da barra (mesmo `localStorage`).
            this.handleEvent("plan_sound", ({on}) =>
              localStorage.setItem("quiz:plan-sound", on ? "on" : "off")
            )
            this.pushEvent("sound_pref", {on: localStorage.getItem("quiz:plan-sound") !== "off"})
            this.syncFromDataset()
            this.interval = setInterval(() => this.tick(), 250)
            // Voltar para a aba reavalia o alerta: se o fim da etapa passou
            // enquanto ela estava oculta, o agendamento cai em vez de soar tarde.
            this.onVisible = () => {
              if (document.visibilityState === "visible") {
                this.tick()
                this.armAlert()
                this.requestWake()
              }
            }
            document.addEventListener("visibilitychange", this.onVisible)
            this.tick()
            this.startPaint()
            this.scrollQueue()
            this.requestWake()
          },
          updated() {
            const previous = this.stepIndex
            this.syncFromDataset()
            this.tick()
            if (previous !== this.stepIndex) this.scrollQueue()
            this.requestWake()
          },
          destroyed() {
            cancelAnimationFrame(this.frame)
            clearInterval(this.interval)
            document.removeEventListener("visibilitychange", this.onVisible)
            this.cancelAlert?.()
            window.QuizAlarm?.keepAwake(this.el.id, false)
            this.releaseWake()
          },
          syncFromDataset() {
            const d = this.el.dataset
            this.status = d.status
            // Re-renders sem snapshot novo (foco, som, fila) não mexem na âncora:
            // zerar `syncedAt` com o `elapsedMs` antigo faria o relógio recuar.
            const anchor = `${d.snapshotAt}|${d.status}|${d.elapsedMs}`
            if (anchor !== this.anchor) {
              this.anchor = anchor
              this.baseElapsed = parseInt(d.elapsedMs, 10)
              this.syncedAt = Date.now()
            }
            this.total = parseInt(d.totalMs, 10)
            this.stepIndex = parseInt(d.stepIndex, 10)
            this.stepStart = parseInt(d.stepStart, 10)
            this.stepEnd = parseInt(d.stepEnd, 10)
            // Fim do cronômetro em que a execução vai parar sozinha: o relógio
            // do cliente não passa daí, mesmo com a aba escondida um tempão.
            this.autoPauseAt = d.autoPauseAt ? parseInt(d.autoPauseAt, 10) : null
            this.sound = d.sound === "true"
            this.wake = d.wake === "true"
            this.alertSound = d.alertSound
            this.countdownSound = d.countdownSound
            if (this.status !== "running") this.beeper.reset()
            window.QuizAlarm?.preload([this.alertSound, this.countdownSound])
            this.armAlert()
          },
          // O alerta do fim da etapa não espera o `tick` descobrir que chegou a
          // hora: fica agendado no relógio do AudioContext, que não é throttled
          // em aba oculta. Reagendar é idempotente — o alvo vem sempre do mesmo
          // decorrido ancorado no servidor.
          armAlert() {
            this.cancelAlert?.()
            this.cancelAlert = null
            window.QuizAlarm?.keepAwake(this.el.id, this.status === "running")
            if (this.status !== "running" || !this.sound) return
            const remaining = this.stepEnd - this.elapsed()
            if (remaining <= 0) return
            this.cancelAlert = window.QuizAlarm?.schedule(this.alertSound, remaining)
          },
          tick() {
            const elapsed = this.elapsed()

            const remaining = Math.max(0, this.stepEnd - elapsed)
            const secs = Math.ceil(remaining / 1000)

            this.setText("step-time", fmtClock(secs))
            this.setText("step-time-short", fmtShort(secs))
            this.setText("elapsed", fmtShort(Math.floor(elapsed / 1000)))
            this.setText("remaining", fmtShort(Math.ceil((this.total - elapsed) / 1000)))
            this.paint()

            if (this.status !== "running") return

            this.beep(remaining)
            if (elapsed >= this.stepEnd) this.stepEnded()
          },
          // Anel e barras andam a cada quadro (60 fps) em vez de a cada 250 ms do
          // `tick`, que segue cuidando de textos, bips e fim de etapa (o `tick`
          // continua rodando em aba oculta, onde o navegador para os quadros).
          startPaint() {
            const loop = () => {
              if (this.status === "running") this.paint()
              this.frame = requestAnimationFrame(loop)
            }
            this.frame = requestAnimationFrame(loop)
          },
          elapsed() {
            let elapsed = this.baseElapsed
            if (this.status === "running") elapsed += Math.max(0, Date.now() - this.syncedAt)
            if (this.autoPauseAt !== null) elapsed = Math.min(elapsed, this.autoPauseAt)
            return Math.min(elapsed, this.total)
          },
          paint() {
            const elapsed = this.elapsed()

            const remaining = Math.max(0, this.stepEnd - elapsed)
            const duration = Math.max(1, this.stepEnd - this.stepStart)
            const stepElapsed = Math.min(duration, Math.max(0, elapsed - this.stepStart))

            this.each("ring", (el) =>
              el.setAttribute("stroke-dasharray", `${(remaining / duration) * 100} 100`)
            )
            this.each("step-bar", (el) => (el.style.width = `${(remaining / duration) * 100}%`))
            this.each("seg-fill", (el) => (el.style.width = `${(stepElapsed / duration) * 100}%`))
            this.each("playhead", (el) => (el.style.left = `${(elapsed / this.total) * 100}%`))
          },
          beep(remaining) {
            this.beeper.tick(remaining, this.countdownSound, this.sound)
          },
          // O som já saiu (ou foi cancelado) por `armAlert`; aqui só falta avisar
          // o servidor de que a etapa virou.
          stepEnded() {
            // O relógio do servidor pode estar uns ms atrás: repete até a etapa virar.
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
          },
          scrollQueue() {
            this.el.querySelectorAll("[data-current-row]").forEach((row) => {
              const box = row.closest("[data-queue]")
              if (box && box.clientHeight > 0) {
                box.scrollTop = row.offsetTop - box.clientHeight / 2 + row.clientHeight / 2
              }
            })
          },
          requestWake() {
            this.wakeLock.sync(this.status === "running" && this.wake)
          },
          releaseWake() {
            this.wakeLock.release()
          }
        }
      </script>
    </Layouts.app>
    """
  end

  defp upcoming(%{loc: nil}), do: []

  defp upcoming(%{loc: loc, steps: steps}) do
    steps |> Enum.drop(loc.index + 1) |> Enum.take(2)
  end

  defp running(assigns) do
    ~H"""
    <div
      id="run-live"
      phx-hook=".PlanRun"
      data-status={@status}
      data-elapsed-ms={@elapsed_ms}
      data-snapshot-at={DateTime.to_unix(@snapshot.server_now, :microsecond)}
      data-total-ms={@total_ms}
      data-step-index={@loc.index}
      data-step-start={@loc.step.starts_at_ms}
      data-step-end={@loc.step.starts_at_ms + @loc.step.duration_ms}
      data-auto-pause-at={Progress.next_pause(@steps, @elapsed_ms)}
      data-sound={to_string(@sound?)}
      data-wake={to_string(@wake?)}
      data-alert-sound={Sounds.for_step(@loc.step, @plan.sounds)}
      data-countdown-sound={if(!@loc.step.mute_countdown, do: Sounds.countdown())}
      class="flex flex-wrap items-start gap-6"
    >
      <div class="flex min-w-0 flex-[999_1_34rem] flex-col gap-5">
        <.stage
          loc={@loc}
          status={@status}
          step_count={@step_count}
          upcoming={@upcoming}
          sound?={@sound?}
          auto_paused?={@auto_paused?}
        />
        <.queue_bar segments={@segments} loc={@loc} elapsed_ms={@elapsed_ms} total_ms={@total_ms} />
      </div>
      <.side
        segments={@segments}
        loc={@loc}
        elapsed_ms={@elapsed_ms}
        total_ms={@total_ms}
        queue={@queue}
        tab={@side_tab}
        activities={@activities}
      />
      <.sheet
        :if={@queue_open?}
        rows={@queue}
        current={@loc.index}
        status={@status}
        elapsed_ms={@elapsed_ms}
        total_ms={@total_ms}
      />
      <.focus
        :if={@focus?}
        plan_name={@plan.name}
        loc={@loc}
        status={@status}
        auto_paused?={@auto_paused?}
        step_count={@step_count}
        upcoming={@upcoming}
        segments={@segments}
        elapsed_ms={@elapsed_ms}
        total_ms={@total_ms}
      />
    </div>
    """
  end

  defp ready(assigns) do
    ~H"""
    <section
      id="run-ready"
      class="mx-auto flex max-w-2xl flex-col gap-5 rounded-[2rem] border border-base-300 bg-base-100 p-5 shadow-sm sm:p-8"
    >
      <div>
        <h1 id="run-title" class="text-3xl font-bold tracking-tight">{@plan.name}</h1>
        <p :if={@plan.description} class="mt-1.5 opacity-70">{@plan.description}</p>
      </div>
      <div class="flex items-end justify-between gap-4">
        <div>
          <p class="text-xs font-bold uppercase tracking-[0.08em] opacity-70">Duração total</p>
          <p id="run-total" class="font-mono text-5xl font-semibold tabular-nums">
            {short(@total_ms)}
          </p>
        </div>
        <p class="text-right text-sm leading-relaxed opacity-80">
          <b>{Tree.timer_count(@plan.tree)}</b> cronômetros<br />
          <b>{Tree.block_count(@plan.tree)}</b> blocos · <b>{@step_count}</b> etapas
        </p>
      </div>
      <.run_bar segments={@segments} />
      <ol id="run-steps" class="rounded-2xl border border-base-300 p-2">
        <li
          :for={row <- @queue}
          class={[
            "flex min-h-11 items-center gap-3 rounded-xl px-3 py-1.5",
            row.kind == :header && "pt-3 text-xs font-bold uppercase tracking-[0.08em] opacity-70"
          ]}
        >
          <%= if row.kind == :header do %>
            {row.label}
          <% else %>
            <span
              class="size-2.5 shrink-0 rounded-full"
              style={"background: #{QuizProject.Plans.Palette.hex(row.step.color)}"}
            ></span>
            <span class="min-w-0 flex-1 truncate">{row.step.name}</span>
            <span :if={row.step.pause_at_end} title="Pausa ao terminar" class="shrink-0">
              <.icon name="hero-pause-circle-solid" class="size-4 opacity-70" />
            </span>
            <span class="font-mono text-sm tabular-nums opacity-70">
              {Duration.short(row.step.duration_ms)}
            </span>
          <% end %>
        </li>
      </ol>
      <div class="grid grid-cols-2 gap-2.5">
        <button
          id="run-sound-ready"
          type="button"
          phx-click="toggle_sound"
          aria-pressed={to_string(@sound?)}
          class={toggle_class(@sound?)}
        >
          <.icon
            name={if(@sound?, do: "hero-speaker-wave", else: "hero-speaker-x-mark")}
            class="size-4"
          />
          {if @sound?, do: "Som ligado", else: "Som desligado"}
        </button>
        <button
          id="run-wake-ready"
          type="button"
          phx-click="toggle_wake"
          aria-pressed={to_string(@wake?)}
          class={toggle_class(@wake?)}
        >
          Tela sempre acesa
        </button>
      </div>
      <button
        id="run-start"
        type="button"
        phx-click="play"
        class="inline-flex h-14 items-center justify-center gap-2.5 rounded-2xl bg-primary text-lg font-bold text-primary-content shadow-sm transition hover:opacity-90"
      >
        <.icon name="hero-play-solid" class="size-5" /> Iniciar plano
      </button>
    </section>
    """
  end

  defp toggle_class(on?) do
    [
      "inline-flex h-11 items-center justify-center gap-2 rounded-xl border text-sm font-semibold transition",
      if(on?,
        do: "border-primary bg-primary/10 text-primary",
        else: "border-base-300 opacity-70"
      )
    ]
  end

  defp done(assigns) do
    ~H"""
    <div
      id="run-done-seen"
      phx-hook=".PlanDoneSeen"
      data-clock-id={@snapshot.id}
      class="hidden"
    >
    </div>
    <section
      id="run-done"
      class="mx-auto flex max-w-2xl flex-col items-center gap-5 rounded-[2rem] border border-base-300 bg-base-100 px-5 py-10 text-center shadow-sm sm:px-10"
    >
      <span class="inline-flex size-20 items-center justify-center rounded-full bg-success/15 text-success">
        <.icon name="hero-check" class="size-10" />
      </span>
      <div>
        <h1 class="text-3xl font-bold tracking-tight sm:text-4xl">Plano concluído</h1>
        <p class="mt-2 opacity-70">{@plan.name}</p>
      </div>
      <p
        :if={@finished_run && @finished_run.session.outcome == :concluded}
        id="run-done-early"
        class="rounded-full bg-info/15 px-4 py-1.5 text-sm font-semibold text-info"
      >
        Concluído antes do fim · {short(@finished_run.session.elapsed_ms)} de {short(@total_ms)}
      </p>
      <dl id="run-done-stats" class="grid w-full grid-cols-3 gap-3">
        <div class="rounded-2xl bg-base-200 p-4 text-left">
          <dd class="font-mono text-2xl font-semibold tabular-nums sm:text-3xl">
            {short(@total_ms)}
          </dd>
          <dt class="mt-1 text-xs opacity-70">Tempo total</dt>
        </div>
        <div class="rounded-2xl bg-base-200 p-4 text-left">
          <dd class="font-mono text-2xl font-semibold tabular-nums sm:text-3xl">{@step_count}</dd>
          <dt class="mt-1 text-xs opacity-70">Etapas</dt>
        </div>
        <div class="rounded-2xl bg-base-200 p-4 text-left">
          <dd class="font-mono text-2xl font-semibold tabular-nums sm:text-3xl">
            {Tree.block_count(@plan.tree)}
          </dd>
          <dt class="mt-1 text-xs opacity-70">Blocos</dt>
        </div>
      </dl>
      <div class="w-full"><.run_bar segments={@segments} current={:all} /></div>
      <.link
        :if={@finished_run}
        id="run-view-execution"
        navigate={~p"/plans/#{@plan.id}/history/#{@finished_run.session.id}"}
        class="flex min-h-16 w-full items-center justify-between gap-3 rounded-2xl border-2 border-primary bg-primary/10 px-4 py-3 text-left transition hover:bg-primary/15"
      >
        <span class="flex flex-col gap-0.5">
          <span class="font-bold">Ver esta execução</span>
          <span class="text-[0.8rem] opacity-70">{Executions.summary(@finished_run.report)}</span>
        </span>
        <.icon name="hero-chevron-right" class="size-5 shrink-0" />
      </.link>
      <div class="flex w-full flex-col gap-3 pt-2 sm:w-auto sm:flex-row sm:flex-wrap sm:justify-center">
        <button
          id="run-again"
          type="button"
          phx-click="again"
          class="inline-flex h-12 items-center justify-center rounded-2xl bg-primary px-7 font-semibold text-primary-content transition hover:opacity-90"
        >
          Executar de novo
        </button>
        <.link
          id="run-back"
          navigate={~p"/plans/#{@plan.id}"}
          class="inline-flex h-12 items-center justify-center rounded-2xl border border-base-300 px-7 font-semibold transition hover:border-primary hover:text-primary"
        >
          Voltar ao plano
        </.link>
      </div>
    </section>
    """
  end
end
