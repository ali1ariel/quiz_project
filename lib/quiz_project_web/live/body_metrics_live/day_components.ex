defmodule QuizProjectWeb.BodyMetricsLive.DayComponents do
  @moduledoc "Blocos das telas do relógio."
  use QuizProjectWeb, :html

  alias QuizProject.BodyMetrics.Day

  import QuizProjectWeb.BodyMetricsLive.Components, only: [section_toggle: 1]
  import QuizProjectWeb.BodyMetricsLive.DayFormat
  import QuizProjectWeb.BodyMetricsLive.Tabs, only: [day_path: 2]

  @card "rounded-3xl border border-base-300 bg-base-200"
  @round "flex size-11 flex-none items-center justify-center rounded-full border border-base-300 bg-base-200 transition hover:border-primary hover:text-primary"
  # {estágio, nome}, na ordem das faixas do mapa.
  @stages [{:awake, "Acordado"}, {:rem, "REM"}, {:light, "Leve"}, {:deep, "Profundo"}]

  attr :view, :atom, required: true
  attr :date, Date, required: true
  attr :today, Date, required: true
  attr :month, Date, default: nil, doc: "mês do calendário aberto"
  attr :recorded, :any, required: true, doc: "dias com registro"
  attr :dots, :map, required: true, doc: "classe do ponto de cada dia da semana"

  def day_nav(assigns) do
    # A semana termina hoje, ou deixa o dia escolhido no meio quando ele é antigo.
    last = Enum.min([assigns.today, Date.add(assigns.date, 3)], Date)
    last = if Date.diff(assigns.today, assigns.date) < 7, do: assigns.today, else: last

    assigns = assign(assigns, round: @round, week: Date.range(Date.add(last, -6), last))

    ~H"""
    <div class="mx-auto w-full max-w-xl space-y-2">
      <div class="flex items-center gap-2">
        <.link
          id="health-previous-day"
          patch={day_path(@view, Date.add(@date, -1))}
          aria-label="Dia anterior"
          class={@round}
        >
          <.icon name="hero-chevron-left" class="size-5" />
        </.link>
        <button
          type="button"
          id="health-calendar-toggle"
          phx-click="toggle_calendar"
          aria-expanded={to_string(@month != nil)}
          class="flex min-h-11 flex-1 items-center justify-center gap-2 rounded-full border border-base-300 bg-base-200 font-bold"
        >
          {day_label(@date, @today)}
          <.icon name="hero-chevron-down" class="size-4 opacity-60" />
        </button>
        <.link
          :if={Date.before?(@date, @today)}
          id="health-next-day"
          patch={day_path(@view, Date.add(@date, 1))}
          aria-label="Próximo dia"
          class={@round}
        >
          <.icon name="hero-chevron-right" class="size-5" />
        </.link>
        <span :if={!Date.before?(@date, @today)} class={[@round, "opacity-30"]} aria-hidden="true">
          <.icon name="hero-chevron-right" class="size-5" />
        </span>
      </div>

      <.calendar
        :if={@month}
        view={@view}
        month={@month}
        date={@date}
        today={@today}
        recorded={@recorded}
      />

      <div class="flex gap-1">
        <.link
          :for={day <- @week}
          id={"health-week-#{day}"}
          patch={day_path(@view, day)}
          aria-current={day == @date && "date"}
          class="flex min-h-14 flex-1 flex-col items-center justify-center gap-1 rounded-2xl border border-transparent transition hover:border-base-300 aria-[current=date]:border-base-300 aria-[current=date]:bg-base-200"
        >
          <span class="text-[11px] opacity-60">{weekday(day)}</span>
          <strong class="text-sm tabular-nums">{day.day}</strong>
          <span class={["size-1.5 rounded-full", Map.get(@dots, day, "bg-base-300")]}></span>
        </.link>
      </div>
    </div>
    """
  end

  @doc "Pontos da semana nas telas do relógio: a cor da nota do sono."
  def sleep_dots(sleep) do
    for {date, %{main: %{score: score}}} <- sleep, is_number(score), into: %{} do
      {date, grade_bg(score)}
    end
  end

  attr :view, :atom, required: true
  attr :month, Date, required: true
  attr :date, Date, required: true
  attr :today, Date, required: true
  attr :recorded, :any, required: true

  defp calendar(assigns) do
    assigns =
      assign(assigns,
        card: @card,
        blanks: rem(Date.day_of_week(assigns.month), 7),
        days: Date.range(assigns.month, Date.end_of_month(assigns.month))
      )

    ~H"""
    <div id="health-calendar" class={[@card, "p-3"]}>
      <div class="flex items-center justify-between">
        <button
          type="button"
          id="health-month-previous"
          phx-click="month"
          phx-value-step="-1"
          aria-label="Mês anterior"
          class="flex size-11 items-center justify-center"
        >
          <.icon name="hero-chevron-left" class="size-4" />
        </button>
        <p class="text-sm font-bold capitalize">{month_name(@month)} {@month.year}</p>
        <button
          type="button"
          id="health-month-next"
          phx-click="month"
          phx-value-step="1"
          aria-label="Próximo mês"
          class="flex size-11 items-center justify-center"
        >
          <.icon name="hero-chevron-right" class="size-4" />
        </button>
      </div>
      <div class="grid grid-cols-7 gap-0.5 text-center">
        <span :for={day <- ~w(D S T Q Q S S)} class="text-[11px] opacity-60">{day}</span>
        <span :for={_ <- 1..@blanks//1}></span>
        <%= for day <- @days do %>
          <span :if={Date.after?(day, @today)} class="h-10 py-2 text-xs opacity-30">{day.day}</span>
          <.link
            :if={!Date.after?(day, @today)}
            id={"health-calendar-day-#{day}"}
            patch={day_path(@view, day)}
            aria-current={day == @date && "date"}
            aria-label={Calendar.strftime(day, "%d/%m/%Y")}
            class="relative flex h-10 items-center justify-center rounded-lg text-xs transition hover:bg-base-300 aria-[current=date]:bg-primary aria-[current=date]:text-primary-content"
          >
            {day.day}
            <span
              :if={day in @recorded}
              data-recorded
              class="absolute bottom-1 left-1/2 size-1 -translate-x-1/2 rounded-full bg-current"
            ></span>
          </.link>
        <% end %>
      </div>
    </div>
    """
  end

  attr :index, :map, required: true
  attr :date, Date, required: true
  attr :today, Date, required: true
  attr :night, :map, default: nil
  attr :previous_night, :map, default: nil
  attr :heart_rate, :integer, default: nil
  attr :previous_heart_rate, :integer, default: nil
  attr :open, :any, required: true
  attr :stage, :string, default: nil

  @doc "O dia: sono em destaque; energia, sinais e atividade recolhidos no celular."
  def summary(assigns) do
    energy = assigns.index.energy[assigns.date]
    temperature = assigns.index.temperature[assigns.date]
    workouts = Map.get(assigns.index.workouts, assigns.date, [])

    assigns =
      assign(assigns,
        card: @card,
        energy_hint:
          if(energy, do: "#{energy} · #{elem(grade(energy), 0)}", else: "Sem pontuação"),
        signals_hint: signals_hint(assigns.heart_rate, temperature),
        activity_hint: activity_hint(workouts)
      )

    ~H"""
    <div class="grid items-start gap-3 lg:grid-cols-3">
      <section id="health-sleep-card" class={[@card, "space-y-4 p-4"]}>
        <%= if @night do %>
          <div class="flex items-center justify-between">
            <h2 class="font-bold">Sono</h2>
            <.link
              patch={day_path(:sleep, @date)}
              class="flex min-h-11 items-center text-sm opacity-60 hover:opacity-100"
            >
              Ver detalhes
            </.link>
          </div>
          <.sleep_headline night={@night.main} previous={@previous_night} />
          <.hypnogram id="health-summary-hypnogram" night={@night.main} stage={@stage} />
          <.stage_chips night={@night.main} stage={@stage} />
          <div
            :for={nap <- @night.naps}
            class="flex items-center gap-3 border-t border-base-300 pt-3 text-sm"
          >
            <span class="opacity-60">Cochilo</span>
            <span class="flex-1">{clock(nap.from)} – {clock(nap.to)}</span>
            <strong>{duration(nap.asleep)}</strong>
          </div>
        <% else %>
          <h2 class="font-bold">Sono</h2>
          <p id="health-no-sleep" class="py-6 text-center text-sm opacity-60">
            Sem registro de sono neste dia.
          </p>
        <% end %>
      </section>

      <div class="space-y-3">
        <.foldable id="energy" title="Pontuação de energia" hint={@energy_hint} open={@open}>
          <.energy index={@index} date={@date} today={@today} />
        </.foldable>
        <.foldable id="signals" title="Sinais durante o sono" hint={@signals_hint} open={@open}>
          <.signals
            index={@index}
            date={@date}
            heart_rate={@heart_rate}
            previous_heart_rate={@previous_heart_rate}
          />
        </.foldable>
      </div>

      <.foldable id="activity" title="Atividade" hint={@activity_hint} open={@open}>
        <.activity_totals index={@index} date={@date} />
        <.link
          patch={day_path(:activity, @date)}
          class="flex min-h-11 items-center text-sm opacity-60 hover:opacity-100"
        >
          Ver detalhes
        </.link>
      </.foldable>
    </div>
    """
  end

  defp signals_hint(nil, nil), do: "Sem registro"

  defp signals_hint(heart_rate, temperature) do
    [heart_rate && "FC #{heart_rate} bpm", temperature && "#{decimal(temperature)} °C"]
    |> Enum.filter(& &1)
    |> Enum.join(" · ")
  end

  defp activity_hint([]), do: "Nenhum treino"

  defp activity_hint(workouts),
    do: "#{sum(workouts, :minutes)} min · #{sum(workouts, :calories)} kcal"

  defp sum(workouts, key), do: workouts |> Enum.map(&(Map.fetch!(&1, key) || 0)) |> Enum.sum()

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :hint, :string, required: true
  attr :open, :any, required: true
  slot :inner_block, required: true

  # Recolhível só no celular, como as seções do Corpo.
  defp foldable(assigns) do
    assigns = assign(assigns, card: @card)

    ~H"""
    <section id={"health-group-#{@id}"} class={@card}>
      <.section_toggle id={@id} open={@id in @open} title={@title} hint={@hint} />
      <div class={["space-y-3 p-4 max-md:pt-0", @id not in @open && "max-md:hidden"]}>
        <h2 class="hidden font-bold md:block">{@title}</h2>
        {render_slot(@inner_block)}
      </div>
    </section>
    """
  end

  attr :night, :map, required: true
  attr :previous, :map, default: nil

  defp sleep_headline(assigns) do
    %{night: night, previous: previous} = assigns

    assigns =
      assign(assigns,
        time: change(night.asleep, previous && previous.asleep, :higher, &short_duration/1),
        score: change(night.score, previous && previous.score, :higher, &whole/1)
      )

    ~H"""
    <div class="flex items-start justify-between gap-3">
      <div>
        <p class={["text-xs font-semibold", (@time && toned(@time.tone)) || "opacity-60"]}>
          {if @night.totals, do: "Tempo de sono", else: "Tempo na cama"}
        </p>
        <p class="flex items-baseline gap-2">
          <span class="whitespace-nowrap text-3xl font-bold tabular-nums">
            {duration(@night.asleep)}
          </span>
          <.delta change={@time} />
        </p>
        <p class="text-sm tabular-nums opacity-60">{clock(@night.from)} – {clock(@night.to)}</p>
      </div>
      <div :if={@night.score} class="text-right">
        <p class="text-xs opacity-60">Pontuação</p>
        <p class="text-3xl font-bold tabular-nums">{@night.score}</p>
        <p class="flex items-baseline justify-end gap-2">
          <.delta change={@score} />
          <span class={["text-sm font-bold", grade_text(@night.score)]}>
            {elem(grade(@night.score), 0)}
          </span>
        </p>
      </div>
    </div>
    """
  end

  attr :change, :map, default: nil

  defp delta(assigns) do
    ~H"""
    <span
      :if={@change}
      data-tone={@change.tone}
      class={["text-xs font-bold tabular-nums", toned(@change.tone) || "opacity-60"]}
    >
      {@change.text}
    </span>
    """
  end

  attr :id, :string, required: true
  attr :night, :map, required: true
  attr :stage, :string, default: nil, doc: "estágio em destaque"

  # O mapa dos estágios. Ler um horário é todo no navegador.
  defp hypnogram(assigns) do
    %{night: night} = assigns
    names = Map.new(@stages)
    lanes = Enum.with_index(@stages, fn {stage, _}, i -> {stage, i} end) |> Map.new()

    bars =
      Enum.map(night.segments, fn segment ->
        %{
          stage: segment.stage,
          left: percent(segment.from, night.span),
          width: percent(segment.to - segment.from, night.span),
          lane: lanes[segment.stage]
        }
      end)

    links =
      night.segments
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.reject(fn [a, b] -> a.stage == b.stage end)
      |> Enum.map(fn [a, b] ->
        {low, high} = Enum.min_max([lanes[a.stage], lanes[b.stage]])
        %{left: percent(b.from, night.span), top: low * 25 + 12.5, height: (high - low) * 25}
      end)

    points = Enum.map(night.segments, &[&1.from, &1.to, names[&1.stage]])
    start = night.from.hour * 60 + night.from.minute

    assigns =
      assign(assigns,
        # O que o navegador escreve fica fora dos patches: o id muda com o sono,
        # para outro dia não herdar a leitura deste.
        key: "#{assigns.id}-#{NaiveDateTime.to_iso8601(night.from, :basic)}",
        names: Enum.map(@stages, &elem(&1, 1)),
        bars: bars,
        links: links,
        points: Jason.encode!(points),
        start: start
      )

    ~H"""
    <p :if={@bars == []} class="py-4 text-center text-sm opacity-60">
      O relógio não registrou os estágios deste sono.
    </p>
    <div
      :if={@bars != []}
      id={@id}
      phx-hook=".SleepScrub"
      data-points={@points}
      data-start={@start}
      data-span={@night.span}
      data-highlight={@stage}
      class="space-y-1"
    >
      <p class="text-right">
        <span
          id={"#{@key}-readout"}
          phx-update="ignore"
          data-readout
          class="inline-block rounded-full bg-base-content px-3 py-1 text-xs font-semibold text-base-100 tabular-nums"
        >
          {clock(@night.from)} – {clock(@night.to)}
        </span>
      </p>
      <div class="flex gap-2">
        <div class="w-16 flex-none text-[11px] opacity-60">
          <span :for={name <- @names} class="flex h-8 items-center">{name}</span>
        </div>
        <div class="min-w-0 flex-1">
          <div
            data-track
            role="img"
            aria-label={"Estágios do sono, de #{clock(@night.from)} a #{clock(@night.to)}"}
            class="relative h-32 cursor-crosshair touch-pan-y"
          >
            <span
              :for={link <- @links}
              class="absolute w-px bg-base-content/20"
              style={"left: #{link.left}%; top: #{link.top}%; height: #{link.height}%"}
            ></span>
            <span
              :for={bar <- @bars}
              data-stage={bar.stage}
              class="absolute h-6 min-w-0.5 rounded-sm transition-opacity"
              style={"left: #{bar.left}%; width: #{bar.width}%; top: #{bar.lane * 2 + 0.25}rem"}
            ></span>
            <span
              id={"#{@key}-cursor"}
              phx-update="ignore"
              data-cursor
              hidden
              class="absolute inset-y-0 w-0.5 bg-base-content"
            ></span>
          </div>
          <div class="flex justify-between text-[11px] tabular-nums opacity-60">
            <span>{clock(@night.from)}</span>
            <span>{clock(@night.to)}</span>
          </div>
        </div>
      </div>
      <input
        type="range"
        id={"#{@key}-slider"}
        phx-update="ignore"
        data-slider
        min="0"
        max="1000"
        value="500"
        aria-label="Arraste para escolher o horário"
        class="ml-18 h-11 w-[calc(100%-4.5rem)] accent-primary"
      />
    </div>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".SleepScrub">
      // Arrastar o controle ou passar o mouse mostra o horário e o estágio,
      // sem ida ao servidor.
      export default {
        mounted() {
          this.el.addEventListener("input", e => {
            if (e.target.matches("[data-slider]")) this.show(e.target.value / 1000)
          })
          const follow = e => {
            const track = e.target.closest("[data-track]")
            if (!track) return
            const box = track.getBoundingClientRect()
            const share = Math.min(1, Math.max(0, (e.clientX - box.left) / box.width))
            this.el.querySelector("[data-slider]").value = share * 1000
            this.show(share)
          }
          this.el.addEventListener("pointermove", follow)
          this.el.addEventListener("click", follow)
        },
        show(share) {
          const at = share * Number(this.el.dataset.span)
          const points = JSON.parse(this.el.dataset.points)
          const point = points.find(([from, to]) => at >= from && at < to)
          const minute = Math.floor(Number(this.el.dataset.start) + at) % 1440
          const two = n => String(n).padStart(2, "0")
          const clock = `${two(Math.floor(minute / 60))}:${two(minute % 60)}`
          this.el.querySelector("[data-readout]").textContent =
            point ? `${clock} · ${point[2]}` : `${clock} · sem leitura`
          const cursor = this.el.querySelector("[data-cursor]")
          cursor.hidden = false
          cursor.style.left = `${share * 100}%`
        }
      }
    </script>
    """
  end

  defp percent(value, total), do: Float.round(value / total * 100, 2)

  attr :night, :map, required: true
  attr :stage, :string, default: nil

  # A legenda filtra o mapa.
  defp stage_chips(assigns) do
    assigns = assign(assigns, stages: @stages)

    ~H"""
    <div :if={@night.totals} class="grid grid-cols-4 gap-1">
      <button
        :for={{stage, name} <- @stages}
        type="button"
        id={"health-stage-#{stage}"}
        phx-click="stage"
        phx-value-id={stage}
        aria-pressed={to_string(@stage == to_string(stage))}
        class="min-h-11 rounded-xl p-1 text-left transition aria-pressed:bg-base-300"
      >
        <span class="flex items-center gap-1 text-[11px] opacity-60">
          <span data-stage={stage} data-swatch class="size-2 flex-none rounded-full"></span>
          {name}
        </span>
        <strong class="text-sm tabular-nums">{short_duration(@night.totals[stage])}</strong>
      </button>
    </div>
    """
  end

  attr :night, :map, required: true
  attr :stage, :string, default: nil

  defp stage_bars(assigns) do
    assigns = assign(assigns, stages: @stages)

    ~H"""
    <div class="space-y-1">
      <button
        :for={{stage, name} <- @stages}
        type="button"
        id={"health-stage-#{stage}"}
        phx-click="stage"
        phx-value-id={stage}
        aria-pressed={to_string(@stage == to_string(stage))}
        class="block min-h-11 w-full space-y-1 rounded-xl p-2 text-left transition aria-pressed:bg-base-300"
      >
        <span class="flex justify-between gap-2 text-sm">
          <span>
            <strong>{name}</strong>
            <span class="opacity-60">{round(percent(@night.totals[stage], @night.span))}%</span>
          </span>
          <span class="tabular-nums">{duration(@night.totals[stage])}</span>
        </span>
        <span class="block h-2 rounded-full bg-base-300">
          <span
            data-stage={stage}
            data-swatch
            class="block h-2 rounded-full"
            style={"width: #{percent(@night.totals[stage], @night.span)}%"}
          ></span>
        </span>
      </button>
    </div>
    """
  end

  attr :index, :map, required: true
  attr :date, Date, required: true
  attr :today, Date, required: true

  defp energy(assigns) do
    %{index: index, date: date} = assigns
    score = index.energy[date]
    previous = Day.previous_date(index.energy, date)

    assigns =
      assign(assigns,
        score: score,
        change: change(score, previous && index.energy[previous], :higher, &whole/1),
        week: Date.range(Date.add(date, -6), date)
      )

    ~H"""
    <p :if={!@score} id="health-no-energy" class="py-4 text-center text-sm opacity-60">
      {if @date == @today,
        do: "A pontuação de hoje ainda não chegou.",
        else: "Sem pontuação neste dia."}
    </p>
    <div :if={@score} class="flex items-end justify-between gap-3">
      <div>
        <p class="flex items-baseline gap-2">
          <span class="text-3xl font-bold tabular-nums">{@score}</span>
          <.delta change={@change} />
        </p>
        <p class={["text-sm font-bold", grade_text(@score)]}>{elem(grade(@score), 0)}</p>
      </div>
      <div class="flex gap-2">
        <div :for={day <- @week} class="flex flex-col items-center gap-1">
          <div class={[
            "relative h-13 w-3 rounded-full bg-base-300",
            day == @date && "outline-2 outline-offset-1 outline-base-content"
          ]}>
            <span
              :if={@index.energy[day]}
              class={["absolute left-px size-2.5 rounded-full", grade_bg(@index.energy[day])]}
              style={"bottom: #{@index.energy[day] * 0.82}%"}
            ></span>
          </div>
          <span class={["text-[11px] tabular-nums", day != @date && "opacity-60"]}>{day.day}</span>
        </div>
      </div>
    </div>
    """
  end

  attr :index, :map, required: true
  attr :date, Date, required: true
  attr :heart_rate, :integer, default: nil
  attr :previous_heart_rate, :integer, default: nil

  # Cada sinal numa faixa do menor ao maior valor dos últimos 30 dias.
  defp signals(assigns) do
    %{index: index, date: date} = assigns
    temperature = index.temperature[date]
    previous = Day.previous_date(index.temperature, date)

    recent =
      for {day, value} <- index.temperature, Date.diff(date, day) in 0..29, do: value

    assigns =
      assign(assigns,
        temperature: temperature,
        range: if(temperature, do: Enum.min_max(recent)),
        heart_change: change(assigns.heart_rate, assigns.previous_heart_rate, :lower, &whole/1),
        temperature_change:
          change(temperature, previous && index.temperature[previous], nil, &decimal/1)
      )

    ~H"""
    <p :if={!@heart_rate && !@temperature} class="py-4 text-center text-sm opacity-60">
      Sem leituras durante o sono.
    </p>
    <div :if={@heart_rate} id="health-signal-heart">
      <p class={["text-xs", (@heart_change && toned(@heart_change.tone)) || "opacity-60"]}>
        Frequência cardíaca no sono
      </p>
      <p class="flex items-baseline gap-2">
        <strong class="text-xl tabular-nums">{@heart_rate} bpm</strong>
        <.delta change={@heart_change} />
      </p>
    </div>
    <div :if={@temperature} id="health-signal-temperature" class="flex items-center gap-3">
      <div class="flex-1">
        <p class="text-xs opacity-60">Temperatura da pele</p>
        <p class="flex items-baseline gap-2">
          <strong class="text-xl tabular-nums">{decimal(@temperature)} °C</strong>
          <.delta change={@temperature_change} />
        </p>
      </div>
      <div class="w-32">
        <div class="relative h-2 rounded-full bg-base-300">
          <span
            class="absolute -top-1 size-4 -translate-x-1/2 rounded-full border-2 border-base-200 bg-primary"
            style={"left: #{position(@temperature, @range)}%"}
          ></span>
        </div>
        <div class="flex justify-between pt-1 text-[11px] tabular-nums opacity-60">
          <span>{decimal(elem(@range, 0))}</span>
          <span>{decimal(elem(@range, 1))}</span>
        </div>
      </div>
    </div>
    """
  end

  defp position(_value, {same, same}), do: 50

  defp position(value, {low, high}),
    do: Float.round(8 + 84 * (value - low) / (high - low), 1)

  attr :index, :map, required: true
  attr :date, Date, required: true

  defp activity_totals(assigns) do
    %{index: index, date: date} = assigns
    workouts = Map.get(index.workouts, date, [])
    previous = Day.previous_date(index.workouts, date)
    minutes = sum(workouts, :minutes)

    assigns =
      assign(assigns,
        workouts: workouts,
        minutes: minutes,
        calories: sum(workouts, :calories),
        distance: workouts |> Enum.map(&(&1.distance_km || 0)) |> Enum.sum(),
        change:
          if(workouts != [] && previous,
            do: change(minutes, sum(index.workouts[previous], :minutes), :higher, &whole/1)
          )
      )

    ~H"""
    <p :if={@workouts == []} id="health-no-workouts" class="py-4 text-center text-sm opacity-60">
      Nenhum treino neste dia.
    </p>
    <div :if={@workouts != []} class="space-y-3">
      <div class="flex gap-6">
        <div>
          <p class="text-3xl font-bold tabular-nums">{@minutes}</p>
          <p class="flex items-baseline gap-1 text-xs">
            <span class="opacity-60">minutos</span> <.delta change={@change} />
          </p>
        </div>
        <div>
          <p class="text-3xl font-bold tabular-nums">{@calories}</p>
          <p class="text-xs opacity-60">kcal</p>
        </div>
        <div :if={@distance > 0}>
          <p class="text-3xl font-bold tabular-nums">{decimal(@distance, 2)}</p>
          <p class="text-xs opacity-60">km</p>
        </div>
      </div>
      <ul>
        <li
          :for={workout <- @workouts}
          class="flex items-center gap-3 border-t border-base-300 py-2 text-sm"
        >
          <span class="w-11 tabular-nums opacity-60">{clock(workout.from)}</span>
          <strong class="flex-1">{workout_name(workout)}</strong>
          <span class="tabular-nums">{workout.minutes} min</span>
        </li>
      </ul>
    </div>
    """
  end

  attr :index, :map, required: true
  attr :date, Date, required: true
  attr :night, :map, default: nil
  attr :previous_night, :map, default: nil
  attr :heart_rate, :integer, default: nil
  attr :previous_heart_rate, :integer, default: nil
  attr :stage, :string, default: nil

  def sleep_day(assigns) do
    assigns = assign(assigns, card: @card)

    ~H"""
    <p :if={!@night} id="health-no-sleep" class={[@card, "p-8 text-center opacity-60"]}>
      Sem registro de sono neste dia.
    </p>
    <div :if={@night} class="grid items-start gap-3 lg:grid-cols-2">
      <div class="space-y-3">
        <section class={[@card, "p-4"]}>
          <.sleep_headline night={@night.main} previous={@previous_night} />
        </section>
        <section class={[@card, "space-y-3 p-4"]}>
          <h2 class="font-bold">Estágios do sono</h2>
          <.hypnogram id="health-sleep-hypnogram" night={@night.main} stage={@stage} />
          <.stage_bars :if={@night.main.totals} night={@night.main} stage={@stage} />
        </section>
      </div>
      <div class="space-y-3">
        <.night_facts night={@night.main} previous={@previous_night} />
        <section class={[@card, "space-y-3 p-4"]}>
          <h2 class="font-bold">Sinais durante o sono</h2>
          <.signals
            index={@index}
            date={@date}
            heart_rate={@heart_rate}
            previous_heart_rate={@previous_heart_rate}
          />
        </section>
        <section :for={{nap, i} <- Enum.with_index(@night.naps)} class={[@card, "space-y-3 p-4"]}>
          <h2 class="font-bold">Cochilo</h2>
          <p>
            <span class="text-2xl font-bold tabular-nums">{duration(nap.asleep)}</span>
            <span class="text-sm tabular-nums opacity-60">
              {clock(nap.from)} – {clock(nap.to)}
            </span>
          </p>
          <.hypnogram id={"health-nap-hypnogram-#{i}"} night={nap} />
        </section>
      </div>
    </div>
    """
  end

  attr :night, :map, required: true
  attr :previous, :map, default: nil

  defp night_facts(assigns) do
    %{night: night, previous: previous} = assigns

    fact = fn name, value, better, format, text ->
      current = value.(night)
      before = previous && value.(previous)

      current &&
        %{name: name, value: text.(current), change: change(current, before, better, format)}
    end

    facts =
      [
        fact.("Tempo na cama", & &1.in_bed, nil, &short_duration/1, &duration/1),
        fact.("Tempo acordado", & &1.totals[:awake], :lower, &short_duration/1, &duration/1),
        fact.("Despertares", & &1.awakenings, :lower, &whole/1, &whole/1),
        fact.(
          "Sono profundo + REM",
          &(&1.totals && &1.totals.deep + &1.totals.rem),
          :higher,
          &short_duration/1,
          &duration/1
        )
      ]
      |> Enum.filter(& &1)

    assigns = assign(assigns, facts: facts, card: @card)

    ~H"""
    <section id="health-night-facts" class={[@card, "p-4"]}>
      <h2 class="pb-2 font-bold">A noite</h2>
      <dl>
        <div :for={fact <- @facts} class="flex items-baseline gap-2 border-t border-base-300 py-2.5">
          <dt class={["flex-1 text-sm", (fact.change && toned(fact.change.tone)) || "opacity-60"]}>
            {fact.name}
          </dt>
          <dd class="text-sm font-bold tabular-nums">{fact.value}</dd>
          <dd class="w-16 text-right"><.delta change={fact.change} /></dd>
        </div>
      </dl>
    </section>
    """
  end

  attr :index, :map, required: true
  attr :date, Date, required: true
  attr :hourly, :map, required: true

  def activity_day(assigns) do
    assigns =
      assign(assigns, card: @card, workouts: Map.get(assigns.index.workouts, assigns.date, []))

    ~H"""
    <div class="grid items-start gap-3 lg:grid-cols-2">
      <div class="space-y-3">
        <section class={[@card, "space-y-3 p-4"]}>
          <h2 class="font-bold">Atividade</h2>
          <.activity_totals index={@index} date={@date} />
        </section>
        <.heart_chart hourly={@hourly} date={@date} />
      </div>
      <div class="space-y-3">
        <section :for={workout <- @workouts} class={[@card, "space-y-3 p-4"]}>
          <div class="flex justify-between gap-2">
            <h2 class="font-bold">{workout_name(workout)}</h2>
            <span class="text-sm tabular-nums opacity-60">{clock(workout.from)}</span>
          </div>
          <dl class="grid grid-cols-3 gap-3">
            <div :for={
              {name, value} <- [
                {"Duração", "#{workout.minutes} min"},
                {"Calorias", workout.calories},
                {"Distância", workout.distance_km && "#{decimal(workout.distance_km, 2)} km"},
                {"FC média", workout.mean_heart_rate},
                {"FC máxima", workout.max_heart_rate}
              ]
            }>
              <dt class="text-xs opacity-60">{name}</dt>
              <dd class="text-lg font-bold tabular-nums">{value || "—"}</dd>
            </div>
          </dl>
        </section>
      </div>
    </div>
    """
  end

  attr :hourly, :map, required: true
  attr :date, Date, required: true

  defp heart_chart(assigns) do
    ranges = Map.values(assigns.hourly)
    low = ranges |> Enum.map(& &1.min) |> Enum.min(fn -> 40 end)
    high = ranges |> Enum.map(& &1.max) |> Enum.max(fn -> 180 end)

    # Folga até a dezena par mais próxima, para as linhas de referência.
    floor = div(low, 20) * 20
    ceiling = (div(high, 20) + 1) * 20

    bars =
      Enum.map(Enum.sort(assigns.hourly), fn {hour, range} ->
        %{
          left: percent(hour, 24),
          bottom: percent(range.min - floor, ceiling - floor),
          height: percent(range.max - range.min, ceiling - floor),
          average: percent(range.avg - floor, ceiling - floor)
        }
      end)

    texts =
      Map.new(assigns.hourly, fn {hour, range} ->
        {hour, "#{range.min}–#{range.max} bpm"}
      end)

    assigns =
      assign(assigns,
        card: @card,
        low: low,
        high: high,
        bars: bars,
        texts: Jason.encode!(texts),
        marks: for(v <- floor..ceiling//40, do: {v, percent(v - floor, ceiling - floor)})
      )

    ~H"""
    <section id="health-heart" class={[@card, "space-y-3 p-4"]}>
      <h2 class="font-bold">Frequência cardíaca</h2>
      <p :if={@bars == []} class="py-4 text-center text-sm opacity-60">Sem leituras neste dia.</p>
      <div
        :if={@bars != []}
        id="health-heart-chart"
        phx-hook=".HourScrub"
        data-texts={@texts}
        class="space-y-2"
      >
        <div class="flex items-center justify-between gap-2">
          <p>
            <span class="text-2xl font-bold tabular-nums">{@low}–{@high}</span>
            <span class="text-sm opacity-60">bpm</span>
          </p>
          <span
            id={"health-heart-readout-#{@date}"}
            phx-update="ignore"
            data-readout
            class="rounded-full bg-base-content px-3 py-1 text-xs font-semibold text-base-100 tabular-nums"
          >
            Arraste
          </span>
        </div>
        <div class="flex gap-2">
          <div
            data-track
            role="img"
            aria-label="Faixa de frequência cardíaca por hora"
            class="relative h-32 min-w-0 flex-1 touch-pan-y"
          >
            <span
              :for={{_, at} <- @marks}
              class="absolute inset-x-0 h-px bg-base-300"
              style={"bottom: #{at}%"}
            ></span>
            <%= for bar <- @bars do %>
              <span
                class="absolute w-[2.5%] min-h-1 rounded-full bg-error/30"
                style={"left: #{bar.left + 0.8}%; bottom: #{bar.bottom}%; height: #{bar.height}%"}
              ></span>
              <span
                class="absolute h-0.5 w-[2.5%] bg-error"
                style={"left: #{bar.left + 0.8}%; bottom: #{bar.average}%"}
              ></span>
            <% end %>
          </div>
          <div class="relative w-6 flex-none text-[10px] tabular-nums opacity-60">
            <span :for={{value, at} <- @marks} class="absolute right-0" style={"bottom: #{at}%"}>
              {value}
            </span>
          </div>
        </div>
        <div class="flex justify-between pr-8 text-[11px] tabular-nums opacity-60">
          <span>00h</span><span>06h</span><span>12h</span><span>18h</span><span>24h</span>
        </div>
        <input
          type="range"
          id={"health-heart-slider-#{@date}"}
          phx-update="ignore"
          data-slider
          min="0"
          max="23"
          value="12"
          aria-label="Arraste para escolher a hora"
          class="h-11 w-[calc(100%-2rem)] accent-primary"
        />
      </div>
    </section>
    <script :type={Phoenix.LiveView.ColocatedHook} name=".HourScrub">
      export default {
        mounted() {
          this.el.addEventListener("input", e => {
            if (e.target.matches("[data-slider]")) this.show(Number(e.target.value))
          })
          const follow = e => {
            const track = e.target.closest("[data-track]")
            if (!track) return
            const box = track.getBoundingClientRect()
            const share = (e.clientX - box.left) / box.width
            const hour = Math.min(23, Math.max(0, Math.floor(share * 24)))
            this.el.querySelector("[data-slider]").value = hour
            this.show(hour)
          }
          this.el.addEventListener("pointermove", follow)
          this.el.addEventListener("click", follow)
        },
        show(hour) {
          const text = JSON.parse(this.el.dataset.texts)[hour] ?? "sem leitura"
          this.el.querySelector("[data-readout]").textContent =
            `${String(hour).padStart(2, "0")}h · ${text}`
        }
      }
    </script>
    """
  end
end
