defmodule QuizProjectWeb.PlansLive.RunParts do
  @moduledoc """
  Peças da tela de execução de um plano. Os elementos com `data-role` são
  atualizados a cada tick pelo hook `.PlanRun` (ver `PlansLive.Run`); o
  servidor renderiza o mesmo valor na carga e a cada mudança de etapa.
  """
  use QuizProjectWeb, :html

  alias QuizProject.Plans.Duration
  alias QuizProject.Plans.Palette
  alias QuizProject.Plans.Progress

  @doc "Variáveis CSS de uma cor: cheia no tema claro, clara no escuro."
  def vars(color), do: "--c: #{Palette.hex(color)}; --c-dark: #{Palette.on_dark(color)}"

  @doc "Tempo restante de etapa como o contador exibe: arredondado para cima, `00:27`."
  def step_clock(ms), do: ms |> ceil_ms() |> Duration.clock()

  def step_short(ms), do: ms |> ceil_ms() |> Duration.short()

  defp ceil_ms(ms), do: div(ms + 999, 1000) * 1000

  def percent(_part, 0), do: 0.0
  def percent(part, whole), do: Float.round(part / whole * 100, 2)

  attr :segments, :list, required: true
  attr :current, :any, default: nil, doc: "índice da etapa atual, `:all` ou `nil` (sem progresso)"
  attr :fraction, :float, default: 0.0
  attr :playhead, :float, default: nil
  attr :light, :boolean, default: false
  attr :class, :string, default: "h-4"

  def run_bar(assigns) do
    ~H"""
    <div class="relative">
      <div class={["flex gap-[2px]", @class]}>
        <div
          :for={seg <- @segments}
          class="min-w-[3px] flex-none overflow-hidden rounded"
          style={"flex: #{seg.duration_ms} 1 0; background: #{track(seg, @light)}"}
        >
          <div
            data-role={if seg.index == @current, do: "seg-fill"}
            class={[
              "h-full",
              if(@light, do: "bg-white", else: "bg-(color:--c) dark:bg-(color:--c-dark)")
            ]}
            style={"#{vars(seg.color)}; width: #{fill(seg.index, @current, @fraction)}%"}
          >
          </div>
        </div>
      </div>
      <div
        :if={@playhead}
        data-role="playhead"
        class={[
          "absolute -top-1 -bottom-1.5 w-0.5 rounded",
          if(@light, do: "bg-white", else: "bg-base-content")
        ]}
        style={"left: #{@playhead}%"}
      >
      </div>
    </div>
    """
  end

  defp track(_seg, true), do: "rgba(0, 0, 0, 0.28)"
  defp track(seg, false), do: Palette.rgba(seg.color, 0.28)

  defp fill(_index, nil, _fraction), do: 100
  defp fill(_index, :all, _fraction), do: 100
  defp fill(index, current, _fraction) when index < current, do: 100
  defp fill(index, current, fraction) when index == current, do: Float.round(fraction * 100, 2)
  defp fill(_index, _current, _fraction), do: 0

  attr :loc, :map, required: true
  attr :status, :atom, required: true
  attr :step_count, :integer, required: true
  attr :upcoming, :list, required: true
  attr :sound?, :boolean, required: true

  attr :auto_paused?, :boolean,
    default: false,
    doc: "parou sozinho no fim de um cronômetro com pausa ao terminar"

  def stage(assigns) do
    assigns = assign(assigns, :path_label, Progress.path_label(assigns.loc.step))

    ~H"""
    <section
      id="run-stage"
      class="flex flex-col items-center gap-5 rounded-[2rem] border border-base-300 bg-base-100 px-4 py-6 shadow-sm sm:px-10 sm:py-8"
      style={vars(@loc.step.color)}
    >
      <div class="flex flex-wrap items-center justify-center gap-2">
        <span
          :if={@path_label}
          id="run-path"
          class="rounded-full bg-base-200 px-3.5 py-1.5 text-xs font-semibold"
        >
          {@path_label}
        </span>
        <span
          id="run-position"
          class="rounded-full bg-base-200 px-3.5 py-1.5 text-xs font-semibold opacity-80"
        >
          Etapa {@loc.index + 1} de {@step_count}
        </span>
        <.status_chip status={@status} />
      </div>

      <p
        :if={@auto_paused?}
        id="run-auto-paused"
        class="inline-flex items-center gap-2 rounded-2xl bg-warning/15 px-4 py-2 text-sm font-semibold text-warning"
      >
        <.icon name="hero-pause-circle-solid" class="size-[18px]" />
        Pausa ao terminar: o cronômetro anterior acabou e a execução espera o play.
      </p>

      <div class="text-center">
        <h2
          id="run-step-name"
          class="text-4xl font-bold tracking-tight text-(color:--c) sm:text-5xl dark:text-(color:--c-dark)"
        >
          {@loc.step.name}
        </h2>
        <p :if={@loc.step.description} id="run-step-description" class="mt-2 opacity-70">
          {@loc.step.description}
        </p>
      </div>

      <.ring loc={@loc} />

      <.pause_pill :if={@loc.index + 1 < @step_count} id="run-pause-at-end" step={@loc.step} />

      <div id="run-controls" class="flex items-center gap-5 sm:gap-6">
        <button
          id="run-prev"
          type="button"
          phx-click="prev"
          aria-label="Etapa anterior"
          class="inline-flex size-14 items-center justify-center rounded-full border border-base-300 bg-base-200 transition hover:border-primary hover:text-primary"
        >
          <.icon name="hero-backward" class="size-6" />
        </button>
        <.play_pause status={@status} class="size-[5.25rem]" />
        <button
          id="run-next"
          type="button"
          phx-click="next"
          aria-label="Próxima etapa"
          class="inline-flex size-14 items-center justify-center rounded-full border border-base-300 bg-base-200 transition hover:border-primary hover:text-primary"
        >
          <.icon name="hero-forward" class="size-6" />
        </button>
      </div>

      <div class="flex flex-wrap items-center justify-center gap-1 text-sm font-semibold opacity-80">
        <button
          id="run-restart-step"
          type="button"
          phx-click="restart_step"
          class="inline-flex h-11 items-center gap-2 rounded-xl px-4 transition hover:bg-base-200"
        >
          <.icon name="hero-arrow-path" class="size-[18px]" /> Reiniciar etapa
        </button>
        <button
          id="run-sound"
          type="button"
          phx-click="toggle_sound"
          aria-pressed={to_string(@sound?)}
          class="inline-flex h-11 items-center gap-2 rounded-xl px-4 transition hover:bg-base-200"
        >
          <.icon
            name={if(@sound?, do: "hero-speaker-wave", else: "hero-speaker-x-mark")}
            class="size-[18px]"
          />
          {if @sound?, do: "Som ligado", else: "Som desligado"}
        </button>
        <button
          id="run-focus-open"
          type="button"
          phx-click="toggle_focus"
          class="inline-flex h-11 items-center gap-2 rounded-xl px-4 transition hover:bg-base-200"
        >
          <.icon name="hero-arrows-pointing-out" class="size-[18px]" /> Modo foco
        </button>
      </div>
    </section>

    <div id="run-upcoming" class="flex flex-wrap gap-3">
      <div
        :for={{item, i} <- Enum.with_index(@upcoming)}
        id={"run-upcoming-#{i}"}
        class="flex min-w-52 flex-1 items-center gap-3.5 rounded-2xl border border-base-300 bg-base-100 px-5 py-4 shadow-sm"
        style={vars(item.color)}
      >
        <span class="size-3 shrink-0 rounded-[4px] bg-(color:--c) dark:bg-(color:--c-dark)"></span>
        <div class="min-w-0 flex-1">
          <p class="text-xs font-bold uppercase tracking-[0.08em] opacity-70">
            {if i == 0, do: "A seguir", else: "Depois"}
          </p>
          <p class="truncate text-base font-semibold">{item.name}</p>
        </div>
        <span class="font-mono text-lg font-semibold tabular-nums">{Duration.short(item.duration_ms)}</span>
      </div>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :step, :map, required: true
  attr :focus, :boolean, default: false, doc: "sobre o fundo colorido do modo foco"

  # Vale só para esta ocorrência: o plano e as outras voltas não mudam.
  defp pause_pill(assigns) do
    ~H"""
    <button
      id={@id}
      type="button"
      phx-click="toggle_pause_at_end"
      phx-value-index={@step.index}
      aria-pressed={to_string(@step.pause_at_end)}
      class={[
        "inline-flex min-h-11 items-center gap-2.5 rounded-full border-2 px-[18px] text-sm font-semibold transition active:scale-95 focus-visible:outline-3 focus-visible:outline-offset-3",
        @focus && "mt-3 focus-visible:outline-white",
        @focus && @step.pause_at_end && "border-white bg-white text-(color:--c)",
        @focus && !@step.pause_at_end && "border-white/50 bg-black/20 text-white",
        !@focus && "focus-visible:outline-primary",
        !@focus && @step.pause_at_end && "border-primary bg-primary/10 text-primary",
        !@focus && !@step.pause_at_end && "border-base-300 opacity-75 hover:opacity-100"
      ]}
      style={@focus && vars(@step.color)}
    >
      <svg
        viewBox="0 0 24 24"
        class="size-5"
        fill="none"
        stroke="currentColor"
        stroke-width="2.2"
        stroke-linecap="round"
        stroke-linejoin="round"
        aria-hidden="true"
      >
        <path d="M3 12h9M8.5 8l4 4-4 4M16.5 6v12M21 6v12" />
      </svg>
      {if @step.pause_at_end, do: "Pausa ao terminar", else: "Segue direto"}
    </button>
    """
  end

  attr :status, :atom, required: true
  attr :id, :string, default: "run-status"

  def status_chip(assigns) do
    ~H"""
    <span
      id={@id}
      class={[
        "rounded-full px-3.5 py-1.5 text-xs font-bold uppercase tracking-[0.06em]",
        chip_class(@status)
      ]}
    >
      {chip_label(@status)}
    </span>
    """
  end

  defp chip_class(:running), do: "bg-success/15 text-success"
  defp chip_class(:finished), do: "bg-success/15 text-success"
  defp chip_class(:idle), do: "bg-base-200 opacity-80"
  defp chip_class(_paused), do: "bg-warning/15 text-warning"

  defp chip_label(:running), do: "Rodando"
  defp chip_label(:finished), do: "Finalizado"
  defp chip_label(:idle), do: "Pronto"
  defp chip_label(_paused), do: "Pausado"

  attr :status, :atom, required: true
  attr :class, :string, default: "size-[5.25rem]"
  attr :id, :string, default: "run-toggle"

  def play_pause(assigns) do
    ~H"""
    <button
      id={@id}
      type="button"
      phx-click={if(@status == :running, do: "pause", else: "play")}
      aria-label={if(@status == :running, do: "Pausar", else: "Retomar")}
      class={[
        "inline-flex items-center justify-center rounded-full bg-primary text-primary-content shadow-lg shadow-primary/30 transition hover:scale-105 hover:opacity-90",
        @class
      ]}
    >
      <.icon
        name={if(@status == :running, do: "hero-pause-solid", else: "hero-play-solid")}
        class="size-1/2"
      />
    </button>
    """
  end

  attr :loc, :map, required: true

  defp ring(assigns) do
    ~H"""
    <.ring_face
      percent={percent(@loc.step_remaining, @loc.step.duration_ms)}
      time={step_clock(@loc.step_remaining)}
      caption={"de #{Duration.clock(@loc.step.duration_ms)}"}
    />
    """
  end

  attr :percent, :float, required: true, doc: "quanto do anel fica preenchido, de 0 a 100"
  attr :time, :string, required: true
  attr :caption, :string, default: nil
  attr :dotted?, :boolean, default: false, doc: "sem limite: trilha pontilhada e nenhum arco"

  @doc """
  Anel com o tempo no centro, na cor do `--c` do ancestral (ver `vars/1`). Os
  `data-role` (`ring`, `step-time`) são os que os hooks `.PlanRun` e `.ClockRun`
  atualizam a cada tick.
  """
  def ring_face(assigns) do
    ~H"""
    <div class="relative size-[17rem] sm:size-[21rem]">
      <svg viewBox="0 0 340 340" class="size-full -rotate-90" aria-hidden="true">
        <circle
          cx="170"
          cy="170"
          r="154"
          fill="none"
          stroke-width="12"
          stroke-dasharray={if(@dotted?, do: "2 6")}
          class="stroke-base-300"
        />
        <circle
          data-role="ring"
          cx="170"
          cy="170"
          r="154"
          fill="none"
          stroke-width="12"
          stroke-linecap="round"
          pathLength="100"
          stroke-dasharray={"#{if(@dotted?, do: 0, else: @percent)} 100"}
          class="stroke-(color:--c) dark:stroke-(color:--c-dark)"
        />
      </svg>
      <div class="absolute inset-0 flex flex-col items-center justify-center">
        <p
          id="run-time"
          data-role="step-time"
          class="font-mono text-6xl font-semibold leading-none tracking-tighter tabular-nums sm:text-7xl"
        >
          {@time}
        </p>
        <p :if={@caption} id="run-caption" class="mt-2 text-sm opacity-70">{@caption}</p>
      </div>
    </div>
    """
  end

  attr :segments, :list, required: true
  attr :loc, :map, required: true
  attr :elapsed_ms, :integer, required: true
  attr :total_ms, :integer, required: true
  attr :queue, :list, required: true
  attr :tab, :atom, default: :queue
  attr :activities, :list, default: []

  @doc "Cartão lateral do desktop: tempos, barra do plano, atividades e fila."
  def side(assigns) do
    ~H"""
    <aside
      id="run-side"
      class="hidden min-w-0 flex-1 basis-96 flex-col gap-4 rounded-3xl border border-base-300 bg-base-100 p-6 shadow-sm lg:flex lg:max-w-md"
    >
      <.totals elapsed_ms={@elapsed_ms} total_ms={@total_ms} />
      <.run_bar
        segments={@segments}
        current={@loc.index}
        fraction={@loc.step_elapsed / @loc.step.duration_ms}
        playhead={percent(@elapsed_ms, @total_ms)}
      />
      <div
        id="run-side-tabs"
        role="tablist"
        class="flex gap-1 rounded-xl bg-base-200 p-1 text-sm font-semibold"
      >
        <button
          id="run-tab-activities"
          type="button"
          role="tab"
          aria-selected={to_string(@tab == :activities)}
          phx-click="side_tab"
          phx-value-tab="activities"
          class={tab_class(@tab == :activities)}
        >
          Atividades {Enum.count(@activities, & &1.done?)}/{length(@activities)}
        </button>
        <button
          id="run-tab-queue"
          type="button"
          role="tab"
          aria-selected={to_string(@tab == :queue)}
          phx-click="side_tab"
          phx-value-tab="queue"
          class={tab_class(@tab == :queue)}
        >
          Fila
        </button>
      </div>
      <QuizProjectWeb.RunningPlan.activity_list
        :if={@tab == :activities and @activities != []}
        id="run-activities"
        prefix="run"
        activities={@activities}
        activity_event="activity"
        task_event="task"
        class="max-h-[26rem] overflow-y-auto"
      />
      <p
        :if={@tab == :activities and @activities == []}
        id="run-activities-empty"
        class="text-sm opacity-70"
      >
        Nenhuma atividade ligada a este plano.
      </p>
      <.queue
        :if={@tab == :queue}
        rows={@queue}
        current={@loc.index}
        prefix="queue"
        class="max-h-[26rem]"
      />
    </aside>
    """
  end

  defp tab_class(true), do: "flex-1 rounded-lg bg-base-100 px-3 py-1.5 shadow-sm"

  defp tab_class(false),
    do: "flex-1 rounded-lg px-3 py-1.5 opacity-70 transition hover:opacity-100"

  attr :elapsed_ms, :integer, required: true
  attr :total_ms, :integer, required: true
  attr :light, :boolean, default: false

  def totals(assigns) do
    ~H"""
    <div class="flex items-end justify-between gap-3">
      <div>
        <p class="text-xs font-bold uppercase tracking-[0.08em] opacity-70">Decorrido</p>
        <p data-role="elapsed" class="font-mono text-3xl font-semibold tabular-nums">
          {Duration.short(div(@elapsed_ms, 1000) * 1000)}
        </p>
      </div>
      <div class="text-right">
        <p class="text-xs font-bold uppercase tracking-[0.08em] opacity-70">Restante</p>
        <p data-role="remaining" class="font-mono text-3xl font-semibold tabular-nums opacity-70">
          {step_short(@total_ms - @elapsed_ms)}
        </p>
      </div>
    </div>
    """
  end

  attr :rows, :list, required: true
  attr :current, :integer, required: true
  attr :prefix, :string, required: true
  attr :class, :string, default: nil

  def queue(assigns) do
    ~H"""
    <div
      id={"#{@prefix}-list"}
      data-queue
      class={["relative -mx-2 flex flex-col gap-0.5 overflow-y-auto px-2", @class]}
    >
      <%= for row <- @rows do %>
        <p
          :if={row.kind == :header}
          class="px-3 pb-1 pt-3 text-xs font-bold uppercase tracking-[0.08em] opacity-70"
        >
          {row.label}
        </p>
        <button
          :if={row.kind == :step}
          id={"#{@prefix}-step-#{row.step.index}"}
          type="button"
          phx-click="jump"
          phx-value-index={row.step.index}
          data-current-row={row.step.index == @current && ""}
          aria-current={row.step.index == @current && "step"}
          class={[
            "flex min-h-11 w-full items-center gap-3 rounded-xl px-3 py-1.5 text-left transition hover:bg-base-200",
            row.step.index == @current && "bg-base-200",
            row.step.index < @current && "opacity-55"
          ]}
          style={vars(row.step.color)}
        >
          <%= cond do %>
            <% row.step.index < @current -> %>
              <.icon name="hero-check" class="size-4 shrink-0 text-success" />
            <% row.step.index == @current -> %>
              <.icon
                name="hero-play-solid"
                class="size-4 shrink-0 text-(color:--c) dark:text-(color:--c-dark)"
              />
            <% true -> %>
              <span class="flex size-4 shrink-0 justify-center">
                <span class="size-2.5 self-center rounded-full bg-(color:--c) dark:bg-(color:--c-dark)"></span>
              </span>
          <% end %>
          <span class={["min-w-0 flex-1 truncate", row.step.index == @current && "font-bold"]}>
            {row.step.name}
          </span>
          <span :if={row.step.pause_at_end} title="Pausa ao terminar" class="shrink-0">
            <.icon name="hero-pause-circle-solid" class="size-4 opacity-70" />
          </span>
          <span
            data-role={if(row.step.index == @current, do: "step-time-short")}
            class="font-mono text-sm tabular-nums opacity-70"
          >
            {Duration.short(row.step.duration_ms)}
          </span>
        </button>
      <% end %>
    </div>
    """
  end

  attr :segments, :list, required: true
  attr :loc, :map, required: true
  attr :elapsed_ms, :integer, required: true
  attr :total_ms, :integer, required: true

  @doc "Barra inferior do mobile que abre a fila."
  def queue_bar(assigns) do
    ~H"""
    <button
      id="run-queue-open"
      type="button"
      phx-click="toggle_queue"
      class="flex w-full flex-col gap-2.5 rounded-2xl border border-base-300 bg-base-100 px-4 py-3.5 text-left shadow-sm lg:hidden"
    >
      <.run_bar
        segments={@segments}
        current={@loc.index}
        fraction={@loc.step_elapsed / @loc.step.duration_ms}
        class="h-2.5"
      />
      <span class="flex items-center justify-between text-sm opacity-80">
        <span>
          <b data-role="elapsed" class="font-mono tabular-nums">
            {Duration.short(div(@elapsed_ms, 1000) * 1000)}
          </b>
          / {Duration.short(@total_ms)}
        </span>
        <span class="inline-flex items-center gap-1.5 font-semibold">
          Ver fila <.icon name="hero-chevron-up" class="size-4" />
        </span>
      </span>
    </button>
    """
  end

  attr :rows, :list, required: true
  attr :current, :integer, required: true
  attr :status, :atom, required: true
  attr :elapsed_ms, :integer, required: true
  attr :total_ms, :integer, required: true

  @doc "Fila em folha inferior (mobile): só o que falta, com as concluídas resumidas."
  def sheet(assigns) do
    assigns = assign(assigns, :rows, from_current(assigns.rows, assigns.current))

    ~H"""
    <div id="run-sheet" class="fixed inset-0 z-40 lg:hidden">
      <div class="absolute inset-0 bg-black/50" phx-click="toggle_queue" aria-hidden="true"></div>
      <div class="absolute inset-x-0 bottom-0 flex max-h-[78vh] flex-col gap-2 rounded-t-[1.75rem] border-t border-base-300 bg-base-100 px-5 pb-6 pt-3 shadow-2xl">
        <div class="mx-auto h-1.5 w-10 rounded-full bg-base-300" aria-hidden="true"></div>
        <div class="flex items-center justify-between gap-3 pt-1">
          <div>
            <h2 class="text-lg font-bold">Fila</h2>
            <p class="text-sm opacity-70">
              Restam <span data-role="remaining">{step_short(@total_ms - @elapsed_ms)}</span>
            </p>
          </div>
          <div class="flex items-center gap-2">
            <.play_pause status={@status} id="run-sheet-toggle" class="size-12" />
            <button
              id="run-queue-close"
              type="button"
              phx-click="toggle_queue"
              aria-label="Fechar fila"
              class="inline-flex size-12 items-center justify-center rounded-full border border-base-300 transition hover:bg-base-200"
            >
              <.icon name="hero-x-mark" class="size-5" />
            </button>
          </div>
        </div>
        <p
          :if={@current > 0}
          id="run-sheet-done"
          class="rounded-xl border border-dashed border-base-300 px-3 py-2.5 text-sm opacity-70"
        >
          <.icon name="hero-check" class="mr-1.5 size-4 text-success" />
          {@current} {if @current == 1, do: "etapa concluída", else: "etapas concluídas"}
        </p>
        <.queue rows={@rows} current={@current} prefix="sheet" class="min-h-0" />
        <p class="pt-1 text-center text-xs opacity-70">Toque numa etapa para pular até ela</p>
      </div>
    </div>
    """
  end

  defp from_current(rows, current) do
    pos = Enum.find_index(rows, &match?(%{kind: :step, step: %{index: ^current}}, &1)) || 0
    pos = if pos > 0 and match?(%{kind: :header}, Enum.at(rows, pos - 1)), do: pos - 1, else: pos
    Enum.drop(rows, pos)
  end

  attr :plan_name, :string, required: true
  attr :loc, :map, required: true
  attr :status, :atom, required: true
  attr :step_count, :integer, required: true
  attr :upcoming, :list, required: true
  attr :segments, :list, required: true
  attr :elapsed_ms, :integer, required: true
  attr :total_ms, :integer, required: true
  attr :auto_paused?, :boolean, default: false

  @doc "Tela cheia: a cor da etapa vira o fundo; só o essencial, em corpo grande."
  def focus(assigns) do
    assigns = assign(assigns, :next, List.first(assigns.upcoming))

    ~H"""
    <div
      id="run-focus"
      class="fixed inset-0 z-50 flex flex-col gap-4 overflow-y-auto px-5 py-5 text-white sm:px-14 sm:py-9"
      style={"background: #{Palette.hex(@loc.step.color)}"}
    >
      <div class="flex items-start justify-between gap-4">
        <div class="min-w-0">
          <p class="truncate text-lg font-semibold">{@plan_name}</p>
          <p class="truncate text-sm text-white/80">
            {[Progress.path_label(@loc.step), "etapa #{@loc.index + 1} de #{@step_count}"]
            |> Enum.reject(&is_nil/1)
            |> Enum.join(" · ")}
          </p>
        </div>
        <button
          id="run-focus-close"
          type="button"
          phx-click="toggle_focus"
          class="inline-flex h-12 shrink-0 items-center gap-2.5 rounded-2xl border border-white/40 bg-black/20 px-5 text-sm font-semibold transition hover:bg-black/30"
        >
          <.icon name="hero-arrows-pointing-in" class="size-5" /> Sair do foco
        </button>
      </div>

      <div class="flex flex-1 flex-col items-center justify-center gap-2 text-center">
        <p id="focus-step-name" class="text-5xl font-bold tracking-tight sm:text-7xl">
          {@loc.step.name}
        </p>
        <p
          :if={@auto_paused?}
          id="focus-auto-paused"
          class="inline-flex items-center gap-2 rounded-2xl bg-black/25 px-4 py-2 text-sm font-semibold"
        >
          <.icon name="hero-pause-circle-solid" class="size-[18px]" />
          Pausa ao terminar · toque em play
        </p>
        <p
          id="focus-time"
          data-role="step-time"
          class="font-mono text-[clamp(5.5rem,27vw,21rem)] font-bold leading-none tracking-tighter tabular-nums"
        >
          {step_clock(@loc.step_remaining)}
        </p>
        <div class="mt-3 h-3 w-full max-w-3xl overflow-hidden rounded-full bg-black/30">
          <div
            data-role="step-bar"
            class="h-full rounded-full bg-white"
            style={"width: #{percent(@loc.step_remaining, @loc.step.duration_ms)}%"}
          >
          </div>
        </div>
        <.pause_pill
          :if={@loc.index + 1 < @step_count}
          id="focus-pause-at-end"
          step={@loc.step}
          focus
        />
      </div>

      <div class="flex flex-wrap items-end justify-between gap-x-6 gap-y-4">
        <div class="min-w-0 flex-1 basis-40">
          <p :if={@next}>
            <span class="block text-xs font-bold uppercase tracking-[0.1em] text-white/80">A seguir</span>
            <span class="text-2xl font-semibold sm:text-3xl">
              {@next.name}
              <span class="ml-2 font-mono text-white/80">{Duration.short(@next.duration_ms)}</span>
            </span>
          </p>
        </div>
        <div class="flex items-center gap-4 sm:gap-5">
          <button
            id="focus-prev"
            type="button"
            phx-click="prev"
            aria-label="Etapa anterior"
            class="inline-flex size-14 items-center justify-center rounded-full border border-white/40 bg-black/20 transition hover:bg-black/30"
          >
            <.icon name="hero-backward" class="size-6" />
          </button>
          <button
            id="focus-toggle"
            type="button"
            phx-click={if(@status == :running, do: "pause", else: "play")}
            aria-label={if(@status == :running, do: "Pausar", else: "Retomar")}
            class="inline-flex size-20 items-center justify-center rounded-full bg-white text-neutral transition hover:scale-105 sm:size-24"
          >
            <.icon
              name={if(@status == :running, do: "hero-pause-solid", else: "hero-play-solid")}
              class="size-1/2"
            />
          </button>
          <button
            id="focus-next"
            type="button"
            phx-click="next"
            aria-label="Próxima etapa"
            class="inline-flex size-14 items-center justify-center rounded-full border border-white/40 bg-black/20 transition hover:bg-black/30"
          >
            <.icon name="hero-forward" class="size-6" />
          </button>
        </div>
        <div class="flex-1 basis-40 text-right">
          <p class="text-xs font-bold uppercase tracking-[0.1em] text-white/80">Restante no plano</p>
          <p data-role="remaining" class="font-mono text-2xl font-semibold tabular-nums sm:text-3xl">
            {step_short(@total_ms - @elapsed_ms)}
          </p>
        </div>
      </div>

      <.run_bar
        segments={@segments}
        current={@loc.index}
        fraction={@loc.step_elapsed / @loc.step.duration_ms}
        light
        class="h-3.5"
      />
    </div>
    """
  end
end
