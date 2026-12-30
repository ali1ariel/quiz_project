defmodule QuizProjectWeb.BodyMetricsLive.Day do
  @moduledoc """
  Telas do relógio na aba Saúde: resumo, sono e atividade, de um dia ou de um
  período.
  """
  use QuizProjectWeb, :live_view

  alias QuizProject.BodyMetrics
  alias QuizProject.BodyMetrics.Day
  alias QuizProject.BodyMetrics.DayStats
  alias QuizProject.Priorities.Clock
  alias QuizProjectWeb.BodyMetricsLive.Data
  alias QuizProjectWeb.BodyMetricsLive.Period

  import QuizProjectWeb.BodyMetricsLive.Components, only: [page_header: 1]
  import QuizProjectWeb.BodyMetricsLive.DayComponents
  import QuizProjectWeb.BodyMetricsLive.PeriodComponents
  import QuizProjectWeb.BodyMetricsLive.Tabs

  @indexed_types ~w(sleep energy_score skin_temperature exercise)
  @sections ~w(energy signals activity)
  @stages ~w(awake rem light deep)
  @presets ~w(7 30 90 all)
  # Acima disso, cada barra vira a média de uma semana.
  @daily_limit 31

  @impl true
  def mount(_params, _session, socket) do
    user = socket.assigns.current_user

    records =
      Enum.flat_map(@indexed_types, fn type ->
        user |> BodyMetrics.list_health_records(type: type) |> elem(0)
      end)

    index = Day.index(records)

    {:ok,
     assign(socket,
       page_title: "Saúde",
       index: index,
       measurements: BodyMetrics.list_measurements(user),
       recorded: Day.recorded_days(index),
       open_sections: MapSet.new(),
       stage: nil,
       month: nil,
       picker: nil
     )}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    today = Clock.today()
    socket = assign(socket, today: today, month: nil, stage: nil, picker: nil)

    case Period.from_params(params, today) do
      nil ->
        date = parse_date(params["date"], latest_day(socket.assigns.recorded, today))
        # Só o dia escolhido vai para as outras abas; o padrão é de cada uma.
        query =
          if params["date"] == Date.to_iso8601(date),
            do: [date: params["date"]],
            else: [period: "1"]

        socket = assign(socket, preset: "1", date: date, query: query)
        {:noreply, socket |> load_day() |> assign_period_measurements()}

      {preset, from, to, query} ->
        socket = assign(socket, preset: preset, from: from, to: to, query: query, date: today)
        {:noreply, socket |> load_period() |> assign_period_measurements()}
    end
  end

  @impl true
  def handle_event("preset", %{"id" => "1"}, %{assigns: %{preset: "1"}} = socket),
    do: {:noreply, assign(socket, picker: nil)}

  def handle_event("preset", %{"id" => "1"}, socket),
    do: {:noreply, push_patch(socket, to: day_path(socket.assigns.live_action))}

  def handle_event("preset", %{"id" => "custom"}, socket),
    do: {:noreply, assign(socket, picker: Period.new_picker(picker_source(socket.assigns)))}

  def handle_event("preset", %{"id" => id}, socket) when id in @presets,
    do: {:noreply, push_patch(socket, to: period_path(socket.assigns.live_action, period: id))}

  def handle_event(
        "picker_month",
        %{"step" => step},
        %{assigns: %{picker: %{} = picker}} = socket
      )
      when step in ~w(-1 1) do
    month = Date.shift(picker.month, month: String.to_integer(step))
    {:noreply, assign(socket, picker: %{picker | month: month})}
  end

  def handle_event("picker_day", %{"date" => date}, %{assigns: %{picker: %{} = picker}} = socket) do
    case Date.from_iso8601(date) do
      {:ok, day} -> {:noreply, assign(socket, picker: Period.pick_day(picker, day))}
      _ -> {:noreply, socket}
    end
  end

  def handle_event(
        "picker_apply",
        _params,
        %{assigns: %{picker: %{from: from} = picker}} = socket
      )
      when not is_nil(from),
      do: {:noreply, patch_range(socket, from, picker.to || from)}

  def handle_event("picker_cancel", _params, socket), do: {:noreply, assign(socket, picker: nil)}

  def handle_event("range", %{"from" => from, "to" => to}, socket) do
    case {Date.from_iso8601(from), Date.from_iso8601(to)} do
      {{:ok, from}, {:ok, to}} -> {:noreply, patch_range(socket, from, to)}
      _ -> {:noreply, socket}
    end
  end

  def handle_event("toggle_section", %{"id" => id}, socket) when id in @sections do
    open = socket.assigns.open_sections
    open = if id in open, do: MapSet.delete(open, id), else: MapSet.put(open, id)

    {:noreply, assign(socket, open_sections: open)}
  end

  def handle_event("stage", %{"id" => id}, socket) when id in @stages do
    stage = if socket.assigns.stage != id, do: id
    {:noreply, assign(socket, stage: stage)}
  end

  def handle_event("toggle_calendar", _params, socket) do
    month = if !socket.assigns.month, do: Date.beginning_of_month(socket.assigns.date)
    {:noreply, assign(socket, month: month)}
  end

  def handle_event("month", %{"step" => step}, %{assigns: %{month: %Date{} = month}} = socket)
      when step in ~w(-1 1) do
    {:noreply, assign(socket, month: Date.shift(month, month: String.to_integer(step)))}
  end

  # Sem data no endereço, ou com uma inválida, vale `default`.
  defp parse_date(text, default) do
    with text when is_binary(text) <- text,
         {:ok, date} <- Date.from_iso8601(text),
         false <- Date.after?(date, Clock.today()) do
      date
    else
      _ -> default
    end
  end

  defp latest_day(recorded, today) do
    recorded
    |> Enum.reject(&Date.after?(&1, today))
    |> Enum.max(Date, fn -> today end)
  end

  # O cabeçalho conta as medições do corpo no mesmo período das telas.
  defp assign_period_measurements(socket) do
    assigns = socket.assigns

    within =
      Enum.filter(assigns.measurements, fn measurement ->
        date = Data.local_date(measurement)

        case assigns.preset do
          "1" -> date == assigns.date
          "all" -> true
          _ -> not Date.before?(date, assigns.from) and not Date.after?(date, assigns.to)
        end
      end)

    range = if assigns.preset == "custom", do: Data.range_label(assigns.from, assigns.to)
    assign(socket, period_measurements: within, range: range)
  end

  defp picker_source(%{preset: "custom", from: from, to: to}),
    do: %{preset: "custom", from: from, to: to}

  defp picker_source(%{preset: preset}), do: %{preset: preset, from: nil, to: nil}

  defp patch_range(socket, from, to) do
    path = period_path(socket.assigns.live_action, Period.range_query(from, to))
    socket |> assign(picker: nil) |> push_patch(to: path)
  end

  defp load_period(socket) do
    %{index: index, recorded: recorded, preset: preset, to: to} = socket.assigns
    from = socket.assigns.from || Enum.min(recorded, Date, fn -> to end)
    dates = Enum.to_list(Date.range(from, to))
    length = length(dates)
    weekly? = preset in ~w(90 all) or length > @daily_limit

    previous =
      if preset != "all",
        do: Enum.to_list(Date.range(Date.add(from, -length), Date.add(from, -1)))

    records =
      socket.assigns.current_user
      |> BodyMetrics.list_health_records(type: "heart_rate", from: from, to: to)
      |> elem(0)

    assign(socket,
      from: from,
      dates: dates,
      weekly?: weekly?,
      buckets: buckets(index, dates, weekly?),
      stats: DayStats.averages(index, dates),
      previous: previous && DayStats.averages(index, previous),
      workouts: DayStats.workouts(index, dates),
      heart: Day.daily_heart_rate(records)
    )
  end

  # Por semana, só entram as que têm registro.
  defp buckets(_index, dates, false), do: Enum.map(dates, &[&1])

  defp buckets(index, dates, true) do
    dates
    |> Enum.chunk_by(&Date.beginning_of_week/1)
    |> Enum.filter(fn week -> Enum.any?(week, &DayStats.recorded?(index, &1)) end)
  end

  # Os batimentos são pesados demais para carregar todos: vêm só os do dia e os
  # da noite com que ele se compara.
  defp load_day(socket) do
    %{index: index, date: date} = socket.assigns
    previous = Day.previous_date(index.sleep, date)
    heart = heart_records(socket, date)
    previous_heart = if previous, do: heart_records(socket, previous), else: []
    night = index.sleep[date]

    assign(socket,
      night: night,
      previous_night: previous && index.sleep[previous].main,
      sleep_heart_rate: Day.sleep_heart_rate(night && night.main, heart),
      previous_sleep_heart_rate:
        Day.sleep_heart_rate(previous && index.sleep[previous].main, previous_heart),
      hourly: Day.hourly_heart_rate(heart, date)
    )
  end

  # A noite começa na véspera.
  defp heart_records(socket, date) do
    socket.assigns.current_user
    |> BodyMetrics.list_health_records(type: "heart_rate", from: Date.add(date, -1), to: date)
    |> elem(0)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_user={@current_user}
      loose_captures_count={@loose_captures_count}
      active_nav={:body_metrics}
    >
      <div id="health-day" class="body-metrics body-day mx-auto max-w-6xl space-y-4">
        <.page_header measurements={@period_measurements} day?={@preset == "1"} range={@range} />

        <div class="flex flex-col gap-3 md:flex-row md:flex-wrap md:items-center">
          <.tabs active={@live_action} query={@query} />
          <div class="md:ml-auto">
            <Period.period preset={@preset} picker={@picker} measured={@recorded} noun="registro" />
          </div>
        </div>

        <%= if @preset != "1" do %>
          <p :if={@weekly?} id="health-period-weekly" class="text-xs opacity-60">
            Cada barra é a média de uma semana.
          </p>
          <p
            :if={!Enum.any?(@dates, &DayStats.recorded?(@index, &1))}
            id="health-empty-period"
            class="rounded-3xl border border-dashed border-base-300 p-10 text-center opacity-60"
          >
            Nenhum registro no período.
          </p>
          <.period_view
            :if={Enum.any?(@dates, &DayStats.recorded?(@index, &1))}
            view={@live_action}
            index={@index}
            dates={@dates}
            buckets={@buckets}
            weekly?={@weekly?}
            stats={@stats}
            previous={@previous}
            workouts={@workouts}
            heart={@heart}
          />
        <% else %>
          <.day_nav
            view={@live_action}
            date={@date}
            today={@today}
            month={@month}
            recorded={@recorded}
            dots={sleep_dots(@index.sleep)}
          />

          <%= case @live_action do %>
            <% :summary -> %>
              <.summary
                index={@index}
                date={@date}
                today={@today}
                night={@night}
                previous_night={@previous_night}
                heart_rate={@sleep_heart_rate}
                previous_heart_rate={@previous_sleep_heart_rate}
                open={@open_sections}
                stage={@stage}
              />
            <% :sleep -> %>
              <.sleep_day
                index={@index}
                date={@date}
                night={@night}
                previous_night={@previous_night}
                heart_rate={@sleep_heart_rate}
                previous_heart_rate={@previous_sleep_heart_rate}
                stage={@stage}
              />
            <% :activity -> %>
              <.activity_day index={@index} date={@date} hourly={@hourly} />
          <% end %>
        <% end %>
      </div>
    </Layouts.app>
    """
  end
end
