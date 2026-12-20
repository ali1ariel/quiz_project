defmodule QuizProjectWeb.ClockDemoLive.Show do
  @moduledoc """
  Display ao vivo de um contador. O tick visual roda no cliente a partir
  do snapshot; play/pause/reset passam pelo servidor e o PubSub atualiza
  qualquer outro dispositivo inscrito no mesmo id.
  """
  use QuizProjectWeb, :live_view

  alias QuizProject.Clocks
  alias QuizProject.Plans.Sounds
  import QuizProjectWeb.PlansLive.EditParts, only: [sound_toggle: 1]

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    case Clocks.snapshot(id) do
      {:ok, snapshot} ->
        if connected?(socket), do: Clocks.subscribe(id)

        owner? = snapshot.owner_key == owner_key(socket.assigns.current_user)

        {:ok,
         assign(socket,
           page_title: "Contador",
           snapshot: snapshot,
           owner?: owner?
         )}

      {:error, _} ->
        {:ok,
         socket
         |> put_flash(:error, "Contador não encontrado.")
         |> push_navigate(to: ~p"/clocks")}
    end
  end

  @impl true
  def handle_event("play", _params, socket), do: command(socket, &Clocks.play/1)
  def handle_event("pause", _params, socket), do: command(socket, &Clocks.pause/1)
  def handle_event("reset", _params, socket), do: command(socket, &Clocks.reset/1)

  # Só o dono muda o som. "" é o "Padrão" do seletor (volta ao som padrão de cronômetro).
  def handle_event("update_sound", %{"clock" => %{"sound" => sound}}, socket) do
    sound = if sound == "", do: Sounds.defaults()["timer"], else: sound
    update_sounds(socket, %{sound: sound})
  end

  def handle_event("toggle_countdown", _params, socket) do
    update_sounds(socket, %{mute_countdown: not socket.assigns.snapshot.mute_countdown})
  end

  # Quem toca é o navegador; o "Sem som" não manda nada.
  def handle_event("preview_sound", _params, socket) do
    case Sounds.playable(socket.assigns.snapshot.sound) do
      nil -> {:noreply, socket}
      id -> {:noreply, push_event(socket, "play_sound", %{id: id})}
    end
  end

  def handle_event("sync_clock", _params, socket) do
    case Clocks.snapshot(socket.assigns.snapshot.id) do
      {:ok, snapshot} -> {:noreply, assign(socket, snapshot: snapshot)}
      {:error, _} -> {:noreply, socket}
    end
  end

  @impl true
  def handle_info({:clock_updated, snapshot}, socket) do
    {:noreply, assign(socket, snapshot: snapshot)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_user={@current_user}
      notifications={@notifications}
      loose_captures_count={@loose_captures_count}
    >
      <div id="clock-show" class="mx-auto max-w-xl space-y-8">
        <div class="flex items-center justify-between gap-3">
          <.link
            navigate={~p"/clocks"}
            class="inline-flex items-center gap-2 text-sm font-medium opacity-70 transition hover:opacity-100"
          >
            <.icon name="hero-arrow-left" class="size-4" /> Contadores
          </.link>
          <span
            id="clock-status"
            class={[
              "rounded-full px-3 py-1 text-xs font-semibold uppercase tracking-wide",
              status_class(@snapshot.status)
            ]}
          >
            {status_label(@snapshot.status)}
          </span>
        </div>

        <div class="rounded-[2rem] border border-base-300 bg-base-100 px-6 py-10 text-center shadow-sm">
          <p class="text-xs font-semibold uppercase tracking-[0.18em] text-primary">
            {mode_label(@snapshot.mode)}
          </p>
          <div
            id="clock-display"
            phx-hook=".ClockTicker"
            data-mode={@snapshot.mode}
            data-status={@snapshot.status}
            data-elapsed-ms={@snapshot.elapsed_ms}
            data-remaining-ms={@snapshot.remaining_ms || ""}
            data-duration-ms={@snapshot.duration_ms || ""}
            data-alert-sound={Sounds.playable(@snapshot.sound)}
            data-countdown-sound={if(!@snapshot.mute_countdown, do: Sounds.countdown())}
            class="mt-4 font-mono text-6xl font-semibold tabular-nums tracking-tight sm:text-7xl"
          >
            {display_value(@snapshot)}
          </div>
          <p class="mt-4 break-all font-mono text-xs opacity-50">{@snapshot.id}</p>
        </div>

        <div :if={@owner?} class="flex flex-wrap items-center justify-center gap-3">
          <button
            id="clock-play"
            type="button"
            phx-click="play"
            disabled={@snapshot.status in [:running, :finished]}
            class="inline-flex h-12 min-w-28 items-center justify-center gap-2 rounded-full bg-primary px-6 text-sm font-semibold text-primary-content shadow-sm transition hover:opacity-90 disabled:cursor-not-allowed disabled:opacity-40"
          >
            <.icon name="hero-play" class="size-5" /> Play
          </button>
          <button
            id="clock-pause"
            type="button"
            phx-click="pause"
            disabled={@snapshot.status != :running}
            class="inline-flex h-12 min-w-28 items-center justify-center gap-2 rounded-full border border-base-300 bg-base-100 px-6 text-sm font-semibold transition hover:border-primary hover:text-primary disabled:cursor-not-allowed disabled:opacity-40"
          >
            <.icon name="hero-pause" class="size-5" /> Pause
          </button>
          <button
            id="clock-reset"
            type="button"
            phx-click="reset"
            class="inline-flex h-12 min-w-28 items-center justify-center gap-2 rounded-full border border-base-300 px-6 text-sm font-semibold opacity-80 transition hover:opacity-100"
          >
            <.icon name="hero-arrow-path" class="size-5" /> Reset
          </button>
          <.form for={%{}} as={:clock} id="clock-sound-form" phx-change="update_sound">
            <.sound_toggle
              id={@snapshot.id}
              name="clock[sound]"
              value={@snapshot.sound}
              label="Som ao terminar"
              countdown_muted={if(@snapshot.mode == :countdown, do: @snapshot.mute_countdown)}
            />
          </.form>
        </div>

        <p :if={!@owner?} id="clock-readonly" class="text-center text-sm opacity-60">
          Somente o dono controla este contador. O tempo continua sincronizado.
        </p>
      </div>

      <script :type={Phoenix.LiveView.ColocatedHook} name=".ClockTicker">
        export default {
          mounted() {
            this.handleEvent("play_sound", ({id}) => window.QuizAlarm?.play(id))
            this.syncFromDataset()
            window.QuizAlarm?.preload([this.alertSound, this.countdownSound])
            this.interval = setInterval(() => this.tick(), 250)
            this.onVisible = () => {
              if (document.visibilityState === "visible") this.tick()
            }
            document.addEventListener("visibilitychange", this.onVisible)
          },
          updated() {
            this.syncFromDataset()
            this.tick()
          },
          destroyed() {
            clearInterval(this.interval)
            document.removeEventListener("visibilitychange", this.onVisible)
          },
          syncFromDataset() {
            this.mode = this.el.dataset.mode
            this.status = this.el.dataset.status
            this.baseElapsed = parseInt(this.el.dataset.elapsedMs || "0", 10)
            const remaining = this.el.dataset.remainingMs
            this.baseRemaining = remaining === "" ? null : parseInt(remaining, 10)
            this.syncedAt = Date.now()
            this.notifiedFinish = this.status === "finished"
            this.alertSound = this.el.dataset.alertSound
            this.countdownSound = this.el.dataset.countdownSound
            if (this.status !== "running") this.lastBeep = null
          },
          tick() {
            let elapsed = this.baseElapsed
            let remaining = this.baseRemaining
            let overshoot = 0

            if (this.status === "running") {
              const delta = Math.max(0, Date.now() - this.syncedAt)
              elapsed = this.baseElapsed + delta
              if (remaining !== null) {
                overshoot = Math.max(0, delta - this.baseRemaining)
                remaining = Math.max(0, this.baseRemaining - delta)
              }
            }

            const value = this.mode === "countdown" && remaining !== null ? remaining : elapsed
            this.el.textContent = this.format(value)

            if (this.status === "running" && this.mode === "countdown") {
              this.beepCountdown(remaining)
            }

            if (this.status === "running" && this.mode === "countdown" && remaining === 0 && !this.notifiedFinish) {
              this.notifiedFinish = true
              // Aba que volta de longe do fim (>2s) não toca um alerta atrasado.
              if (overshoot <= 2000) window.QuizAlarm?.play(this.alertSound)
              this.pushEvent("sync_clock", {})
            }
          },
          // Um bip por segundo nos 3 últimos: ao entrar em 3s, 2s e 1s restantes.
          beepCountdown(remaining) {
            if (remaining <= 0 || remaining > 3000) return
            const second = Math.ceil(remaining / 1000)
            if (second === this.lastBeep) return
            this.lastBeep = second
            window.QuizAlarm?.play(this.countdownSound)
          },
          format(ms) {
            const total = Math.max(0, Math.floor(ms / 1000))
            const h = Math.floor(total / 3600)
            const m = Math.floor((total % 3600) / 60)
            const s = total % 60
            const pad = (n) => String(n).padStart(2, "0")
            return h > 0 ? `${h}:${pad(m)}:${pad(s)}` : `${pad(m)}:${pad(s)}`
          }
        }
      </script>
    </Layouts.app>
    """
  end

  defp update_sounds(socket, attrs), do: command(socket, &Clocks.update_sounds(&1, attrs))

  defp command(socket, fun) do
    if socket.assigns.owner? do
      case fun.(socket.assigns.snapshot.id) do
        {:ok, snapshot} ->
          {:noreply, assign(socket, snapshot: snapshot)}

        {:error, _reason} ->
          {:noreply, socket}
      end
    else
      {:noreply, socket}
    end
  end

  defp owner_key(%{id: id}), do: "user:#{id}"

  defp mode_label(:countdown), do: "Countdown"
  defp mode_label(:countup), do: "Count-up"

  defp status_label(:idle), do: "Parado"
  defp status_label(:running), do: "Rodando"
  defp status_label(:paused), do: "Pausado"
  defp status_label(:finished), do: "Finalizado"

  defp status_class(:running), do: "bg-primary/15 text-primary"
  defp status_class(:paused), do: "bg-warning/15 text-warning"
  defp status_class(:finished), do: "bg-success/15 text-success"
  defp status_class(_), do: "bg-base-200 opacity-80"

  defp display_value(%{mode: :countdown, remaining_ms: remaining}) when is_integer(remaining) do
    format_ms(remaining)
  end

  defp display_value(%{elapsed_ms: elapsed}), do: format_ms(elapsed)

  defp format_ms(ms) when is_integer(ms) do
    total = div(max(ms, 0), 1000)
    hours = div(total, 3600)
    minutes = div(rem(total, 3600), 60)
    seconds = rem(total, 60)

    if hours > 0 do
      "#{hours}:#{pad(minutes)}:#{pad(seconds)}"
    else
      "#{pad(minutes)}:#{pad(seconds)}"
    end
  end

  defp pad(n), do: n |> Integer.to_string() |> String.pad_leading(2, "0")
end
