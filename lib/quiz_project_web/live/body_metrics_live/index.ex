defmodule QuizProjectWeb.BodyMetricsLive.Index do
  @moduledoc """
  Aba Saúde: massas e peso, indicadores e histórico das medições, num intervalo escolhido.
  """
  use QuizProjectWeb, :live_view

  alias QuizProject.BodyMetrics
  alias QuizProject.BodyMetrics.Series
  alias QuizProject.Priorities.Clock

  import QuizProjectWeb.BodyMetricsLive.Charts
  import QuizProjectWeb.BodyMetricsLive.ImportModal

  @presets [
    {"7", "7 dias"},
    {"30", "30 dias"},
    {"90", "90 dias"},
    {"all", "Tudo"},
    {"custom", "Personalizado"}
  ]

  # Sem o peso, que é o total, as três somam 100%.
  @lines [
    {:fat_mass, "Massa gorda", "var(--bm-fat)", nil},
    {:muscle_mass, "Massa muscular", "var(--bm-muscle)", nil},
    {:bone, "Massa óssea", "var(--bm-bone)", "6 4"},
    {:weight, "Peso", "var(--bm-weight)", "2 4"}
  ]

  # {campo, nome, unidade, casas decimais}
  @cards [
    {:bmr, "TMB", "kcal", 0},
    {:metabolic_age, "Idade metabólica", "anos", 0},
    {:visceral_fat, "Gordura visceral", "", 0},
    {:bmi, "IMC", "", 1},
    {:subcutaneous_fat, "Gordura subcutânea", "%", 1},
    {:water, "Água corporal", "%", 1},
    {:protein, "Proteína", "%", 1}
  ]

  # A balança só registra inteiros: a média mostraria valores que não existem.
  @whole_numbers [:visceral_fat, :metabolic_age]

  @details [
    {:fat_mass, "Massa gorda", "kg", 2},
    {:muscle_mass, "Massa muscular", "kg", 2},
    {:bone, "Massa óssea", "kg", 1},
    {:body_fat, "Gordura corporal", "%", 1},
    {:visceral_fat, "Gordura visceral", "", 0},
    {:subcutaneous_fat, "Gordura subcutânea", "%", 1},
    {:subcutaneous_mass, "Gordura subcutânea", "kg", 2},
    {:muscle, "Taxa muscular", "%", 1},
    {:protein, "Proteína", "%", 1},
    {:water, "Água corporal", "%", 1},
    {:bmr, "TMB", "kcal", 0},
    {:metabolic_age, "Idade metabólica", "anos", 0},
    {:weight, "Peso", "kg", 1},
    {:bmi, "IMC", "", 1}
  ]

  @history_size 4

  @impl true
  def mount(_params, _session, socket) do
    today = Clock.today()

    {:ok,
     socket
     |> assign(
       page_title: "Saúde",
       preset: "all",
       from: Date.add(today, -55),
       to: today,
       average?: true,
       unit: "kg",
       view: "lines",
       hidden: MapSet.new(),
       cursor: nil,
       open_id: nil,
       all_history?: false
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
  def handle_event("preset", %{"id" => id}, socket),
    do: {:noreply, socket |> assign(preset: id, cursor: nil) |> refresh()}

  def handle_event("range", %{"from" => from, "to" => to}, socket) do
    {:noreply,
     socket
     |> assign(
       from: parse_date(from, socket.assigns.from),
       to: parse_date(to, socket.assigns.to),
       cursor: nil
     )
     |> refresh()}
  end

  def handle_event("toggle_average", _params, socket),
    do: {:noreply, socket |> assign(average?: !socket.assigns.average?) |> refresh()}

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

  def handle_event("cursor", %{"index" => index}, socket),
    do: {:noreply, socket |> assign(cursor: String.to_integer(index)) |> refresh()}

  def handle_event("pick", %{"x" => x}, %{assigns: %{visible: [_ | _]}} = socket) do
    %{visible: visible, axis: layout} = socket.assigns

    {_m, index} =
      visible |> Enum.with_index() |> Enum.min_by(fn {m, _} -> abs(Series.x(layout, m) - x) end)

    {:noreply, socket |> assign(cursor: index) |> refresh()}
  end

  def handle_event("pick", _params, socket), do: {:noreply, socket}

  def handle_event("toggle_entry", %{"id" => id}, socket) do
    previous = socket.assigns.open_id
    socket = assign(socket, open_id: if(previous != id, do: id))

    # Itens de stream só redesenham quando reinseridos.
    changed = Enum.filter(socket.assigns.visible, &(&1.id in [previous, id]))
    {:noreply, Enum.reduce(changed, socket, &stream_insert(&2, :history, &1))}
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
         |> assign(cursor: nil)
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

  defp parse_date(text, fallback) do
    case Date.from_iso8601(text) do
      {:ok, date} -> date
      _ -> fallback
    end
  end

  defp load(socket) do
    measurements = BodyMetrics.list_measurements(socket.assigns.current_user)
    socket |> assign(measurements: measurements) |> refresh()
  end

  # Recalcula tudo o que depende do intervalo e dos controles.
  defp refresh(socket) do
    %{measurements: all, cursor: cursor} = a = socket.assigns
    visible = Enum.filter(all, &in_range?(local_date(&1), a))
    layout = Series.layout(visible)
    last_index = max(length(visible) - 1, 0)
    index = min(cursor || last_index, last_index)
    row = Enum.at(visible, index)

    socket
    |> assign(
      visible: visible,
      axis: layout,
      index: index,
      row: row,
      cursor_x: row && Series.x(layout, row),
      x_labels: x_labels(visible),
      masses: masses(visible, all, layout, row, a),
      cards: cards(visible, all, layout, row, a.average?)
    )
    |> stream_history()
  end

  # O mais recente primeiro; só os últimos, até pedirem todos.
  defp stream_history(%{assigns: %{visible: visible, all_history?: all?}} = socket) do
    entries = Enum.reverse(visible)
    entries = if all?, do: entries, else: Enum.take(entries, @history_size)
    stream(socket, :history, entries, reset: true)
  end

  defp in_range?(date, %{preset: "all"}), do: date != nil

  defp in_range?(date, %{preset: "custom", from: from, to: to}),
    do: Date.compare(date, from) != :lt and Date.compare(date, to) != :gt

  defp in_range?(date, %{preset: days}),
    do: Date.diff(Clock.today(), date) < String.to_integer(days)

  defp masses(visible, all, layout, row, %{hidden: hidden, unit: unit, view: view} = a) do
    # O peso é o total: não entra na pilha, e em % seria sempre 100.
    available =
      if unit == "pct" or view == "stacked",
        do: Enum.reject(@lines, &match?({:weight, _, _, _}, &1)),
        else: @lines

    shown = Enum.reject(available, fn {key, _, _, _} -> Atom.to_string(key) in hidden end)

    items =
      Enum.map(available, fn {key, name, color, _} ->
        id = Atom.to_string(key)
        value = row && mass(row, key, unit)
        %{id: id, name: name, color: color, on?: id not in hidden, value: value}
      end)

    drawing =
      if view == "stacked",
        do: stacked(shown, visible, all, layout, unit, a.average?),
        else: lines(shown, visible, all, layout, unit, a.average?)

    Map.put(drawing, :items, items)
  end

  defp mass(m, key, "kg"), do: Series.value(m, key)

  defp mass(m, key, "pct") do
    case Series.value(m, key) do
      nil -> nil
      kg -> kg / m.weight * 100
    end
  end

  defp lines(shown, visible, all, layout, unit, average?) do
    series =
      Enum.map(shown, fn {key, _, color, dash} ->
        {Series.points(visible, all, &mass(&1, key, unit), average?), color, dash}
      end)

    scale = Series.scale(for({points, _, _} <- series, {_, v} <- points, do: v), 7, 0.1)

    paths =
      Enum.map(series, fn {points, color, dash} ->
        %{
          path: Series.line_path(points, layout, scale),
          dots: Series.dots_path(points, layout, scale),
          color: color,
          dash: dash
        }
      end)

    bridges =
      Enum.map_join(series, fn {points, _, _} -> Series.bridge_path(points, layout, scale) end)

    %{scale: scale, lines: paths, areas: [], bridges: bridges}
  end

  # Só entram as medições com todas as camadas visíveis.
  defp stacked(shown, visible, all, layout, unit, average?) do
    complete? = fn m -> Enum.all?(shown, fn {key, _, _, _} -> Series.value(m, key) end) end
    full = Enum.filter(all, complete?)
    measured = if shown == [], do: [], else: Enum.filter(visible, complete?)

    values =
      Enum.map(shown, fn {key, _, _, _} ->
        measured
        |> Series.points(full, &mass(&1, key, unit), average?)
        |> Enum.map(&elem(&1, 1))
      end)

    stacks = Enum.zip(measured, Enum.zip_with(values, & &1))
    top = stacks |> Enum.map(fn {_, v} -> Enum.sum(v) end) |> Enum.max(fn -> 100 end)
    max = if unit == "kg", do: ceil((top - 0.5) / 10) * 10, else: 100
    step = if unit == "kg", do: 10, else: 20
    scale = %{low: 0, high: max, marks: Enum.to_list(0..max//step)}

    areas =
      stacks
      |> Series.area_paths(layout, scale)
      |> Enum.zip_with(shown, fn path, {_, _, color, _} -> %{path: path, color: color} end)

    %{
      scale: scale,
      lines: [],
      areas: areas,
      bridges: Series.area_bridge_path(stacks, layout, scale)
    }
  end

  defp cards(visible, all, layout, row, average?) do
    Enum.map(@cards, fn {key, name, unit, decimals} ->
      raw = for m <- visible, v = Series.value(m, key), v != nil, do: v
      scale = Series.scale(raw, 3, if(decimals == 0, do: 1, else: 0.1))
      smooth? = average? and key not in @whole_numbers
      points = Series.points(visible, all, &Series.value(&1, key), smooth?)

      %{
        key: key,
        name: name,
        value: format(row && Series.value(row, key), unit, decimals),
        note: row && key == :subcutaneous_fat && subcutaneous_note(row),
        delta: delta(raw, unit, decimals),
        scale: scale,
        path: Series.line_path(points, layout, scale),
        bridges: Series.bridge_path(points, layout, scale),
        dots: Series.dots_path(points, layout, scale)
      }
    end)
  end

  defp subcutaneous_note(row) do
    case Series.value(row, :subcutaneous_mass) do
      nil ->
        nil

      kg ->
        format(kg, "kg", 2) <>
          if(Series.estimated_subcutaneous?(row), do: " · estimado", else: "")
    end
  end

  defp delta([first, _ | _] = values, unit, decimals) do
    diff = List.last(values) - first

    sign =
      cond do
        diff > 0 -> "+"
        diff < 0 -> "−"
        true -> "±"
      end

    unit = if unit == "%", do: "p.p.", else: unit
    "#{sign}#{format(abs(diff), unit, decimals)} no intervalo"
  end

  defp delta(_values, _unit, _decimals), do: nil

  defp format(nil, _unit, _decimals), do: "—"

  defp format(value, unit, decimals) do
    text =
      (value / 1)
      |> :erlang.float_to_binary(decimals: decimals)
      |> String.replace(".", ",")

    if unit == "", do: text, else: "#{text} #{unit}"
  end

  defp local(m), do: DateTime.add(m.measured_at, -3, :hour)
  defp local_date(m), do: m |> local() |> DateTime.to_date()
  defp day_month(m), do: Calendar.strftime(local(m), "%d/%m")
  defp date_time(m), do: Calendar.strftime(local(m), "%d/%m/%Y %H:%M")

  defp x_labels([]), do: []
  defp x_labels(visible), do: [day_month(hd(visible)), day_month(List.last(visible))]

  defp range_label(visible) do
    case length(visible) do
      0 -> "Nenhuma medição no intervalo"
      1 -> "1 medição"
      n -> "#{n} medições"
    end
  end

  defp pill(active?) do
    [
      "min-h-11 rounded-full border px-4 text-sm font-semibold transition",
      if(active?,
        do: "border-primary bg-primary text-primary-content",
        else: "border-base-300 bg-base-100 hover:border-primary"
      )
    ]
  end

  attr :id, :string, required: true
  attr :index, :integer, required: true
  attr :visible, :list, required: true
  attr :row, :map, required: true

  defp slider(assigns) do
    ~H"""
    <form id={@id} phx-change="cursor" class="space-y-1">
      <span class="text-sm font-semibold">Valores em {date_time(@row)}</span>
      <input
        type="range"
        name="index"
        min="0"
        max={length(@visible) - 1}
        value={@index}
        aria-label="Data lida nos gráficos"
        class="h-8 w-full accent-primary"
      />
    </form>
    """
  end

  @impl true
  def render(assigns) do
    assigns =
      assign(assigns,
        presets: @presets,
        details: @details,
        history_size: @history_size
      )

    ~H"""
    <Layouts.app
      flash={@flash}
      current_user={@current_user}
      loose_captures_count={@loose_captures_count}
      active_nav={:body_metrics}
    >
      <div class="body-metrics mx-auto max-w-6xl space-y-4">
        <div class="flex flex-wrap items-end justify-between gap-3">
          <div>
            <h1 class="text-2xl font-bold tracking-tight">Saúde</h1>
            <p :if={@measurements != []} class="opacity-60">
              Última medição em {day_month(List.last(@measurements))}
            </p>
          </div>
          <button
            type="button"
            id="body-metrics-import-open"
            phx-click="open_import"
            class="min-h-11 rounded-full bg-primary px-5 text-sm font-semibold text-primary-content transition hover:brightness-110"
          >
            Importar medições
          </button>
        </div>

        <div
          :if={@measurements == []}
          id="body-metrics-empty"
          class="rounded-2xl border border-dashed border-base-300 p-10 text-center"
        >
          Nenhuma medição ainda. Importe um CSV para começar.
        </div>

        <%= if @measurements != [] do %>
          <div class="space-y-2">
            <div role="group" aria-label="Intervalo" class="flex flex-wrap gap-1.5">
              <button
                :for={{id, label} <- @presets}
                type="button"
                id={"body-metrics-preset-#{id}"}
                phx-click="preset"
                phx-value-id={id}
                aria-pressed={to_string(@preset == id)}
                class={pill(@preset == id)}
              >
                {label}
              </button>
            </div>
            <form
              :if={@preset == "custom"}
              id="body-metrics-range"
              phx-change="range"
              class="flex flex-wrap gap-2"
            >
              <.input type="date" name="from" value={@from} label="De" />
              <.input type="date" name="to" value={@to} label="até" />
            </form>
            <p class="text-xs opacity-60">{range_label(@visible)}</p>
            <.input
              type="checkbox"
              id="body-metrics-average"
              name="average"
              label="Média de 7 dias"
              checked={@average?}
              phx-click="toggle_average"
            />
          </div>
        <% end %>

        <%= if @visible != [] do %>
          <section class="space-y-3 rounded-2xl border border-base-300 bg-base-100 p-4">
            <div class="flex flex-wrap items-center justify-between gap-2">
              <h2 class="font-semibold">Massas e peso</h2>
              <div class="flex flex-wrap gap-3">
                <div role="group" aria-label="Visualização" class="flex gap-1.5">
                  <button
                    :for={{id, label} <- [{"lines", "Linhas"}, {"stacked", "Composição"}]}
                    type="button"
                    id={"body-metrics-view-#{id}"}
                    phx-click="view"
                    phx-value-id={id}
                    aria-pressed={to_string(@view == id)}
                    class={pill(@view == id)}
                  >
                    {label}
                  </button>
                </div>
                <div role="group" aria-label="Unidade" class="flex gap-1.5">
                  <button
                    :for={{id, label} <- [{"kg", "kg"}, {"pct", "%"}]}
                    type="button"
                    id={"body-metrics-unit-#{id}"}
                    phx-click="unit"
                    phx-value-id={id}
                    aria-pressed={to_string(@unit == id)}
                    class={pill(@unit == id)}
                  >
                    {label}
                  </button>
                </div>
              </div>
            </div>
            <div role="group" aria-label="Séries do gráfico" class="flex flex-wrap gap-1.5">
              <button
                :for={item <- @masses.items}
                type="button"
                id={"body-metrics-line-#{item.id}"}
                phx-click="toggle_line"
                phx-value-id={item.id}
                aria-pressed={to_string(item.on?)}
                class="flex min-h-11 items-center gap-2 rounded-full border px-3 transition hover:brightness-95"
                style={"border-color: #{if item.on?, do: item.color, else: "var(--color-base-300)"}"}
              >
                <span
                  class="size-3 flex-none rounded-sm border-2"
                  style={"border-color: #{item.color}; background: #{if item.on?, do: item.color, else: "transparent"}"}
                ></span>
                <span class="text-xs opacity-60">{item.name}</span>
                <span class="text-sm font-bold tabular-nums">
                  {if @unit == "kg",
                    do: format(item.value, "kg", 2),
                    else: format(item.value, "%", 1)}
                </span>
              </button>
            </div>
            <.chart
              id="body-metrics-masses-chart"
              label="Massas e peso ao longo do tempo"
              height="h-[23.4rem]"
              scale={@masses.scale}
              cursor={@cursor_x}
              x_labels={@x_labels}
              pickable
            >
              <path
                :for={area <- @masses.areas}
                d={area.path}
                data-series="area"
                style={"fill: #{area.color}"}
                fill-opacity="0.8"
                class="stroke-base-100"
                vector-effect="non-scaling-stroke"
              />
              <path
                :for={line <- @masses.lines}
                d={line.path}
                data-series="line"
                fill="none"
                style={"stroke: #{line.color}"}
                stroke-width="2.2"
                stroke-dasharray={line.dash}
                stroke-linecap="round"
                stroke-linejoin="round"
                vector-effect="non-scaling-stroke"
              />
              <path
                :for={line <- @masses.lines}
                d={line.dots}
                fill="none"
                style={"stroke: #{line.color}"}
                stroke-width="4"
                stroke-linecap="round"
                vector-effect="non-scaling-stroke"
              />
              <path
                d={@masses.bridges}
                data-series="bridge"
                fill="none"
                class="stroke-base-content/25"
                stroke-width="1.5"
                vector-effect="non-scaling-stroke"
              />
            </.chart>
            <p
              :if={@axis.holes != []}
              id="body-metrics-legend-gap"
              class="flex items-center gap-2 text-xs opacity-60"
            >
              <span class="h-px w-4 bg-base-content/40"></span> (sem dados)
            </p>
            <.slider id="body-metrics-slider-masses" index={@index} visible={@visible} row={@row} />
          </section>

          <div class="grid grid-cols-2 gap-2 md:grid-cols-3 md:gap-3 lg:grid-cols-4">
            <section
              :for={card <- @cards}
              id={"body-metrics-card-#{card.key}"}
              class="min-w-0 rounded-2xl border border-base-300 bg-base-100 p-3"
            >
              <h2 class="text-xs font-semibold opacity-60">{card.name}</h2>
              <p class="text-2xl font-bold tabular-nums">{card.value}</p>
              <p :if={card.note} class="text-sm font-semibold tabular-nums">{card.note}</p>
              <p class="min-h-4 text-[11px] opacity-60">{card.delta}</p>
              <.chart
                id={"body-metrics-chart-#{card.key}"}
                label={card.name}
                scale={card.scale}
                height="h-28"
                x_labels={@x_labels}
              >
                <path
                  d={card.path}
                  fill="none"
                  class="stroke-primary"
                  stroke-width="2"
                  stroke-linecap="round"
                  vector-effect="non-scaling-stroke"
                />
                <path
                  d={card.dots}
                  fill="none"
                  class="stroke-primary"
                  stroke-width="3"
                  stroke-linecap="round"
                  vector-effect="non-scaling-stroke"
                />
                <path
                  d={card.bridges}
                  fill="none"
                  class="stroke-base-content/25"
                  stroke-width="1.5"
                  vector-effect="non-scaling-stroke"
                />
              </.chart>
            </section>
          </div>

          <section
            id="body-metrics-history"
            class="overflow-hidden rounded-2xl border border-base-300 bg-base-100"
          >
            <h2 class="px-4 py-3 font-semibold">Histórico</h2>
            <div id="body-metrics-history-entries" phx-update="stream">
              <div :for={{dom_id, m} <- @streams.history} id={dom_id} class="border-t border-base-300">
                <button
                  type="button"
                  phx-click="toggle_entry"
                  phx-value-id={m.id}
                  aria-expanded={to_string(@open_id == m.id)}
                  class="flex min-h-11 w-full items-center justify-between gap-3 px-4 text-sm transition hover:bg-base-200"
                >
                  <span class="opacity-60">{date_time(m)}</span>
                  <span class="font-semibold">Ver medição</span>
                </button>
                <dl
                  :if={@open_id == m.id}
                  class="grid grid-cols-[repeat(auto-fill,minmax(10rem,1fr))] gap-x-4 gap-y-1.5 px-4 pb-3 text-xs"
                >
                  <div
                    :for={{key, name, unit, decimals} <- @details}
                    class="flex justify-between gap-2"
                  >
                    <dt class="opacity-60">{name}</dt>
                    <dd class="tabular-nums">{format(Series.value(m, key), unit, decimals)}</dd>
                  </div>
                </dl>
              </div>
            </div>
            <button
              :if={length(@visible) > @history_size}
              type="button"
              id="body-metrics-history-toggle"
              phx-click="toggle_history"
              class="min-h-11 w-full border-t border-base-300 text-sm font-semibold text-primary transition hover:bg-base-200"
            >
              {if @all_history?, do: "Mostrar menos", else: "Ver todas (#{length(@visible)})"}
            </button>
          </section>
        <% end %>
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
end
