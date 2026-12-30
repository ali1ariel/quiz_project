defmodule QuizProjectWeb.BodyMetricsLive.Period do
  @moduledoc """
  Escolha do período: seletor de intervalos, calendário de dois meses no desktop
  e campos de data no celular.
  """
  use QuizProjectWeb, :html

  alias QuizProject.Priorities.Clock
  alias QuizProjectWeb.BodyMetricsLive.Data

  import QuizProjectWeb.BodyMetricsLive.Components, only: [segmented: 1]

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

  def from_params(_params, _today), do: nil

  @doc "Endereço de um intervalo escolhido, em qualquer ordem."
  def range_query(from, to) do
    [from, to] = Enum.sort([from, to], Date)
    [period: "custom", from: Date.to_iso8601(from), to: Date.to_iso8601(to)]
  end

  @doc "Calendário recém-aberto; só um período já escolhido vem marcado."
  def new_picker(%{preset: preset, from: from, to: to}) do
    {from, to} = if preset == "custom", do: {from, to}, else: {nil, nil}
    %{from: from, to: to, month: Date.beginning_of_month(to || Clock.today())}
  end

  @doc "Primeiro clique abre o intervalo; o segundo fecha; o terceiro recomeça."
  def pick_day(%{from: from, to: nil} = picker, day) when not is_nil(from) do
    if Date.before?(day, from),
      do: %{picker | from: day},
      else: %{picker | to: day}
  end

  def pick_day(picker, day), do: %{picker | from: day, to: nil}

  attr :preset, :string, required: true
  attr :picker, :map, default: nil, doc: "`%{from, to, month}` enquanto se escolhe"
  attr :measured, :any, required: true, doc: "dias com medição"
  attr :noun, :string, default: "medição", doc: "o que os dias marcados têm"

  def period(assigns) do
    assigns =
      assign(assigns,
        presets: @presets,
        active: if(assigns.picker, do: "custom", else: assigns.preset)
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
          class="absolute right-0 top-full z-50 mt-2 hidden w-[38rem] space-y-3 rounded-2xl border border-base-300 bg-base-200 p-4 shadow-xl md:block"
        >
          <div class="flex items-start gap-3">
            <.month_step step="-1" icon="hero-chevron-left" label="Mês anterior" />
            <div class="grid flex-1 grid-cols-2 gap-6">
              <.month
                first={Date.shift(@picker.month, month: -1)}
                picker={@picker}
                measured={@measured}
              />
              <.month first={@picker.month} picker={@picker} measured={@measured} />
            </div>
            <.month_step step="1" icon="hero-chevron-right" label="Próximo mês" />
          </div>
          <div class="flex items-center justify-between gap-3 border-t border-base-300 pt-3">
            <p class="text-xs opacity-60">{picker_hint(@picker, @measured, @noun)}</p>
            <div class="flex gap-2">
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
                class="min-h-11 rounded-full bg-primary px-5 text-sm font-semibold text-primary-content transition hover:brightness-110 disabled:opacity-40"
              >
                Aplicar
              </button>
            </div>
          </div>
        </div>

        <form id="body-metrics-range" phx-submit="range" class="mt-3 md:hidden">
          <div class="grid grid-cols-2 gap-2">
            <.input type="date" name="from" id="body-metrics-from" value={@picker.from} label="De" />
            <.input type="date" name="to" id="body-metrics-to" value={@picker.to} label="Até" />
          </div>
          <button
            type="submit"
            class="min-h-11 w-full rounded-full bg-primary text-sm font-semibold text-primary-content"
          >
            Aplicar
          </button>
        </form>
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

  defp picker_hint(%{from: from, to: nil}, _measured, _noun),
    do: "#{Data.day_month(from)} – escolha o último dia."

  defp picker_hint(%{from: from, to: to}, measured, noun) do
    days = Enum.count(measured, &(not Date.before?(&1, from) and not Date.after?(&1, to)))
    "#{Data.day_month(from)} – #{Data.day_month(to)} · #{days} dias com #{noun}"
  end
end
