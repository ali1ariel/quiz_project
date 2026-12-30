defmodule QuizProjectWeb.BodyMetricsLive.Tabs do
  @moduledoc "Abas da aba Saúde: os três dias do relógio e as medições do corpo."
  use QuizProjectWeb, :html

  attr :active, :atom, required: true, values: [:summary, :sleep, :activity, :body]
  attr :query, :list, default: [], doc: "período escolhido, repassado a todas as abas"

  def tabs(assigns) do
    ~H"""
    <nav
      id="health-tabs"
      aria-label="Seções de Saúde"
      class="bm-seg flex gap-0.5 rounded-xl bg-base-300 p-0.5 md:w-fit"
    >
      <.tab
        :for={{id, text} <- [summary: "Resumo", sleep: "Sono", activity: "Atividade", body: "Corpo"]}
        id={id}
        path={period_path(id, @query)}
        active={@active}
      >
        {text}
      </.tab>
    </nav>
    """
  end

  attr :id, :atom, required: true
  attr :path, :string, required: true
  attr :active, :atom, required: true
  slot :inner_block, required: true

  defp tab(assigns) do
    ~H"""
    <.link
      id={"health-tab-#{@id}"}
      navigate={@path}
      aria-current={@active == @id && "page"}
      class="flex min-h-10 flex-1 items-center justify-center whitespace-nowrap rounded-[10px] px-3 text-sm font-semibold transition aria-[current=page]:bg-base-200 aria-[current=page]:shadow-sm md:flex-none md:px-5"
    >
      {render_slot(@inner_block)}
    </.link>
    """
  end

  @doc "Endereço de uma tela de Saúde, no dia pedido."
  def day_path(view, date \\ nil)
  def day_path(:body, date), do: ~p"/body-metrics?#{[date: Date.to_iso8601(date)]}"
  def day_path(:summary, nil), do: ~p"/body-metrics/day"
  def day_path(:summary, date), do: ~p"/body-metrics/day?#{[date: Date.to_iso8601(date)]}"
  def day_path(:sleep, nil), do: ~p"/body-metrics/sleep"
  def day_path(:sleep, date), do: ~p"/body-metrics/sleep?#{[date: Date.to_iso8601(date)]}"
  def day_path(:activity, nil), do: ~p"/body-metrics/activity"
  def day_path(:activity, date), do: ~p"/body-metrics/activity?#{[date: Date.to_iso8601(date)]}"

  @doc "Endereço de uma tela de Saúde, no período pedido."
  def period_path(:summary, query), do: ~p"/body-metrics/day?#{query}"
  def period_path(:sleep, query), do: ~p"/body-metrics/sleep?#{query}"
  def period_path(:activity, query), do: ~p"/body-metrics/activity?#{query}"
  def period_path(:body, query), do: ~p"/body-metrics?#{query}"
end
