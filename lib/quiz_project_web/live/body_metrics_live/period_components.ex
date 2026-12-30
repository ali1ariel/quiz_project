defmodule QuizProjectWeb.BodyMetricsLive.PeriodComponents do
  @moduledoc """
  Telas do relógio num período: médias, totais e uma barra por dia (ou por
  semana). Tocar na barra de um dia o abre.
  """
  use QuizProjectWeb, :html

  alias QuizProject.BodyMetrics.DayStats
  alias QuizProjectWeb.BodyMetricsLive.Data

  import QuizProjectWeb.BodyMetricsLive.DayFormat
  import QuizProjectWeb.BodyMetricsLive.Tabs, only: [day_path: 2]

  # Com menos registros que isso, a média anterior não serve de comparação.
  @min_previous 3
  # Largura de uma barra dentro da sua coluna.
  @bar "w-4/5 max-w-5"
  # Até aqui cabem o valor sobre cada barra e todos os rótulos do eixo.
  @labelled 7
  @card "space-y-3 rounded-3xl border border-base-300 bg-base-200 p-4"
  # {estágio, nome, qual lado é melhor}, de cima para baixo na barra.
  @stages [
    {:awake, "Acordado", :lower},
    {:rem, "REM", :higher},
    {:light, "Leve", nil},
    {:deep, "Profundo", :higher}
  ]

  attr :view, :atom, required: true
  attr :index, :map, required: true
  attr :dates, :list, required: true
  attr :buckets, :list, required: true, doc: "datas de cada barra"
  attr :weekly?, :boolean, required: true
  attr :stats, :map, required: true
  attr :previous, :map, default: nil
  attr :workouts, :list, required: true
  attr :heart, :map, required: true, doc: "faixa de batimentos por dia"

  def period_view(assigns) do
    columns =
      Enum.map(assigns.buckets, fn dates ->
        %{dates: dates, stats: DayStats.averages(assigns.index, dates)}
      end)

    assigns = assign(assigns, columns: columns)

    ~H"""
    <%= case @view do %>
      <% :summary -> %>
        <div class="grid items-start gap-3 lg:grid-cols-3">
          <div class="contents lg:block lg:space-y-3">
            <.sleep_card {assigns} />
            <.stages_card {assigns} class="max-lg:hidden" />
          </div>
          <div class="contents lg:block lg:space-y-3">
            <.energy_card {assigns} />
            <.temperature_card {assigns} class="max-lg:order-last" />
          </div>
          <div class="contents lg:block lg:space-y-3">
            <.activity_card {assigns} />
            <.heart_card {assigns} class="max-lg:hidden" />
          </div>
        </div>
      <% :sleep -> %>
        <div class="grid items-start gap-3 lg:grid-cols-2">
          <div class="space-y-3">
            <.nights_card {assigns} />
            <.stages_card {assigns} />
          </div>
          <div class="space-y-3">
            <.schedule_card {assigns} />
            <.score_card {assigns} />
          </div>
        </div>
      <% :activity -> %>
        <div class="grid items-start gap-3 lg:grid-cols-2">
          <div class="contents lg:block lg:space-y-3">
            <section id="health-period-totals" class={card()}>
              <h2 class="font-bold">Totais</h2>
              <.activity_stats workouts={@workouts} days={length(@dates)} />
            </section>
            <section id="health-period-minutes" class={card()}>
              <h2 class="font-bold">Minutos por dia</h2>
              <.minutes_plot {assigns} />
            </section>
            <.heart_card {assigns} class="max-lg:order-last" />
          </div>
          <.types_card workouts={@workouts} />
        </div>
    <% end %>
    """
  end

  defp card, do: @card

  defp sleep_card(assigns) do
    ~H"""
    <section id="health-period-sleep" class={card()}>
      <h2 class="font-bold">Sono</h2>
      <p :if={@stats.nights == 0} class="py-4 text-center text-sm opacity-60">
        Sem registro de sono no período.
      </p>
      <div :if={@stats.nights > 0} class="space-y-3">
        <div class="flex justify-between gap-3">
          <.figure
            label="Sono médio"
            value={duration(@stats.asleep)}
            change={compare(@stats, @previous, :asleep, :nights, :higher, &short_duration/1)}
          />
          <.score_figure
            label="Pontuação média"
            score={@stats.score}
            change={compare(@stats, @previous, :score, :nights, :higher, &whole/1)}
          />
        </div>
        <.score_plot id="health-plot-sleep" metric={:score} {assigns} />
      </div>
    </section>
    """
  end

  defp nights_card(assigns) do
    ~H"""
    <section id="health-period-nights" class={card()}>
      <h2 class="font-bold">Média das noites</h2>
      <p :if={@stats.nights == 0} class="py-4 text-center text-sm opacity-60">
        Sem registro de sono no período.
      </p>
      <div :if={@stats.nights > 0} class="flex justify-between gap-3">
        <.figure
          label="Tempo de sono"
          value={short_duration(@stats.asleep)}
          change={compare(@stats, @previous, :asleep, :nights, :higher, &short_duration/1)}
        />
        <.score_figure
          label="Pontuação"
          score={@stats.score}
          change={compare(@stats, @previous, :score, :nights, :higher, &whole/1)}
        />
        <.figure
          label="Despertares"
          value={@stats.awakenings && whole(@stats.awakenings)}
          change={compare(@stats, @previous, :awakenings, :nights, :lower, &whole/1)}
        />
      </div>
    </section>
    """
  end

  defp score_card(assigns) do
    ~H"""
    <section :if={@stats.nights > 0} id="health-period-score" class={card()}>
      <h2 class="font-bold">Pontuação</h2>
      <.score_plot id="health-plot-score" metric={:score} {assigns} />
    </section>
    """
  end

  defp energy_card(assigns) do
    ~H"""
    <section id="health-period-energy" class={card()}>
      <h2 class="font-bold">Pontuação de energia</h2>
      <p :if={@stats.energy_days == 0} class="py-4 text-center text-sm opacity-60">
        Sem pontuação no período.
      </p>
      <div :if={@stats.energy_days > 0} class="space-y-3">
        <.score_figure
          label="Média"
          score={@stats.energy}
          change={compare(@stats, @previous, :energy, :energy_days, :higher, &whole/1)}
          class="text-left"
        />
        <.score_plot id="health-plot-energy" metric={:energy} {assigns} />
      </div>
    </section>
    """
  end

  attr :id, :string, required: true
  attr :metric, :atom, required: true
  attr :view, :atom, required: true
  attr :columns, :list, required: true
  attr :weekly?, :boolean, required: true
  attr :rest, :global

  defp score_plot(assigns) do
    %{metric: metric} = assigns

    bars =
      Enum.map(assigns.columns, fn %{stats: stats} ->
        if score = stats[metric] do
          %{
            segments: [
              %{bottom: 0, height: score, class: [@bar, "rounded-t-md", grade_bg(score)]}
            ],
            text: whole(score),
            top: score
          }
        end
      end)

    assigns = assign(assigns, bars: bars)

    ~H"""
    <.plot
      id={@id}
      view={@view}
      columns={@columns}
      weekly?={@weekly?}
      bars={@bars}
      marks={[{"50", 50}, {"100", 100}]}
    />
    """
  end

  attr :class, :string, default: nil

  defp stages_card(assigns) do
    longest =
      assigns.columns
      |> Enum.map(&stage_total(&1.stats.stages))
      |> Enum.max(fn -> 0 end)

    top = max(ceil(longest / 240), 1) * 240

    bars =
      Enum.map(assigns.columns, fn %{stats: %{stages: stages}} ->
        if stages do
          {segments, total} =
            @stages
            |> Enum.reverse()
            |> Enum.map_reduce(0, fn {stage, _, _}, below ->
              segment = %{
                bottom: percent(below, top),
                height: percent(stages[stage], top),
                stage: stage,
                class: @bar
              }

              {segment, below + stages[stage]}
            end)

          %{
            segments: segments,
            text: short_duration(total - stages.awake),
            top: total / top * 100
          }
        end
      end)

    assigns =
      assign(assigns,
        bars: bars,
        stages: @stages,
        marks: for(v <- 240..top//240, do: {"#{div(v, 60)}h", percent(v, top)})
      )

    ~H"""
    <section :if={@stats.stages} id="health-period-stages" class={[card(), @class]}>
      <h2 class="font-bold">{if @weekly?, do: "Estágios por semana", else: "Estágios por noite"}</h2>
      <.plot
        id="health-plot-stages"
        view={@view}
        columns={@columns}
        weekly?={@weekly?}
        bars={@bars}
        marks={@marks}
        height="h-40"
      />
      <dl>
        <div
          :for={{stage, name, better} <- @stages}
          class="flex items-center gap-2 border-t border-base-300 py-2.5 text-sm"
        >
          <span data-stage={stage} class="size-3 flex-none rounded"></span>
          <dt class="flex-1">{name}</dt>
          <dd class="font-bold tabular-nums">{duration(@stats.stages[stage])}</dd>
          <dd class="w-16 text-right">
            <.delta change={compare_stage(@stats, @previous, stage, better)} />
          </dd>
        </div>
      </dl>
    </section>
    """
  end

  defp stage_total(nil), do: 0
  defp stage_total(stages), do: stages |> Map.values() |> Enum.sum()

  defp schedule_card(assigns) do
    nights =
      Enum.map(assigns.columns, fn %{stats: %{bed: bed, wake: wake}} ->
        if bed, do: {bed, if(wake < bed, do: wake + 1440, else: wake)}
      end)

    present = Enum.filter(nights, & &1)
    # A janela vai de três em três horas e acompanha os horários do período.
    {low, high} =
      case present do
        [] ->
          {0, 180}

        _ ->
          first = present |> Enum.map(&elem(&1, 0)) |> Enum.min()
          last = present |> Enum.map(&elem(&1, 1)) |> Enum.max()
          {floor(first / 180) * 180, ceil(last / 180) * 180}
      end

    span = max(high - low, 180)

    bars =
      Enum.map(nights, fn
        nil ->
          nil

        {bed, wake} ->
          segment = %{
            bottom: percent(high - wake, span),
            height: percent(wake - bed, span),
            class: [@bar, "rounded-md bg-primary"]
          }

          %{segments: [segment], text: nil, top: nil}
      end)

    marks =
      for minute <- low..high//180 do
        {"#{div(DayStats.clock_minute(minute), 60)}h", percent(high - minute, span)}
      end

    assigns = assign(assigns, bars: bars, marks: marks)

    ~H"""
    <section :if={@stats.bed} id="health-period-schedule" class={card()}>
      <h2 class="font-bold">Horários</h2>
      <div class="flex justify-between gap-3">
        <.figure label="Dormir" value={clock_text(@stats.bed)} />
        <.figure label="Acordar" value={clock_text(@stats.wake)} class="text-right" />
      </div>
      <.plot
        id="health-plot-schedule"
        view={@view}
        columns={@columns}
        weekly?={@weekly?}
        bars={@bars}
        marks={@marks}
        height="h-40"
      />
    </section>
    """
  end

  defp clock_text(since_evening) do
    minute = DayStats.clock_minute(since_evening)
    Calendar.strftime(Time.new!(div(minute, 60), rem(minute, 60), 0), "%H:%M")
  end

  defp activity_card(assigns) do
    ~H"""
    <section id="health-period-activity" class={card()}>
      <h2 class="font-bold">Atividade</h2>
      <.activity_stats workouts={@workouts} days={length(@dates)} />
      <.minutes_plot {assigns} />
    </section>
    """
  end

  attr :workouts, :list, required: true
  attr :days, :integer, required: true

  defp activity_stats(assigns) do
    assigns =
      assign(assigns,
        minutes: total(assigns.workouts, :minutes),
        calories: total(assigns.workouts, :calories),
        active: assigns.workouts |> Enum.uniq_by(&NaiveDateTime.to_date(&1.from)) |> length()
      )

    ~H"""
    <div class="flex justify-between gap-3">
      <.figure label="Minutos" value={thousands(@minutes)} />
      <.figure label="kcal" value={thousands(@calories)} />
      <.figure label="Dias com treino" value={"#{@active} de #{@days}"} class="text-right" />
    </div>
    """
  end

  defp total(workouts, key), do: workouts |> Enum.map(&(Map.fetch!(&1, key) || 0)) |> Enum.sum()

  defp thousands(number) do
    number
    |> round()
    |> Integer.to_string()
    |> String.replace(~r/\B(?=(\d{3})+$)/, ".")
  end

  defp minutes_plot(assigns) do
    longest =
      assigns.columns |> Enum.map(&(&1.stats.minutes || 0)) |> Enum.max(fn -> 0 end)

    top = max(ceil(longest / 30) * 30, 60)

    bars =
      Enum.map(assigns.columns, fn %{stats: %{minutes: minutes}} ->
        if minutes do
          height = percent(minutes, top)

          %{
            segments: [
              %{bottom: 0, height: height, class: [@bar, "min-h-px rounded-t-md bg-primary"]}
            ],
            text: whole(minutes),
            top: height
          }
        end
      end)

    assigns =
      assign(assigns, bars: bars, marks: [{"#{div(top, 2)}", 50}, {"#{top}", 100}])

    ~H"""
    <.plot
      id="health-plot-minutes"
      view={@view}
      columns={@columns}
      weekly?={@weekly?}
      bars={@bars}
      marks={@marks}
    />
    """
  end

  attr :workouts, :list, required: true

  defp types_card(assigns) do
    types =
      assigns.workouts
      |> Enum.group_by(&workout_name/1)
      |> Enum.map(fn {name, workouts} ->
        %{
          name: name,
          count: length(workouts),
          minutes: total(workouts, :minutes),
          calories: total(workouts, :calories),
          distance: total(workouts, :distance_km)
        }
      end)
      |> Enum.sort_by(& &1.minutes, :desc)

    assigns = assign(assigns, types: types)

    ~H"""
    <section id="health-period-types" class={card()}>
      <h2 class="font-bold">Por tipo de treino</h2>
      <p :if={@types == []} class="py-4 text-center text-sm opacity-60">Nenhum treino no período.</p>
      <ul>
        <li
          :for={type <- @types}
          class="flex items-center gap-3 border-t border-base-300 py-2 text-sm"
        >
          <span class="flex-1">
            <strong class="block">{type.name}</strong>
            <span class="text-xs opacity-60">
              {if type.count == 1, do: "1 vez", else: "#{type.count} vezes"}{if type.distance > 0,
                do: " · #{decimal(type.distance)} km"}
            </span>
          </span>
          <strong class="tabular-nums">{duration(type.minutes)}</strong>
          <span class="w-20 text-right text-xs tabular-nums opacity-60">
            {thousands(type.calories)} kcal
          </span>
        </li>
      </ul>
    </section>
    """
  end

  attr :class, :string, default: nil

  defp temperature_card(assigns) do
    values = for %{stats: %{temperature: value}} <- assigns.columns, value, do: value
    {min, max} = Enum.min_max(values, fn -> {0.0, 0.0} end)
    low = min - 0.5
    span = max - min + 1.0

    bars =
      Enum.map(assigns.columns, fn %{stats: %{temperature: value}} ->
        if value do
          dot = %{
            bottom: percent(value - low, span),
            height: nil,
            class: "size-2 translate-y-1/2 rounded-full bg-primary"
          }

          %{segments: [dot], text: nil, top: nil}
        end
      end)

    marks = for value <- Enum.uniq([min, max]), do: {decimal(value), percent(value - low, span)}
    assigns = assign(assigns, bars: bars, marks: marks)

    ~H"""
    <section :if={@stats.temperature} id="health-period-temperature" class={[card(), @class]}>
      <h2 class="font-bold">Sinais</h2>
      <.figure
        label="Temperatura da pele no sono"
        value={"#{decimal(@stats.temperature)} °C"}
        change={compare(@stats, @previous, :temperature, :temperature_days, nil, &decimal/1)}
      />
      <.plot
        id="health-plot-temperature"
        view={@view}
        columns={@columns}
        weekly?={@weekly?}
        bars={@bars}
        marks={@marks}
        height="h-24"
      />
    </section>
    """
  end

  attr :class, :string, default: nil

  defp heart_card(assigns) do
    ranges =
      Enum.map(assigns.columns, fn %{dates: dates} ->
        days = for date <- dates, range = assigns.heart[date], do: range

        if days != [] do
          {Enum.sum(Enum.map(days, & &1.min)) / length(days),
           Enum.sum(Enum.map(days, & &1.max)) / length(days)}
        end
      end)

    present = Enum.filter(ranges, & &1)
    low = present |> Enum.map(&elem(&1, 0)) |> Enum.min(fn -> 40 end)
    high = present |> Enum.map(&elem(&1, 1)) |> Enum.max(fn -> 180 end)
    bottom = floor(low / 20) * 20
    top = (floor(high / 20) + 1) * 20

    bars =
      Enum.map(ranges, fn
        nil ->
          nil

        {min, max} ->
          segment = %{
            bottom: percent(min - bottom, top - bottom),
            height: percent(max - min, top - bottom),
            class: [@bar, "min-h-1 rounded-md bg-error/50"]
          }

          %{segments: [segment], text: nil, top: nil}
      end)

    marks = for v <- bottom..top//40, do: {"#{v}", percent(v - bottom, top - bottom)}
    assigns = assign(assigns, bars: bars, marks: marks, any?: present != [])

    ~H"""
    <section id="health-period-heart" class={[card(), @class]}>
      <div class="flex items-baseline justify-between gap-2">
        <h2 class="font-bold">Frequência cardíaca</h2>
        <span class="text-xs opacity-60">mínima e máxima do dia</span>
      </div>
      <p :if={!@any?} class="py-4 text-center text-sm opacity-60">Sem leituras no período.</p>
      <.plot
        :if={@any?}
        id="health-plot-heart"
        view={@view}
        columns={@columns}
        weekly?={@weekly?}
        bars={@bars}
        marks={@marks}
      />
    </section>
    """
  end

  attr :id, :string, required: true
  attr :view, :atom, required: true
  attr :columns, :list, required: true
  attr :weekly?, :boolean, required: true
  attr :bars, :list, required: true, doc: "por coluna, `%{segments, text, top}` ou `nil`"
  attr :marks, :list, required: true, doc: "`{rótulo, altura em %}` das linhas"
  attr :height, :string, default: "h-32"

  defp plot(assigns) do
    count = length(assigns.columns)

    columns =
      assigns.columns
      |> Enum.zip(assigns.bars)
      |> Enum.with_index(fn {%{dates: [date | _]}, bar}, i ->
        %{
          date: date,
          bar: bar,
          axis: axis(date, i, count, assigns.weekly?),
          title: title(date, bar, assigns.weekly?)
        }
      end)

    assigns = assign(assigns, items: columns, labelled?: count <= @labelled)

    ~H"""
    <div id={@id} class="pt-4">
      <div class={["relative", @height]}>
        <%= for {label, at} <- @marks do %>
          <span class="absolute left-0 right-8 h-px bg-base-300" style={"bottom: #{at}%"}></span>
          <span
            class="absolute right-0 translate-y-1/2 text-[10px] tabular-nums opacity-60"
            style={"bottom: #{at}%"}
          >
            {label}
          </span>
        <% end %>
        <div class="absolute inset-y-0 left-0 right-8 flex gap-0.5">
          <%= for item <- @items do %>
            <.link
              :if={!@weekly?}
              id={"#{@id}-#{item.date}"}
              patch={day_path(@view, item.date)}
              title={item.title}
              aria-label={item.title}
              class="relative min-w-0 flex-1 rounded-md transition hover:bg-base-300/60"
            >
              <.column bar={item.bar} labelled?={@labelled?} />
            </.link>
            <div :if={@weekly?} title={item.title} class="relative min-w-0 flex-1">
              <.column bar={item.bar} labelled?={@labelled?} />
            </div>
          <% end %>
        </div>
      </div>
      <div class="mr-8 flex gap-0.5 pt-1 text-center text-[11px] leading-tight opacity-60">
        <span :for={item <- @items} class="flex min-w-0 flex-1 justify-center whitespace-nowrap">
          <span>
            <span :for={line <- item.axis} class="block">{line}</span>
          </span>
        </span>
      </div>
    </div>
    """
  end

  attr :bar, :map, default: nil
  attr :labelled?, :boolean, required: true

  defp column(assigns) do
    ~H"""
    <%= if @bar do %>
      <span
        :for={segment <- @bar.segments}
        data-stage={segment[:stage]}
        class={["absolute left-1/2 -translate-x-1/2", segment.class]}
        style={"bottom: #{segment.bottom}%" <> if(segment.height, do: "; height: #{segment.height}%", else: "")}
      ></span>
      <span
        :if={@labelled? && @bar.text}
        class="absolute left-1/2 -translate-x-1/2 whitespace-nowrap text-[11px] font-bold tabular-nums"
        style={"bottom: #{@bar.top}%"}
      >
        {@bar.text}
      </span>
    <% end %>
    """
  end

  # Com muitas colunas, só a primeira, a do meio e a última levam rótulo.
  defp axis(date, _index, count, false) when count <= @labelled,
    do: [weekday(date), date.day]

  defp axis(date, index, count, _weekly?) do
    if count <= @labelled or index in [0, div(count, 2), count - 1],
      do: [Data.day_month(date)],
      else: []
  end

  defp title(date, bar, weekly?) do
    prefix = if weekly?, do: "Semana de ", else: ""
    value = bar && bar.text
    prefix <> Data.day_month(date) <> if(value, do: ": #{value}", else: "")
  end

  attr :label, :string, required: true
  attr :value, :string, default: nil
  attr :change, :map, default: nil
  attr :class, :string, default: nil

  defp figure(assigns) do
    ~H"""
    <div class={@class}>
      <p class="text-xs opacity-60">{@label}</p>
      <p class="whitespace-nowrap text-2xl font-bold tabular-nums">{@value || "—"}</p>
      <p><.delta change={@change} /></p>
    </div>
    """
  end

  attr :label, :string, required: true
  attr :score, :float, default: nil
  attr :change, :map, default: nil
  attr :class, :string, default: "text-right"

  defp score_figure(assigns) do
    ~H"""
    <div class={@class}>
      <p class="text-xs opacity-60">{@label}</p>
      <p class="text-2xl font-bold tabular-nums">{if @score, do: whole(@score), else: "—"}</p>
      <p>
        <.delta change={@change} />
        <span :if={@score} class={["text-xs font-bold", grade_text(round(@score))]}>
          {elem(grade(round(@score)), 0)}
        </span>
      </p>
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

  defp compare(stats, previous, key, count, better, format) do
    if previous && previous[count] >= @min_previous,
      do: change(stats[key], previous[key], better, format)
  end

  defp compare_stage(stats, previous, stage, better) do
    if previous && previous.nights >= @min_previous && previous.stages,
      do: change(stats.stages[stage], previous.stages[stage], better, &short_duration/1)
  end

  defp percent(value, total), do: Float.round(value / total * 100, 2)
end
