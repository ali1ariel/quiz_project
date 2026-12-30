defmodule QuizProjectWeb.BodyMetricsLive.Components do
  @moduledoc "Blocos da aba Saúde."
  use QuizProjectWeb, :html

  alias QuizProject.BodyMetrics.Series
  alias QuizProjectWeb.BodyMetricsLive.Data

  import QuizProjectWeb.BodyMetricsLive.Charts

  attr :id, :string, required: true, doc: "prefixo dos ids dos botões"
  attr :label, :string, required: true
  attr :event, :string, required: true
  attr :options, :list, required: true, doc: "`%{id, text}` ou `%{id, icon, title}`"
  attr :active, :string, required: true
  attr :stretch, :boolean, default: false, doc: "ocupa a largura toda no celular"

  def segmented(assigns) do
    ~H"""
    <div
      role="group"
      aria-label={@label}
      class={["bm-seg flex gap-0.5 rounded-xl bg-base-300 p-0.5", @stretch && "max-md:w-full"]}
    >
      <button
        :for={option <- @options}
        type="button"
        id={"#{@id}-#{option.id}"}
        phx-click={@event}
        phx-value-id={option.id}
        aria-pressed={to_string(@active == option.id)}
        aria-label={option[:title]}
        title={option[:title]}
        class="min-h-10 flex-1 whitespace-nowrap rounded-[10px] px-3 text-sm font-semibold transition aria-pressed:bg-base-200 aria-pressed:shadow-sm max-md:px-1 md:flex-none md:px-4"
      >
        <.icon :if={option[:icon]} name={option.icon} class="size-5 align-middle" />
        {option[:text]}
      </button>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :open, :boolean, required: true
  attr :title, :string, required: true
  attr :hint, :string, required: true

  @doc "Cabeçalho que abre e fecha uma seção; só existe no celular."
  def section_toggle(assigns) do
    ~H"""
    <button
      type="button"
      id={"body-metrics-section-#{@id}"}
      phx-click="toggle_section"
      phx-value-id={@id}
      aria-expanded={to_string(@open)}
      class={[
        "flex min-h-15 w-full items-center gap-3 py-2 text-left md:hidden",
        not (@id == "masses" and @open) && "px-4"
      ]}
    >
      <span class="min-w-0 flex-1">
        <span class="block font-bold">{@title}</span>
        <span class="block text-xs opacity-60">{@hint}</span>
      </span>
      <.icon
        name="hero-chevron-down"
        class={["size-5 opacity-60 transition", @open && "rotate-180"]}
      />
    </button>
    """
  end

  defp variation(%{value: value, start: start}, unit, decimals),
    do: Data.delta(value, start, unit, decimals)

  defp tone(selected, key, decimals),
    do: Data.tone(key, selected[key].value, selected[key].start, decimals)

  attr :selected, :map, required: true
  attr :since, :string, default: nil
  attr :dated?, :boolean, default: true, doc: "se a data de comparação aparece"

  @doc "Os quatro números principais: cartões no desktop."
  def tiles(assigns) do
    assigns = assign(assigns, summary: Data.summary())

    ~H"""
    <div id="body-metrics-tiles" class="hidden grid-cols-4 gap-3 md:grid">
      <section
        :for={{key, name, unit, decimals} <- @summary}
        class="min-w-0 rounded-2xl border border-base-300 bg-base-200 p-4"
      >
        <h2 class={["text-xs font-semibold", muted(tone(@selected, key, decimals))]}>{name}</h2>
        <p class="whitespace-nowrap text-3xl font-bold tabular-nums">
          {Data.format(@selected[key].value, unit, decimals)}
        </p>
        <p
          :if={@selected[key].start && @since}
          class={["text-xs font-semibold", toned(tone(@selected, key, decimals)) || "opacity-60"]}
        >
          {variation(@selected[key], unit, decimals)}
          <span :if={@dated?}>desde {@since}</span>
        </p>
      </section>
    </div>
    """
  end

  attr :selected, :map, required: true
  attr :since, :string, default: nil
  attr :dated?, :boolean, default: true, doc: "se a data de comparação aparece"
  attr :count, :integer, required: true
  attr :range, :string, default: nil

  @doc "Os quatro números principais em lista, no celular."
  def summary_list(assigns) do
    assigns = assign(assigns, summary: Data.summary())

    ~H"""
    <section id="body-metrics-summary" aria-label="Resumo" class="md:hidden">
      <p :if={@range} class="pb-1 text-sm">
        <span class="opacity-60">{Data.count_label(@count)} · </span>
        <.range_button id="body-metrics-range-mobile" range={@range} />
      </p>
      <p :if={!@range && @since && @dated?} class="pb-1 text-right text-xs opacity-60">
        variação desde {@since}
      </p>
      <div
        :for={{key, name, unit, decimals} <- @summary}
        class="flex items-baseline gap-2 border-t border-base-300 py-2"
      >
        <span class={["flex-1 text-sm", muted(tone(@selected, key, decimals))]}>{name}</span>
        <strong class="tabular-nums">{Data.format(@selected[key].value, unit, decimals)}</strong>
        <span class={[
          "w-19 text-right text-xs font-semibold tabular-nums",
          toned(tone(@selected, key, decimals)) || "opacity-60"
        ]}>
          {variation(@selected[key], unit, decimals)}
        </span>
      </div>
    </section>
    """
  end

  attr :measurements, :list, required: true, doc: "as medições do período"
  attr :day?, :boolean, required: true
  attr :range, :string, default: nil, doc: "intervalo escolhido, por extenso"

  @doc "Título e resumo das medições do período, iguais nas quatro abas de Saúde."
  def page_header(assigns) do
    assigns =
      assign(assigns,
        latest: List.last(assigns.measurements),
        count: length(assigns.measurements)
      )

    ~H"""
    <header id="health-header">
      <h1 class="text-2xl font-bold tracking-tight">Saúde</h1>
      <%!-- A linha fica mesmo vazia, para as abas não mudarem de altura. --%>
      <div class="min-h-4 md:min-h-5">
        <p :if={!@range && @latest} class="text-xs opacity-60 md:text-sm">
          <span class="hidden md:inline">
            {if @day?, do: "Medição em", else: "Última medição em"}
          </span>{Data.date_time(
            @latest
          )} · {Data.count_label(@count)}
        </p>
        <p :if={@range} class="hidden text-sm md:block">
          <span class="opacity-60">{Data.count_label(@count)} · </span>
          <.range_button id="body-metrics-range-desktop" range={@range} />
        </p>
      </div>
    </header>
    """
  end

  attr :id, :string, required: true
  attr :range, :string, required: true

  def range_button(assigns) do
    ~H"""
    <button
      type="button"
      id={@id}
      phx-click="preset"
      phx-value-id="custom"
      title="Alterar datas"
      class="font-bold transition hover:text-primary"
    >
      {@range}
    </button>
    """
  end

  attr :selected, :map, required: true
  attr :slices, :list, required: true
  attr :date, :string, required: true
  attr :since, :string, default: nil
  attr :dated?, :boolean, default: true, doc: "se a data de comparação aparece"
  attr :range, :string, default: nil

  @doc "Painel \"Todas as medidas\": lateral no desktop largo, sobe de baixo nos demais."
  def measures_panel(assigns) do
    assigns = assign(assigns, measures: Data.measures())

    ~H"""
    <div class="flex flex-col">
      <div class="fixed inset-0 z-[54] bg-black/40 lg:hidden" phx-click="toggle_panel"></div>
      <aside
        id="body-metrics-panel"
        aria-label="Todas as medidas"
        phx-window-keydown="toggle_panel"
        phx-key="Escape"
        class="flex-1 border border-base-300 bg-base-200 p-4 max-lg:fixed max-lg:inset-x-0 max-lg:bottom-0 max-lg:z-[55] max-lg:max-h-[75dvh] max-lg:overflow-y-auto max-lg:rounded-t-3xl lg:rounded-2xl"
      >
        <div class="flex items-center justify-between gap-2">
          <h2 class="font-bold">Todas as medidas</h2>
          <button
            type="button"
            id="body-metrics-panel-close"
            phx-click="toggle_panel"
            aria-label="Fechar painel"
            class="flex size-11 items-center justify-center"
          >
            <.icon name="hero-x-mark" class="size-5" />
          </button>
        </div>
        <p class="pb-2 text-xs opacity-60">
          {@date}
          <span :if={@range}> · <strong>{@range}</strong></span>
          <span :if={!@range && @since && @dated?}> · variação desde {@since}</span>
        </p>

        <.donut :if={@slices != []} slices={@slices} weight={@selected.weight.value} />

        <.measure_list measures={@measures} selected={@selected} />
      </aside>
    </div>
    """
  end

  attr :selected, :map, required: true
  attr :slices, :list, required: true
  attr :since, :string, default: nil
  attr :dated?, :boolean, default: true, doc: "se a data de comparação aparece"
  attr :note, :string, default: nil, doc: "massa da gordura subcutânea"
  attr :time, :string, required: true, doc: "horário da medição"

  @doc "Um dia do Corpo: a composição e todas as medidas num componente só."
  def day_measures(assigns) do
    assigns = assign(assigns, measures: Data.measures())

    ~H"""
    <section id="body-metrics-day" class="rounded-3xl border border-base-300 bg-base-200 p-4 md:p-6">
      <div class="flex items-baseline justify-between gap-3 pb-4">
        <h2 class="font-bold">
          Medidas do dia
          <span id="body-metrics-day-time" class="font-normal tabular-nums opacity-60">
            · {@time}
          </span>
        </h2>
        <p :if={@since && @dated?} class="text-xs opacity-60">variação desde {@since}</p>
      </div>
      <div class="gap-8 lg:grid lg:grid-cols-[20rem_minmax(0,1fr)]">
        <div :if={@slices != []} class="flex items-center justify-center pb-6 lg:pb-0">
          <.donut slices={@slices} weight={@selected.weight.value} large?={true} />
        </div>
        <%!-- Blocos de mesma altura: as linhas se alinham entre as colunas. --%>
        <dl class="grid grid-cols-2 gap-x-6 md:grid-cols-3 lg:col-start-2">
          <div
            :for={{key, name, unit, decimals} <- @measures}
            id={"body-metrics-measure-#{key}"}
            class="flex min-w-0 flex-col justify-center border-t border-base-300 py-3"
          >
            <dt class={["truncate text-xs", muted(tone(@selected, key, decimals))]}>{name}</dt>
            <dd class="whitespace-nowrap text-2xl font-bold tabular-nums">
              {Data.format(@selected[key].value, unit, decimals)}
            </dd>
            <dd class="flex min-h-4 justify-between gap-2 whitespace-nowrap text-xs tabular-nums">
              <span class={["font-semibold", toned(tone(@selected, key, decimals)) || "opacity-60"]}>
                {variation(@selected[key], unit, decimals)}
              </span>
              <span :if={key == :subcutaneous_fat && @note} class="opacity-60">{@note}</span>
            </dd>
          </div>
        </dl>
      </div>
    </section>
    """
  end

  attr :measures, :list, required: true
  attr :selected, :map, required: true

  defp measure_list(assigns) do
    ~H"""
    <dl>
      <div
        :for={{key, name, unit, decimals} <- @measures}
        id={"body-metrics-measure-#{key}"}
        class="flex items-baseline gap-2 border-t border-base-300 py-2.5 text-sm"
      >
        <dt class={["flex-1", muted(tone(@selected, key, decimals))]}>
          {name}
        </dt>
        <dd class="font-bold tabular-nums">
          {Data.format(@selected[key].value, unit, decimals)}
        </dd>
        <dd class={[
          "w-19 text-right text-xs font-semibold tabular-nums",
          toned(tone(@selected, key, decimals)) || "opacity-60"
        ]}>
          {variation(@selected[key], unit, decimals)}
        </dd>
      </div>
    </dl>
    """
  end

  attr :slices, :list, required: true
  attr :weight, :float, required: true
  attr :large?, :boolean, default: false, doc: "rosca grande, com a legenda embaixo"

  defp donut(assigns) do
    ~H"""
    <div
      id="body-metrics-donut"
      class={["flex items-center gap-4", if(@large?, do: "w-full flex-col", else: "pb-3")]}
    >
      <div class={["relative flex-none", if(@large?, do: "size-64", else: "size-32")]}>
        <svg viewBox="0 0 42 42" class="size-full" role="img" aria-label="Composição do peso">
          <circle
            :for={slice <- @slices}
            cx="21"
            cy="21"
            r="16"
            fill="none"
            style={"stroke: #{slice.color}"}
            stroke-width="6"
            pathLength="100"
            stroke-dasharray={dash(slice.share)}
            stroke-dashoffset={Series.fixed(slice.offset)}
            transform="rotate(-90 21 21)"
          />
        </svg>
        <div class="absolute inset-0 flex flex-col items-center justify-center">
          <strong class={["tabular-nums", @large? && "text-4xl"]}>{Data.number(@weight, 1)}</strong>
          <span class="text-[11px] opacity-60">kg</span>
        </div>
      </div>
      <ul class={[
        "space-y-2",
        if(@large?, do: "w-full max-w-64 text-sm", else: "min-w-0 flex-1 text-xs")
      ]}>
        <li :for={slice <- @slices} class="flex items-center gap-2">
          <span class="size-2.5 flex-none rounded-sm" style={"background: #{slice.color}"}></span>
          <span class="flex-1 opacity-60">{slice.name}</span>
          <strong class="whitespace-nowrap tabular-nums">{Data.number(slice.share, 1)} %</strong>
        </li>
      </ul>
    </div>
    """
  end

  # Um respiro entre as fatias.
  defp dash(share) do
    drawn = max(share - 0.6, 0)
    "#{Series.fixed(drawn)} #{Series.fixed(100 - drawn)}"
  end

  attr :open?, :boolean, required: true

  @doc "Abre e fecha o painel com todas as medidas."
  def panel_button(assigns) do
    ~H"""
    <button
      type="button"
      id="body-metrics-panel-open"
      phx-click="toggle_panel"
      aria-expanded={to_string(@open?)}
      aria-label="Todas as medidas"
      title="Todas as medidas"
      class="flex size-11 flex-none items-center justify-center rounded-full border border-primary text-primary transition hover:bg-primary/10 aria-expanded:bg-primary aria-expanded:text-primary-content"
    >
      <.icon name="hero-list-bullet" class="size-5" />
    </button>
    """
  end

  attr :panel_open?, :boolean, required: true
  attr :masses, :map, required: true
  attr :selected, :map, required: true
  attr :unit, :string, required: true
  attr :view, :string, required: true
  attr :average?, :boolean, required: true
  attr :cursor_x, :any, required: true
  attr :xs, :list, required: true
  attr :x_labels, :list, required: true
  attr :date, :string, required: true
  attr :visible, :list, required: true
  attr :start, :map, required: true
  attr :holes?, :boolean, required: true

  @doc """
  Gráfico "Massas e peso". No desktop: controles, legenda e gráfico; no celular,
  o gráfico vem primeiro, com a barra de data, os controles e a lista.
  """
  def masses_chart(assigns) do
    assigns = assign(assigns, points: hover_points(assigns))

    ~H"""
    <div
      data-hover-scope
      class="flex flex-col gap-3 md:grid md:grid-cols-[1fr_auto] md:items-center"
    >
      <h2 class="hidden font-bold md:col-start-1 md:row-start-1 md:block">Massas e peso</h2>

      <div class="order-3 grid grid-cols-[1fr_1fr_1fr_auto] items-center gap-2 md:order-none md:col-start-2 md:row-start-1 md:flex">
        <.segmented
          id="body-metrics-view"
          label="Visualização"
          event="view"
          active={@view}
          options={[
            %{id: "lines", icon: "hero-arrow-trending-up", title: "Linhas"},
            %{id: "stacked", icon: "hero-chart-pie", title: "Composição"}
          ]}
        />
        <.segmented
          id="body-metrics-unit"
          label="Unidade"
          event="unit"
          active={@unit}
          options={[%{id: "kg", text: "kg"}, %{id: "pct", text: "%"}]}
        />
        <.segmented
          id="body-metrics-average"
          label="Linhas do gráfico"
          event="average"
          active={if @average?, do: "7", else: "1"}
          options={[
            %{id: "1", text: "1", title: "Leituras"},
            %{id: "7", text: "7d", title: "Média de 7 dias"}
          ]}
        />
        <.panel_button open?={@panel_open?} />
      </div>

      <div
        role="group"
        aria-label="Séries do gráfico"
        class="order-4 md:order-none md:col-span-2 md:row-start-2 md:flex md:divide-x md:divide-base-300 md:border-y md:border-base-300"
      >
        <button
          :for={item <- @masses.items}
          type="button"
          id={"body-metrics-line-#{item.id}"}
          phx-click={item.toggle? && "toggle_line"}
          phx-value-id={item.id}
          aria-pressed={item.toggle? && to_string(item.on?)}
          data-series-card={item.id}
          data-tone={mass_tone(@selected, item.key, @unit)}
          disabled={!item.toggle?}
          class={[
            "group flex min-h-11 w-full items-center gap-2 border-t border-base-300 text-left transition md:flex-1 md:flex-col md:items-start md:gap-0.5 md:border-t-0 md:px-3 md:py-2 data-active:bg-base-content/10",
            !item.on? && "opacity-40"
          ]}
        >
          <span class="flex flex-1 items-center gap-2 text-sm md:flex-none md:text-xs">
            <span class="h-1 w-4 flex-none rounded-full" style={"background: #{item.color}"}></span>
            <span class="group-data-[tone=better]:text-success group-data-[tone=worse]:text-error md:opacity-60 md:group-data-tone:opacity-75">
              {item.name}
            </span>
          </span>
          <span
            data-hover={item.id}
            class="whitespace-nowrap text-sm font-bold tabular-nums md:text-xl"
          >
            {mass_value(@selected, item.key, @unit)}
          </span>
          <span
            data-hover={"#{item.id}-delta"}
            class="w-19 text-right text-xs font-semibold tabular-nums opacity-60 group-data-tone:opacity-100 group-data-[tone=better]:text-success group-data-[tone=worse]:text-error md:w-auto"
          >
            {mass_delta(@selected, item.key, @unit)}
          </span>
        </button>
      </div>

      <div class="order-1 min-w-0 md:order-none md:col-span-2 md:row-start-3">
        <div class="text-right">
          <span
            id="body-metrics-date"
            data-hover="date"
            class="inline-block rounded-full bg-base-content px-3 py-1 text-xs font-semibold text-base-100 tabular-nums"
          >
            {@date}
          </span>
        </div>
        <.chart
          id="body-metrics-masses-chart"
          label="Massas e peso ao longo do tempo"
          height="h-[23.4rem]"
          scale={@masses.scale}
          cursor={@cursor_x}
          x_labels={@x_labels}
          xs={@xs}
          points={@points}
        >
          <path
            :for={area <- @masses.areas}
            d={area.path}
            data-series="area"
            data-series-id={area.id}
            style={"fill: #{area.color}"}
            fill-opacity="0.8"
            class="stroke-base-100"
            vector-effect="non-scaling-stroke"
          />
          <path
            :for={line <- @masses.lines}
            d={line.path}
            data-series="line"
            data-series-id={line.id}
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
            data-series-id={line.id}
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
        <div class="hidden justify-between gap-2 pt-2 text-xs opacity-60 md:flex">
          <span>Passe o mouse para ver outra data e clique para fixá-la</span>
          <span :if={@holes?} id="body-metrics-legend-gap" class="flex items-center gap-2">
            <span class="h-px w-4 bg-base-content/40"></span> (sem dados)
          </span>
        </div>
      </div>

      <form id="body-metrics-slider" phx-change="slide" class="order-2 md:hidden">
        <label for="body-metrics-slider-input" class="block text-sm font-semibold">
          Arraste para escolher a data
        </label>
        <input
          type="range"
          id="body-metrics-slider-input"
          name="pos"
          min="0"
          max="1000"
          value={round(@cursor_x)}
          aria-valuetext={@date}
          class="h-11 w-full accent-primary"
        />
      </form>
    </div>
    """
  end

  # O que o cabeçalho do gráfico mostra com o mouse sobre cada medição.
  defp hover_points(%{visible: visible, start: start, masses: masses, unit: unit}) do
    compare? = match?([_, _ | _], visible)

    Enum.map(visible, fn m ->
      selected = Data.selected(m, start, compare?)

      for item <- masses.items, into: %{"date" => Data.date_time(m)} do
        {item.id, mass_value(selected, item.key, unit)}
      end
      |> Map.merge(Map.new(masses.items, &{"#{&1.id}-delta", mass_delta(selected, &1.key, unit)}))
      |> Map.merge(Map.new(masses.items, &{"#{&1.id}-tone", mass_tone(selected, &1.key, unit)}))
    end)
  end

  defp mass_value(selected, key, "kg"), do: Data.format(selected[key].value, "kg", 1)

  defp mass_value(selected, key, "pct") do
    case {selected[key].value, selected.weight.value} do
      {nil, _} -> "—"
      {kg, weight} -> Data.format(kg / weight * 100, "%", 1)
    end
  end

  # A variação da legenda é sempre em kg; em % a parte do peso já é o número.
  defp mass_delta(selected, key, "kg"), do: variation(selected[key], "kg", 1)
  defp mass_delta(_selected, _key, "pct"), do: nil

  # Sem variação na tela, sem cor.
  defp mass_tone(selected, key, "kg"), do: tone(selected, key, 1)
  defp mass_tone(_selected, _key, "pct"), do: nil

  attr :cards, :list, required: true
  attr :charts?, :boolean, required: true
  attr :class, :string, required: true

  def metric_cards(assigns) do
    ~H"""
    <div class={["grid grid-cols-1 gap-2 md:gap-3", @class]}>
      <section
        :for={card <- @cards}
        id={"body-metrics-card-#{card.key}"}
        data-tone={card.tone}
        class="flex min-w-0 flex-col gap-4 rounded-2xl border border-base-300 bg-base-200 p-4"
      >
        <div class="flex items-start justify-between gap-2">
          <div class="min-w-0">
            <h3 class={["text-[13px] font-semibold", muted(card.tone)]}>{card.name}</h3>
            <p class={["min-h-4 text-xs tabular-nums", muted(card.tone)]}>{card.note}</p>
          </div>
          <div class="whitespace-nowrap text-right tabular-nums">
            <p class="text-2xl font-bold">{card.value}</p>
            <p class={["min-h-4 text-xs font-semibold", toned(card.tone) || "opacity-60"]}>
              {card.delta}
            </p>
          </div>
        </div>
        <.card_chart :if={@charts?} card={card} />
      </section>
    </div>
    """
  end

  # Cor do card conforme a medida melhorou ou piorou.
  defp toned(:better), do: "text-success"
  defp toned(:worse), do: "text-error"
  defp toned(nil), do: nil

  # Textos secundários: o mesmo tom, mais discreto.
  defp muted(nil), do: "opacity-60"
  defp muted(tone), do: [toned(tone), "opacity-75"]

  defp current_stroke(:better), do: "stroke-success"
  defp current_stroke(:worse), do: "stroke-error"
  defp current_stroke(nil), do: "stroke-base-content/40"

  # Sem escala nem datas: só as linhas de referência, rotuladas à direita.
  defp card_chart(assigns) do
    ~H"""
    <div class="flex gap-2 py-1.5">
      <svg
        id={"body-metrics-chart-#{@card.key}"}
        viewBox="0 0 1000 300"
        preserveAspectRatio="none"
        class="block h-18 min-w-0 flex-1 overflow-visible"
        role="img"
        aria-label={@card.name}
      >
        <line
          :for={ref <- @card.refs}
          x1="0"
          x2="1000"
          y1={Series.fixed(ref.y)}
          y2={Series.fixed(ref.y)}
          class={if(ref.current?, do: current_stroke(@card.tone), else: "stroke-base-300")}
          stroke-dasharray="3 4"
          vector-effect="non-scaling-stroke"
        />
        <path
          d={@card.path}
          fill="none"
          class="stroke-primary"
          stroke-width="2"
          stroke-linecap="round"
          stroke-linejoin="round"
          vector-effect="non-scaling-stroke"
        />
        <path
          d={@card.dots}
          fill="none"
          class="stroke-primary"
          stroke-width="3"
          stroke-linecap="round"
          vector-effect="non-scaling-stroke"
        />
        <path
          d={@card.bridges}
          fill="none"
          class="stroke-base-content/25"
          stroke-width="1.5"
          vector-effect="non-scaling-stroke"
        />
      </svg>
      <div class="relative h-18 w-8 flex-none text-[11px] tabular-nums">
        <span
          :for={ref <- @card.refs}
          data-ref={if(ref.current?, do: "current", else: "extreme")}
          class={[
            "absolute right-0 -translate-y-1/2",
            if(ref.current?, do: ["font-bold", toned(@card.tone)], else: "text-base-content")
          ]}
          style={"top: #{Series.fixed(ref.top)}px"}
        >
          {ref.text}
        </span>
      </div>
    </div>
    """
  end

  attr :entries, :any, required: true
  attr :marked_id, :string, default: nil
  attr :total, :integer, required: true
  attr :size, :integer, required: true
  attr :all?, :boolean, required: true

  def history(assigns) do
    ~H"""
    <table class="w-full text-sm tabular-nums">
      <thead class="text-left text-xs opacity-60">
        <tr>
          <th class="px-3 pb-2 md:px-4">Data</th>
          <th class="px-2 pb-2">Peso</th>
          <th class="px-2 pb-2">Gordura</th>
          <th class="hidden px-2 pb-2 md:table-cell">Músculo</th>
          <th><span class="sr-only">Marcar a data</span></th>
        </tr>
      </thead>
      <tbody id="body-metrics-history-entries" phx-update="stream">
        <tr
          :for={{dom_id, m} <- @entries}
          id={dom_id}
          class="whitespace-nowrap border-t border-base-300"
        >
          <td class="px-3 opacity-60 md:px-4">{Data.date_time(m)}</td>
          <td class="px-2">{Data.format(m.weight, "kg", 1)}</td>
          <td class="px-2">{Data.format(m.body_fat, "%", 1)}</td>
          <td class="hidden px-2 md:table-cell">
            {Data.format(Series.value(m, :muscle_mass), "kg", 2)}
          </td>
          <td class="px-3 text-right md:px-4">
            <button
              type="button"
              phx-click="see"
              phx-value-id={m.id}
              aria-pressed={to_string(@marked_id == m.id)}
              class="min-h-11 font-semibold text-primary"
            >
              {if @marked_id == m.id, do: "Marcada", else: "Ver"}
            </button>
          </td>
        </tr>
      </tbody>
    </table>
    <button
      :if={@total > @size}
      type="button"
      id="body-metrics-history-toggle"
      phx-click="toggle_history"
      class="min-h-11 w-full border-t border-base-300 text-sm font-semibold text-primary transition hover:bg-base-300/40"
    >
      {if @all?, do: "Mostrar menos", else: "Ver todas (#{@total})"}
    </button>
    """
  end

  def empty_state(assigns) do
    ~H"""
    <div
      id="body-metrics-empty"
      class="mx-auto flex max-w-sm flex-col items-center gap-3 py-16 text-center"
    >
      <h2 class="text-lg font-bold">Nenhuma medição ainda</h2>
      <p class="text-sm opacity-60">Importe um arquivo CSV ou conecte o openScale para começar.</p>
      <.link
        id="body-metrics-empty-import"
        navigate={~p"/settings?tab=health"}
        class="flex min-h-11 w-full items-center justify-center rounded-full bg-primary px-5 text-sm font-semibold text-primary-content transition hover:brightness-110"
      >
        Importar medições
      </.link>
      <button
        type="button"
        id="body-metrics-openscale-open"
        phx-click="toggle_openscale"
        class="min-h-11 w-full rounded-full border border-primary px-5 text-sm font-semibold text-primary transition hover:bg-primary/10"
      >
        Conectar o openScale
      </button>
    </div>
    """
  end

  attr :url, :string, required: true

  def openscale_modal(assigns) do
    ~H"""
    <div class="fixed inset-0 z-[60] flex items-start justify-center overflow-y-auto bg-black/55 p-4 pt-24">
      <div
        id="body-metrics-openscale"
        role="dialog"
        aria-label="Conectar o openScale"
        phx-click-away="toggle_openscale"
        phx-window-keydown="toggle_openscale"
        phx-key="Escape"
        class="w-full max-w-md space-y-3 rounded-2xl border border-base-300 bg-base-200 p-5"
      >
        <h2 class="text-lg font-bold">Conectar o openScale</h2>
        <ol class="list-decimal space-y-2 pl-5 text-sm">
          <li>
            Crie um token em <.link
              navigate={~p"/settings?tab=tokens"}
              class="font-semibold text-primary"
            >
              Configurações
            </.link>.
          </li>
          <li>No openScale-sync, informe este endereço e o token:</li>
        </ol>
        <code class="block break-all rounded-xl bg-base-300 p-3 text-xs">{@url}</code>
        <button
          type="button"
          id="body-metrics-openscale-close"
          phx-click="toggle_openscale"
          class="min-h-11 w-full rounded-full border border-base-300 text-sm font-semibold"
        >
          Fechar
        </button>
      </div>
    </div>
    """
  end
end
