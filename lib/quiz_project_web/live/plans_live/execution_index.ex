defmodule QuizProjectWeb.PlansLive.ExecutionIndex do
  @moduledoc """
  Histórico de execução de um plano: as execuções agrupadas por dia, a mais
  recente primeiro. Rola até o fim para carregar os dias anteriores. Uma
  execução fechada abre o detalhe; uma "ainda não concluída" não tem detalhe.
  """
  use QuizProjectWeb, :live_view

  alias QuizProject.Plans
  alias QuizProject.Plans.Executions
  alias QuizProject.Plans.Flatten
  alias QuizProject.Priorities.Clock, as: Brasilia
  import QuizProjectWeb.PlansLive.ExecutionParts

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    with {:ok, plan} <- Plans.get_plan(id),
         true <- plan.owner_key == "user:#{socket.assigns.current_user.id}",
         :ok <- if(Plans.archived?(plan), do: {:archived, plan}, else: :ok) do
      {days, more?, cursor} = Executions.list_page(plan.id, nil)

      {:ok,
       socket
       |> assign(
         page_title: "Histórico de execução",
         plan: plan,
         planned: clock(Flatten.run(plan.tree).total_ms),
         count: Executions.count(plan.id),
         today: Brasilia.today(),
         more?: more?,
         cursor: cursor
       )
       |> stream(:days, days)}
    else
      {:archived, plan} ->
        {:ok,
         socket
         |> put_flash(
           :error,
           "Plano arquivado: o histórico de execução volta quando você desarquivar."
         )
         |> push_navigate(to: ~p"/plans/#{plan.id}")}

      _ ->
        {:ok,
         socket
         |> put_flash(:error, "Plano não encontrado.")
         |> push_navigate(to: ~p"/plans")}
    end
  end

  @impl true
  def handle_event("load_more", _params, %{assigns: %{more?: true, cursor: cursor}} = socket) do
    {days, more?, next} = Executions.list_page(socket.assigns.plan.id, cursor)
    {:noreply, socket |> assign(more?: more?, cursor: next) |> stream(:days, days)}
  end

  def handle_event("load_more", _params, socket), do: {:noreply, socket}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_user={@current_user}
      notifications={@notifications}
      loose_captures_count={@loose_captures_count}
      running_plan={@running_plan}
      active_nav={:plans}
    >
      <div id="plan-executions" class="mx-auto max-w-4xl space-y-7">
        <div class="space-y-4 sm:space-y-5">
          <.link
            id="executions-back"
            navigate={~p"/plans/#{@plan.id}"}
            class="inline-flex h-11 items-center gap-1.5 text-[0.95rem] font-semibold opacity-80 sm:hidden"
          >
            <.icon name="hero-chevron-left" class="size-4" /> {@plan.name}
          </.link>
          <nav
            aria-label="Trilha"
            class="hidden flex-wrap gap-x-2 text-sm font-semibold opacity-70 sm:flex"
          >
            <.link navigate={~p"/plans"} class="transition hover:opacity-100">Cronômetros</.link>
            <span aria-hidden="true">/</span>
            <.link navigate={~p"/plans/#{@plan.id}"} class="transition hover:opacity-100">
              {@plan.name}
            </.link>
            <span aria-hidden="true">/</span>
            <span aria-current="page" class="opacity-100">Histórico de execução</span>
          </nav>
          <div class="flex flex-wrap items-end justify-between gap-4">
            <div class="space-y-1">
              <h1 class="text-2xl font-bold tracking-tight sm:text-3xl">Histórico de execução</h1>
              <p id="executions-summary" class="text-sm opacity-70">
                {@planned} previstos · {@count} {if(@count == 1, do: "execução", else: "execuções")}
              </p>
            </div>
            <.link
              :if={!@plan.template}
              id="executions-run"
              navigate={~p"/plans/#{@plan.id}/run"}
              class="inline-flex h-12 w-full items-center justify-center rounded-xl bg-primary px-5 text-sm font-semibold text-primary-content shadow-sm transition hover:opacity-90 sm:h-11 sm:w-auto"
            >
              Executar agora
            </.link>
          </div>
        </div>

        <div
          id="executions-days"
          phx-update="stream"
          phx-viewport-bottom={@more? && "load_more"}
          class="space-y-6"
        >
          <p
            id="executions-empty"
            class="hidden rounded-2xl border border-dashed border-base-300 p-8 text-center text-sm opacity-70 only:block"
          >
            Nenhuma execução ainda. Elas aparecem aqui depois que você iniciar este plano.
          </p>
          <section :for={{id, day} <- @streams.days} id={id} class="space-y-2">
            <h2 class="text-xs font-bold uppercase tracking-[0.08em] opacity-70">
              {day_label(day.date, @today)}
            </h2>
            <div class="flex flex-col divide-y divide-base-300 overflow-hidden rounded-2xl border border-base-300 bg-base-100 shadow-sm">
              <.run_row :for={entry <- day.entries} entry={entry} plan={@plan} />
            </div>
          </section>
        </div>

        <div class="flex flex-col gap-2 text-sm opacity-70 sm:flex-row sm:flex-wrap sm:gap-x-6">
          <span class="inline-flex items-center gap-2">
            <span class="h-2.5 w-5 shrink-0 rounded-[2px] bg-success"></span>
            Tempo executado, com a cor da etapa
          </span>
          <span class="inline-flex items-center gap-2">
            <span class="h-2.5 w-5 shrink-0 rounded-[2px]" style={"background: #{hatch()}"}></span>
            Previsto e não executado
          </span>
          <span class="inline-flex items-center gap-2">
            <span class="h-2.5 w-5 shrink-0 rounded-[2px] bg-base-300"></span>
            Sem registro do que foi executado
          </span>
        </div>
      </div>
    </Layouts.app>
    """
  end

  attr :entry, :map, required: true
  attr :plan, :map, required: true

  defp run_row(%{entry: %{report: nil}} = assigns) do
    ~H"""
    <div id={"run-#{@entry.session.id}"}>
      <.row_body entry={@entry} />
    </div>
    """
  end

  defp run_row(assigns) do
    ~H"""
    <.link
      id={"run-#{@entry.session.id}"}
      navigate={~p"/plans/#{@plan.id}/history/#{@entry.session.id}"}
      class="block transition hover:bg-base-200"
    >
      <.row_body entry={@entry} />
    </.link>
    """
  end

  attr :entry, :map, required: true

  # No celular são três linhas (horário e resultado; barra; texto). Do `sm` em
  # diante, uma grade de três colunas, com o texto sob a barra e sob o chip.
  defp row_body(assigns) do
    assigns = assign(assigns, :session, assigns.entry.session)

    ~H"""
    <div class="grid min-h-16 grid-cols-[auto_1fr] items-center gap-x-2 gap-y-2.5 px-4 py-3.5 [grid-template-areas:'time_chip'_'bar_bar'_'main_extra'] sm:grid-cols-[6rem_minmax(0,1fr)_11rem] sm:gap-x-5 sm:px-5 sm:py-4 sm:[grid-template-areas:'time_bar_chip'_'time_extra_main']">
      <span class="font-mono text-base font-bold tabular-nums [grid-area:time]">
        {hms(@session.started_at)}
      </span>
      <div class="[grid-area:bar]">
        <.plan_bar steps={@entry.report && @entry.report.steps} />
      </div>
      <span class="justify-self-end [grid-area:chip] sm:justify-self-start">
        <.chip outcome={@session.outcome} />
      </span>
      <span class="text-sm font-semibold [grid-area:main]">{main_label(@entry)}</span>
      <span class="text-sm opacity-70 [grid-area:extra] max-sm:before:mr-2 max-sm:before:content-['·']">
        {extra_label(@entry)}
      </span>
    </div>
    """
  end
end
