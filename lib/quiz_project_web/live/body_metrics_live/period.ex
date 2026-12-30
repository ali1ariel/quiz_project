defmodule QuizProjectWeb.BodyMetricsLive.Period do
  @moduledoc """
  Escolha do período: seletor de intervalos e favoritos, com calendário de dois
  meses no desktop e folha com campos de data no celular.
  """
  use QuizProjectWeb, :html

  alias QuizProject.Priorities.Clock
  alias QuizProjectWeb.BodyMetricsLive.Data

  import QuizProjectWeb.BodyMetricsLive.Components, only: [segmented: 1]
  import QuizProjectWeb.BodyMetricsLive.FavoriteComponents

  @presets [
    %{id: "1", text: "1 d"},
    %{id: "7", text: "7 d"},
    %{id: "30", text: "30 d"},
    %{id: "90", text: "90 d"},
    %{id: "all", text: "Tudo"},
    %{id: "custom", text: "Período"}
  ]

  @month_names ~w(Janeiro Fevereiro Março Abril Maio Junho Julho Agosto Setembro Outubro Novembro Dezembro)

  @doc """
  O período escrito no endereço: `{preset, from, to, query}`, ou `nil` quando
  não há um intervalo (um dia só, ou nada válido).
  """
  def from_params(%{"period" => preset}, today) when preset in ~w(7 30 90 all) do
    from = if preset == "all", do: nil, else: Date.add(today, 1 - String.to_integer(preset))
    {preset, from, today, [period: preset]}
  end

  def from_params(%{"period" => "custom", "from" => from, "to" => to}, _today) do
    with {:ok, from} <- Date.from_iso8601(from),
         {:ok, to} <- Date.from_iso8601(to),
         false <- Date.after?(from, to) do
      {"custom", from, to, range_query(from, to)}
    else
      _ -> nil
    end
  end

  def from_params(%{"period" => "since", "from" => from}, today) do
    with {:ok, from} <- Date.from_iso8601(from),
         false <- Date.after?(from, today) do
      {"custom", from, today, favorite_query(%{starts_on: from, ends_on: nil})}
    else
      _ -> nil
    end
  end

  def from_params(_params, _today), do: nil

  @doc "Endereço de um favorito; sem fim, o intervalo acompanha o dia atual."
  def favorite_query(%{starts_on: from, ends_on: nil}),
    do: [period: "since", from: Date.to_iso8601(from)]

  def favorite_query(%{starts_on: from, ends_on: to}), do: range_query(from, to)

  @doc "Endereço de um intervalo escolhido, em qualquer ordem."
  def range_query(from, to) do
    [from, to] = Enum.sort([from, to], Date)
    [period: "custom", from: Date.to_iso8601(from), to: Date.to_iso8601(to)]
  end

  @doc "Seletor sem nada escolhido."
  def blank_picker do
    %{
      step: :list,
      mode: :between,
      from: nil,
      to: nil,
      month: Date.beginning_of_month(Clock.today()),
      name: "",
      editing: nil,
      error: nil
    }
  end

  @doc "Seletor recém-aberto; só um intervalo já escolhido vem marcado."
  def new_picker(%{preset: "custom", from: from, to: to, query: query}) do
    since? = query[:period] == "since"

    %{
      blank_picker()
      | mode: if(since?, do: :since, else: :between),
        from: from,
        to: if(!since?, do: to),
        month: Date.beginning_of_month(to)
    }
  end

  def new_picker(_assigns), do: blank_picker()

  @doc """
  Primeiro clique abre o intervalo; o segundo fecha; o terceiro recomeça. Em
  "desde", cada clique troca o início, que não pode ser no futuro.
  """
  def pick_day(%{mode: :since} = picker, day) do
    if Date.after?(day, Clock.today()), do: picker, else: %{picker | from: day, to: nil}
  end

  def pick_day(%{from: from, to: nil} = picker, day) when not is_nil(from) do
    if Date.before?(day, from),
      do: %{picker | from: day},
      else: %{picker | to: day}
  end

  def pick_day(picker, day), do: %{picker | from: day, to: nil}

  @doc "`{início, fim}` do que está marcado, `fim` nulo em \"desde\"; `nil` se não dá para aplicar."
  def bounds(%{from: nil}), do: nil

  def bounds(%{mode: :since, from: from}),
    do: if(!Date.after?(from, Clock.today()), do: {from, nil})

  def bounds(%{from: from, to: to}),
    do: [from, to || from] |> Enum.sort(Date) |> List.to_tuple()

  @doc "\"desde 01/12 · até hoje\" ou \"20/12 – 27/12\"; o ano só aparece se não for o atual."
  def describe(from, nil), do: "desde #{short(from)} · até hoje"
  def describe(from, to), do: "#{short(from)} – #{short(to)}"

  def days_label(from, to) do
    case Date.diff(to, from) + 1 do
      1 -> "1 dia"
      days -> "#{days} dias"
    end
  end

  @doc "O que o intervalo marcado abrange, dito antes de aplicar."
  def summary(picker) do
    case bounds(picker) do
      nil ->
        "Escolha as datas."

      {from, nil} ->
        "#{days_label(from, Clock.today())} até hoje. O fim acompanha a data atual."

      {from, to} ->
        "#{days_label(from, to)}, de #{short(from)} a #{short(to)}. As datas ficam fixas."
    end
  end

  defp short(date) do
    if date.year == Clock.today().year,
      do: Data.day_month(date),
      else: Calendar.strftime(date, "%d/%m/%Y")
  end

  attr :preset, :string, required: true
  attr :picker, :map, default: nil, doc: "ver `blank_picker/0`, enquanto se escolhe"
  attr :favorites, :list, required: true
  attr :query, :list, required: true
  attr :measured, :any, required: true, doc: "dias com medição"
  attr :noun, :string, default: "medição", doc: "o que os dias marcados têm"

  def period(assigns) do
    picker = assigns.picker

    # Em "desde", o calendário pinta até hoje.
    shown =
      if picker && picker.mode == :since && picker.from,
        do: %{picker | to: Clock.today()},
        else: picker

    assigns =
      assign(assigns,
        presets: @presets,
        active: if(picker, do: "custom", else: assigns.preset),
        shown: shown
      )

    ~H"""
    <div class="relative">
      <.segmented
        id="body-metrics-preset"
        label="Intervalo"
        event="preset"
        options={@presets}
        active={@active}
        stretch
      />

      <%= if @picker do %>
        <div
          id="body-metrics-calendar"
          role="dialog"
          aria-label="Escolher período"
          phx-window-keydown="picker_cancel"
          phx-key="Escape"
          class="absolute right-0 top-full z-50 mt-2 hidden w-[min(56rem,calc(100vw-3rem))] gap-4 rounded-2xl border border-base-300 bg-base-200 p-4 shadow-xl md:flex"
        >
          <div class="w-60 flex-none space-y-2 border-r border-base-300 pr-3">
            <p class="text-xs font-bold opacity-60">Favoritos</p>
            <p :if={@favorites == []} class="text-xs opacity-60">
              Nenhum ainda. Escolha as datas, dê um nome e salve.
            </p>
            <.favorite_list
              :if={@favorites != []}
              id="body-metrics-fav"
              favorites={@favorites}
              query={@query}
              manage?={@picker.step == :manage}
            />
            <button
              :if={@favorites != []}
              type="button"
              id="body-metrics-calendar-manage"
              phx-click="picker_step"
              phx-value-step={if @picker.step == :manage, do: "list", else: "manage"}
              class="min-h-11 px-2 text-xs font-bold text-primary"
            >
              {if @picker.step == :manage, do: "Concluir", else: "Gerenciar favoritos"}
            </button>
          </div>

          <div class="min-w-0 flex-1 space-y-3">
            <div class="w-fit">
              <.mode_toggle id="body-metrics-calendar-mode" mode={@picker.mode} />
            </div>
            <div class="flex items-start gap-2">
              <.month_step step="-1" icon="hero-chevron-left" label="Mês anterior" />
              <div class="grid flex-1 gap-4 lg:grid-cols-2">
                <div class="hidden lg:block">
                  <.month
                    first={Date.shift(@picker.month, month: -1)}
                    picker={@shown}
                    measured={@measured}
                  />
                </div>
                <.month first={@picker.month} picker={@shown} measured={@measured} />
              </div>
              <.month_step step="1" icon="hero-chevron-right" label="Próximo mês" />
            </div>
            <p class="text-xs opacity-60">{picker_hint(@picker, @measured, @noun)}</p>
            <p :if={@picker.error} class="text-sm text-error">{@picker.error}</p>
            <form
              id="body-metrics-calendar-save"
              phx-change="picker_form"
              phx-submit="picker_save"
              class="flex flex-wrap items-end gap-2 border-t border-base-300 pt-3"
            >
              <div class="min-w-40 flex-1">
                <.input
                  type="text"
                  name="name"
                  id="body-metrics-calendar-name"
                  value={@picker.name}
                  label="Nome do favorito (opcional)"
                  maxlength="60"
                />
              </div>
              <div class="mb-2 flex gap-2">
                <button
                  type="button"
                  phx-click="picker_cancel"
                  class="min-h-11 px-3 text-sm font-semibold opacity-60 transition hover:opacity-100"
                >
                  Cancelar
                </button>
                <button
                  type="button"
                  id="body-metrics-calendar-apply"
                  phx-click="picker_apply"
                  disabled={is_nil(@picker.from)}
                  class="min-h-11 px-3 text-sm font-semibold transition hover:text-primary disabled:opacity-40"
                >
                  Só aplicar
                </button>
                <button
                  type="submit"
                  disabled={is_nil(@picker.from)}
                  class="flex min-h-11 items-center gap-1.5 rounded-full bg-primary px-5 text-sm font-bold text-primary-content transition hover:brightness-110 disabled:opacity-40"
                >
                  <.icon name="hero-star-solid" class="size-4" /> Salvar e aplicar
                </button>
              </div>
            </form>
          </div>
        </div>

        <.sheet picker={@picker} favorites={@favorites} query={@query} />
      <% end %>
    </div>
    """
  end

  attr :step, :string, required: true
  attr :icon, :string, required: true
  attr :label, :string, required: true

  defp month_step(assigns) do
    ~H"""
    <button
      type="button"
      id={"body-metrics-month-#{@step}"}
      phx-click="picker_month"
      phx-value-step={@step}
      aria-label={@label}
      class="flex size-8 flex-none items-center justify-center rounded-lg transition hover:bg-base-300"
    >
      <.icon name={@icon} class="size-4" />
    </button>
    """
  end

  attr :first, Date, required: true
  attr :picker, :map, required: true
  attr :measured, :any, required: true

  defp month(assigns) do
    assigns =
      assign(assigns,
        title: "#{Enum.at(@month_names, assigns.first.month - 1)} #{assigns.first.year}",
        blanks: rem(Date.day_of_week(assigns.first), 7),
        days: Date.range(assigns.first, Date.end_of_month(assigns.first))
      )

    ~H"""
    <div>
      <p class="mb-2 text-center text-sm font-bold">{@title}</p>
      <div class="grid grid-cols-7 gap-0.5 text-center">
        <span :for={day <- ~w(D S T Q Q S S)} class="text-[11px] opacity-60">{day}</span>
        <span :for={_ <- 1..@blanks//1}></span>
        <button
          :for={day <- @days}
          type="button"
          id={"body-metrics-day-#{day}"}
          phx-click="picker_day"
          phx-value-date={Date.to_iso8601(day)}
          aria-label={Calendar.strftime(day, "%d/%m/%Y")}
          aria-pressed={to_string(edge?(day, @picker))}
          class={["relative h-8 rounded-lg text-xs transition", day_class(day, @picker)]}
        >
          {day.day}
          <span
            :if={day in @measured}
            class="absolute bottom-0.5 left-1/2 size-1 -translate-x-1/2 rounded-full bg-current"
          ></span>
        </button>
      </div>
    </div>
    """
  end

  defp edge?(day, %{from: from, to: to}), do: day == from or day == to

  defp day_class(day, %{from: from, to: to} = picker) do
    cond do
      edge?(day, picker) ->
        "bg-primary text-primary-content"

      from && to && Date.after?(day, from) && Date.before?(day, to) ->
        "bg-primary/15"

      true ->
        "hover:bg-base-300"
    end
  end

  defp picker_hint(%{from: nil}, _measured, _noun), do: "Escolha o primeiro dia."

  defp picker_hint(%{mode: :since, from: from}, measured, noun) do
    "#{describe(from, nil)} · #{days_with(measured, from, Clock.today())} dias com #{noun}"
  end

  defp picker_hint(%{from: from, to: nil}, _measured, _noun),
    do: "#{Data.day_month(from)} – escolha o último dia."

  defp picker_hint(%{from: from, to: to}, measured, noun),
    do: "#{describe(from, to)} · #{days_with(measured, from, to)} dias com #{noun}"

  defp days_with(measured, from, to),
    do: Enum.count(measured, &(not Date.before?(&1, from) and not Date.after?(&1, to)))
end
