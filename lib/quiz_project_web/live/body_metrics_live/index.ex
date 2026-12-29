defmodule QuizProjectWeb.BodyMetricsLive.Index do
  @moduledoc """
  Aba Saúde: massas e peso, indicadores e histórico das medições, num intervalo escolhido.
  """
  use QuizProjectWeb, :live_view

  alias QuizProject.BodyMetrics
  alias QuizProject.BodyMetrics.Series
  alias QuizProject.Priorities.Clock
  alias QuizProjectWeb.BodyMetricsLive.Data

  import QuizProjectWeb.BodyMetricsLive.Components
  import QuizProjectWeb.BodyMetricsLive.ImportModal
  import QuizProjectWeb.BodyMetricsLive.Period

  @history_size 4
  @sections ~w(masses body metabolism history)

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(
       page_title: "Saúde",
       preset: "all",
       from: nil,
       to: nil,
       picker: nil,
       average?: true,
       unit: "kg",
       view: "lines",
       hidden: MapSet.new(),
       pinned: nil,
       panel_open?: false,
       openscale_open?: false,
       open_sections: MapSet.new(["masses"]),
       all_history?: false,
       history_ids: MapSet.new(),
       marked_id: nil
     )
     |> reset_import(false)
     |> stream_configure(:history, dom_id: &"body-metrics-entry-#{&1.id}")
     |> allow_upload(:csv,
       accept: ~w(.csv),
       max_entries: 1,
       max_file_size: 2_000_000,
       auto_upload: true,
       progress: &handle_progress/3
     )
     |> load()}
  end

  @impl true
  def handle_event("preset", %{"id" => "custom"}, socket),
    do: {:noreply, assign(socket, picker: new_picker(socket.assigns))}

  def handle_event("preset", %{"id" => id}, socket) when id in ~w(7 30 90 all),
    do: {:noreply, socket |> assign(preset: id, picker: nil) |> reselect()}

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
      {:ok, day} -> {:noreply, assign(socket, picker: pick_day(picker, day))}
      _ -> {:noreply, socket}
    end
  end

  def handle_event(
        "picker_apply",
        _params,
        %{assigns: %{picker: %{from: from} = picker}} = socket
      )
      when not is_nil(from),
      do: {:noreply, apply_range(socket, from, picker.to || from)}

  def handle_event("picker_cancel", _params, socket), do: {:noreply, assign(socket, picker: nil)}

  def handle_event("range", %{"from" => from, "to" => to}, socket) do
    case {Date.from_iso8601(from), Date.from_iso8601(to)} do
      {{:ok, from}, {:ok, to}} -> {:noreply, apply_range(socket, from, to)}
      _ -> {:noreply, socket}
    end
  end

  def handle_event("average", %{"id" => id}, socket) when id in ~w(1 7),
    do: {:noreply, socket |> assign(average?: id == "7") |> refresh()}

  def handle_event("unit", %{"id" => unit}, socket) when unit in ~w(pct kg),
    do: {:noreply, socket |> assign(unit: unit) |> refresh()}

  def handle_event("view", %{"id" => view}, socket) when view in ~w(lines stacked),
    do: {:noreply, socket |> assign(view: view) |> refresh()}

  def handle_event("toggle_line", %{"id" => id}, socket) do
    hidden = socket.assigns.hidden

    hidden =
      if id in hidden, do: MapSet.delete(hidden, id), else: MapSet.put(hidden, id)

    {:noreply, socket |> assign(hidden: hidden) |> refresh()}
  end

  def handle_event("pick", %{"index" => index}, socket) when is_integer(index),
    do: {:noreply, pin(socket, Enum.at(socket.assigns.visible, index))}

  def handle_event("slide", %{"pos" => pos}, %{assigns: %{visible: [_ | _]}} = socket) do
    {x, _} = Integer.parse(pos)
    %{visible: visible, xs: xs} = socket.assigns
    {m, _} = visible |> Enum.zip(xs) |> Enum.min_by(fn {_, at} -> abs(at - x) end)

    {:noreply, pin(socket, m)}
  end

  def handle_event("see", %{"id" => id}, socket),
    do: {:noreply, pin(socket, Enum.find(socket.assigns.visible, &(&1.id == id)))}

  def handle_event("toggle_panel", _params, socket),
    do: {:noreply, assign(socket, panel_open?: !socket.assigns.panel_open?)}

  def handle_event("toggle_openscale", _params, socket),
    do: {:noreply, assign(socket, openscale_open?: !socket.assigns.openscale_open?)}

  def handle_event("toggle_section", %{"id" => id}, socket) when id in @sections do
    open = socket.assigns.open_sections
    open = if id in open, do: MapSet.delete(open, id), else: MapSet.put(open, id)

    {:noreply, assign(socket, open_sections: open)}
  end

  def handle_event("toggle_history", _params, socket) do
    socket = assign(socket, all_history?: !socket.assigns.all_history?)
    {:noreply, stream_history(socket)}
  end

  def handle_event("open_import", _params, socket), do: {:noreply, reset_import(socket, true)}

  def handle_event("close_import", _params, socket) do
    socket =
      Enum.reduce(socket.assigns.uploads.csv.entries, socket, &cancel_upload(&2, :csv, &1.ref))

    {:noreply, reset_import(socket, false)}
  end

  def handle_event("validate_import", _params, socket), do: {:noreply, socket}

  def handle_event("import", _params, %{assigns: %{preview: %{} = preview}} = socket) do
    case BodyMetrics.import_measurements(socket.assigns.current_user, preview) do
      {:ok, count} ->
        {:noreply,
         socket
         |> reset_import(false)
         |> assign(pinned: nil)
         |> load()
         |> put_flash(:info, imported_message(count))}

      {:error, _} ->
        {:noreply, assign(socket, import_error: "Não foi possível gravar as medições.")}
    end
  end

  def handle_event("import", _params, socket), do: {:noreply, socket}

  defp handle_progress(:csv, %{done?: true} = entry, socket) do
    content =
      consume_uploaded_entry(socket, entry, fn %{path: path} -> {:ok, File.read!(path)} end)

    socket = assign(socket, file_name: entry.client_name)

    case BodyMetrics.preview_import(socket.assigns.current_user, content) do
      {:ok, preview} -> {:noreply, assign(socket, preview: preview, import_error: nil)}
      {:error, message} -> {:noreply, assign(socket, preview: nil, import_error: message)}
    end
  end

  defp handle_progress(:csv, _entry, socket), do: {:noreply, socket}

  defp reset_import(socket, open?) do
    assign(socket, import_open?: open?, file_name: nil, preview: nil, import_error: nil)
  end

  defp imported_message(1), do: "1 medição importada."
  defp imported_message(count), do: "#{count} medições importadas."

  defp new_picker(%{preset: preset, from: from, to: to}) do
    {from, to} = if preset == "custom", do: {from, to}, else: {nil, nil}
    %{from: from, to: to, month: Date.beginning_of_month(to || Clock.today())}
  end

  # Primeiro clique abre o intervalo; o segundo fecha; o terceiro recomeça.
  defp pick_day(%{from: from, to: nil} = picker, day) when not is_nil(from) do
    if Date.before?(day, from),
      do: %{picker | from: day},
      else: %{picker | to: day}
  end

  defp pick_day(picker, day), do: %{picker | from: day, to: nil}

  defp apply_range(socket, from, to) do
    {from, to} = if Date.after?(from, to), do: {to, from}, else: {from, to}

    socket
    |> assign(preset: "custom", from: from, to: to, picker: nil)
    |> reselect()
  end

  # Mudou o intervalo: a data marcada volta para a mais recente.
  defp reselect(socket), do: socket |> assign(pinned: nil) |> refresh()

  defp load(socket) do
    measurements = BodyMetrics.list_measurements(socket.assigns.current_user)

    socket
    |> assign(measurements: measurements, measured: MapSet.new(measurements, &Data.local_date/1))
    |> refresh()
  end

  # Recalcula o que depende do intervalo e dos controles.
  defp refresh(socket) do
    %{measurements: all} = a = socket.assigns
    visible = Enum.filter(all, &in_range?(Data.local_date(&1), a))
    layout = Series.layout(visible)

    socket
    |> assign(
      visible: visible,
      axis: layout,
      xs: Enum.map(visible, &Float.round(Series.x(layout, &1) / 1, 1)),
      start: Data.start_values(visible),
      x_labels: x_labels(visible),
      masses: Data.masses(visible, all, layout, a),
      cards: Data.cards(visible, all, layout, a.average?)
    )
    |> select()
    |> stream_history()
  end

  # Recalcula o que depende só da data marcada.
  defp select(socket) do
    %{visible: visible, pinned: pinned, start: start, xs: xs} = socket.assigns
    last = length(visible) - 1
    index = Enum.find_index(visible, &(&1.id == pinned)) || last
    row = if index >= 0, do: Enum.at(visible, index)

    assign(socket,
      row: row,
      marked_id: row && row.id,
      selected: Data.selected(row, start, last > 0),
      slices: Data.slices(row),
      cursor_x: row && Enum.at(xs, index)
    )
  end

  defp pin(socket, nil), do: socket

  defp pin(socket, measurement) do
    previous = socket.assigns.marked_id
    socket = socket |> assign(pinned: measurement.id) |> select()

    # Itens de stream só redesenham quando reinseridos.
    socket.assigns.visible
    |> Enum.filter(&(&1.id in [previous, measurement.id] and &1.id in socket.assigns.history_ids))
    |> Enum.reduce(socket, &stream_insert(&2, :history, &1))
  end

  # O mais recente primeiro; só os últimos, até pedirem todos.
  defp stream_history(%{assigns: %{visible: visible, all_history?: all?}} = socket) do
    entries = Enum.reverse(visible)
    entries = if all?, do: entries, else: Enum.take(entries, @history_size)

    socket
    |> assign(history_ids: MapSet.new(entries, & &1.id))
    |> stream(:history, entries, reset: true)
  end

  defp in_range?(date, %{preset: "all"}), do: date != nil

  defp in_range?(date, %{preset: "custom", from: from, to: to}),
    do: not Date.before?(date, from) and not Date.after?(date, to)

  defp in_range?(date, %{preset: days}),
    do: Date.diff(Clock.today(), date) < String.to_integer(days)

  defp x_labels([]), do: []
  defp x_labels(visible), do: [Data.day_month(hd(visible)), Data.day_month(List.last(visible))]

  @impl true
  def render(assigns) do
    custom? = assigns.preset == "custom"

    assigns =
      assign(assigns,
        history_size: @history_size,
        count: length(assigns.visible),
        latest: List.last(assigns.visible),
        date: assigns.row && Data.date_time(assigns.row),
        since: match?([_, _ | _], assigns.visible) && Data.day_month(hd(assigns.visible)),
        range: custom? && Data.range_label(assigns.from, assigns.to),
        body_cards: Enum.map(Data.body_cards(), &assigns.cards[&1]),
        metabolism_cards: Enum.map(Data.metabolism_cards(), &assigns.cards[&1])
      )

    # `false` não serve como atributo ausente nos componentes.
    assigns = assign(assigns, since: assigns.since || nil, range: assigns.range || nil)

    ~H"""
    <Layouts.app
      flash={@flash}
      current_user={@current_user}
      loose_captures_count={@loose_captures_count}
      active_nav={:body_metrics}
    >
      <div class="body-metrics mx-auto max-w-6xl space-y-4">
        <header class="flex flex-wrap items-center justify-between gap-3">
          <div class="min-w-0 max-md:flex-1">
            <h1 class="text-2xl font-bold tracking-tight">Saúde</h1>
            <%= if @measurements != [] do %>
              <p :if={!@range && @latest} class="text-xs opacity-60 md:text-sm">
                <span class="hidden md:inline">Última medição em </span>{Data.date_time(@latest)} · {Data.count_label(
                  @count
                )}
              </p>
              <p :if={@range} class="hidden text-sm md:block">
                <span class="opacity-60">{Data.count_label(@count)} · </span>
                <.range_button id="body-metrics-range-desktop" range={@range} />
              </p>
            <% end %>
          </div>

          <div :if={@measurements != []} class="max-md:order-3 max-md:w-full md:ml-auto">
            <.period preset={@preset} picker={@picker} measured={@measured} />
          </div>

          <div :if={@measurements != []} class="flex gap-2">
            <button
              :if={@row}
              type="button"
              id="body-metrics-panel-open"
              phx-click="toggle_panel"
              aria-expanded={to_string(@panel_open?)}
              aria-label="Todas as medidas"
              title="Todas as medidas"
              class="flex size-11 items-center justify-center rounded-full border border-primary text-primary transition hover:bg-primary/10 aria-expanded:bg-primary aria-expanded:text-primary-content"
            >
              <.icon name="hero-list-bullet" class="size-5" />
            </button>
            <button
              type="button"
              id="body-metrics-import-open"
              phx-click="open_import"
              aria-label="Importar medições"
              title="Importar medições"
              class="flex size-11 items-center justify-center rounded-full bg-primary text-primary-content transition hover:brightness-110"
            >
              <.icon name="hero-arrow-up-tray" class="size-5" />
            </button>
          </div>
        </header>

        <.empty_state :if={@measurements == []} />

        <p
          :if={@measurements != [] and @visible == []}
          id="body-metrics-empty-range"
          class="rounded-2xl border border-dashed border-base-300 p-10 text-center opacity-60"
        >
          Nenhuma medição no intervalo.
        </p>

        <%= if @row do %>
          <div class={[
            "lg:grid lg:gap-4",
            @panel_open? && "lg:grid-cols-[minmax(0,1fr)_20rem]"
          ]}>
            <div class="min-w-0 space-y-4">
              <.tiles selected={@selected} since={@since} />
              <.summary_list selected={@selected} since={@since} count={@count} range={@range} />

              <p
                :if={@count == 1}
                id="body-metrics-single"
                class="rounded-2xl border border-dashed border-base-300 px-4 py-8 text-center opacity-60"
              >
                O gráfico aparece a partir da segunda medição.
              </p>

              <section
                :if={@count > 1}
                id="body-metrics-masses"
                class={[
                  "md:rounded-2xl md:border md:border-base-300 md:bg-base-200 md:p-4",
                  "masses" not in @open_sections &&
                    "max-md:rounded-2xl max-md:border max-md:border-base-300 max-md:bg-base-200"
                ]}
              >
                <.section_toggle
                  id="masses"
                  open={"masses" in @open_sections}
                  title="Massas e peso"
                  hint="Gordura, músculo, osso e peso"
                />
                <div class={["masses" not in @open_sections && "max-md:hidden"]}>
                  <.masses_chart
                    masses={@masses}
                    selected={@selected}
                    unit={@unit}
                    view={@view}
                    average?={@average?}
                    cursor_x={@cursor_x}
                    xs={@xs}
                    x_labels={@x_labels}
                    date={@date}
                    visible={@visible}
                    start={@start}
                    holes?={@axis.holes != []}
                  />
                </div>
              </section>
            </div>

            <.measures_panel
              :if={@panel_open?}
              selected={@selected}
              slices={@slices}
              date={@date}
              since={@since}
              range={@range}
            />
          </div>

          <section
            :for={
              {id, title, cards, grid, hint} <- [
                {"body", "Corpo", @body_cards, "md:grid-cols-2 lg:grid-cols-4",
                 "Água #{card_value(@cards, :water)} · Proteína #{card_value(@cards, :protein)}"},
                {"metabolism", "Metabolismo e índices", @metabolism_cards, "md:grid-cols-3",
                 "TMB #{card_value(@cards, :bmr)} · IMC #{card_value(@cards, :bmi)}"}
              ]
            }
            id={"body-metrics-group-#{id}"}
            class="max-md:rounded-2xl max-md:border max-md:border-base-300 max-md:bg-base-200"
          >
            <.section_toggle id={id} open={id in @open_sections} title={title} hint={hint} />
            <div class={["max-md:px-3 max-md:pb-3", id not in @open_sections && "max-md:hidden"]}>
              <div class="flex items-baseline justify-between gap-2 pb-2 md:pb-3">
                <h2 class="hidden text-sm font-semibold opacity-60 md:block">{title}</h2>
                <span :if={@count > 1} class="ml-auto text-xs tabular-nums opacity-60">
                  {Enum.join(@x_labels, " – ")}
                </span>
              </div>
              <.metric_cards cards={cards} charts?={@count > 1} class={grid} />
              <p :if={Enum.any?(cards, &estimated?/1)} class="pt-2 text-[11px] opacity-60">
                ≈ valor estimado
              </p>
            </div>
          </section>

          <section
            id="body-metrics-history"
            class="overflow-hidden rounded-2xl border border-base-300 bg-base-200"
          >
            <.section_toggle
              id="history"
              open={"history" in @open_sections}
              title="Histórico"
              hint={Data.count_label(@count)}
            />
            <h2 class="hidden px-4 py-3 font-bold md:block">Histórico</h2>
            <div class={["history" not in @open_sections && "max-md:hidden"]}>
              <.history
                entries={@streams.history}
                marked_id={@marked_id}
                total={@count}
                size={@history_size}
                all?={@all_history?}
              />
            </div>
          </section>
        <% end %>

        <.openscale_modal
          :if={@openscale_open?}
          url={url(~p"/api/v1/body-metrics/openscale")}
        />
      </div>

      <.import_modal
        :if={@import_open?}
        upload={@uploads.csv}
        file_name={@file_name}
        preview={@preview}
        error={@import_error}
      />
    </Layouts.app>
    """
  end

  defp card_value(cards, key), do: cards[key].value

  defp estimated?(%{note: "≈" <> _}), do: true
  defp estimated?(_card), do: false
end
