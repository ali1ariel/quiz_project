defmodule QuizProjectWeb.PlansLive.ExecutionShow do
  @moduledoc """
  Detalhe de uma execução fechada de plano: resumo, linha do tempo com as
  pausas e o tempo de cada etapa contra o previsto. Tabela do `sm` em diante;
  no celular, a mesma informação em lista.
  """
  use QuizProjectWeb, :live_view

  alias QuizProject.Plans
  alias QuizProject.Plans.Executions
  alias QuizProject.Plans.Palette
  import QuizProjectWeb.PlansLive.ExecutionParts

  @impl true
  def mount(%{"id" => id, "session_id" => session_id}, _session, socket) do
    with {:ok, plan} <- Plans.get_plan(id),
         true <- plan.owner_key == "user:#{socket.assigns.current_user.id}",
         :ok <- if(Plans.archived?(plan), do: {:archived, plan}, else: :ok),
         {:ok, %{session: session, report: report}} <- Executions.get(plan.id, session_id) do
      {:ok,
       assign(socket,
         page_title: "Execução de #{started_label(session)}",
         plan: plan,
         session: session,
         report: report
       )}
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
         |> put_flash(:error, "Execução não encontrada.")
         |> push_navigate(to: ~p"/plans")}
    end
  end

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
      <div id="plan-execution" class="mx-auto max-w-4xl space-y-6 sm:space-y-7">
        <div class="space-y-4 sm:space-y-5">
          <.link
            id="execution-back"
            navigate={~p"/plans/#{@plan.id}/history"}
            class="inline-flex h-11 items-center gap-1.5 text-[0.95rem] font-semibold opacity-80 sm:hidden"
          >
            <.icon name="hero-chevron-left" class="size-4" /> Histórico de execução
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
            <.link navigate={~p"/plans/#{@plan.id}/history"} class="transition hover:opacity-100">
              Histórico de execução
            </.link>
            <span aria-hidden="true">/</span>
            <span aria-current="page" class="opacity-100">{started_label(@session)}</span>
          </nav>
          <div class="space-y-2">
            <div class="flex flex-wrap items-center gap-x-3 gap-y-2">
              <h1 id="execution-title" class="text-2xl font-bold tracking-tight sm:text-3xl">
                <span class="hidden sm:inline">Execução de </span>{started_label(@session)}
              </h1>
              <.chip outcome={@session.outcome} />
            </div>
            <p class="text-sm opacity-70">{@plan.name} · {clock(@session.planned_ms)} previstos</p>
          </div>
        </div>

        <dl
          id="execution-summary"
          class="grid grid-cols-2 gap-px overflow-hidden rounded-2xl border border-base-300 bg-base-300 shadow-sm sm:grid-cols-4"
        >
          <.stat label="Início">
            <span class="font-mono">{hms(@report.started_at)}</span>
            <:note>até {hms(@report.ended_at)}</:note>
          </.stat>
          <.stat label="Tempo ativo">
            <span class="font-mono">{clock(@report.active_ms)}</span>
            <:note>de {clock(@report.planned_ms)}</:note>
          </.stat>
          <.stat label="Pausado">
            <span class="font-mono">{clock(@report.paused_ms)}</span>
            <:note>{pauses_note(@report.pause_count)}</:note>
          </.stat>
          <.stat label="Etapas">
            {@report.executed_count} de {@report.step_count}
            <:note>{skipped_note(@report.skipped_count)}</:note>
          </.stat>
        </dl>

        <section id="execution-timeline" class="space-y-2.5">
          <h2 class="text-xs font-bold uppercase tracking-[0.08em] opacity-70">Linha do tempo</h2>
          <div class="space-y-1.5 rounded-2xl border border-base-300 bg-base-100 p-4 shadow-sm sm:p-5">
            <.timeline report={@report} />
            <ol class="space-y-1.5 pt-1 text-sm sm:hidden">
              <li
                :for={{pause, n} <- Enum.with_index(@report.pauses, 1)}
                class="flex items-center gap-2.5"
              >
                <.marker_dot n={n} />
                <span><b>Pausa de {clock(pause.ms)}</b> às {hms(pause.at)}</span>
              </li>
            </ol>
            <span class="flex items-center gap-2 pt-1 text-[0.8rem] opacity-70">
              <span class="h-2.5 w-5 shrink-0 rounded-[2px]" style={"background: #{hatch()}"}></span>
              Previsto e não executado
            </span>
          </div>
        </section>

        <section id="execution-steps" class="space-y-2.5">
          <h2 class="text-xs font-bold uppercase tracking-[0.08em] opacity-70">Etapas</h2>

          <div class="hidden overflow-x-auto rounded-2xl border border-base-300 bg-base-100 shadow-sm sm:block">
            <table id="execution-table" class="w-full border-separate border-spacing-0 text-sm">
              <thead>
                <tr class="text-xs uppercase tracking-[0.06em] opacity-70">
                  <th scope="col" class="w-[28%] bg-base-200 px-4 py-2.5 text-left font-bold">
                    Etapa
                  </th>
                  <th scope="col" class="w-[12%] bg-base-200 px-4 py-2.5 text-left font-bold">
                    Início
                  </th>
                  <th scope="col" class="w-[11%] bg-base-200 px-4 py-2.5 text-right font-bold">
                    Previsto
                  </th>
                  <th scope="col" class="w-[11%] bg-base-200 px-4 py-2.5 text-right font-bold">
                    Real
                  </th>
                  <th scope="col" class="w-[12%] bg-base-200 px-4 py-2.5 text-right font-bold">
                    Diferença
                  </th>
                  <th scope="col" class="w-[26%] bg-base-200 px-4 py-2.5 text-left font-bold">
                    Execução
                  </th>
                </tr>
              </thead>
              <tbody>
                <tr :for={step <- @report.steps} id={"step-#{step.index}"}>
                  <th
                    scope="row"
                    class="border-t border-base-300 px-4 py-3 text-left align-top font-semibold"
                  >
                    <span class="flex items-start gap-2.5">
                      <span
                        class="mt-1.5 size-2.5 shrink-0 rounded-[3px]"
                        style={"background: #{Palette.hex(step.color)}"}
                      ></span>
                      <span>
                        {step.name}
                        <span :if={step.path} class="mt-0.5 block text-xs font-normal opacity-70">
                          {step.path}
                        </span>
                      </span>
                    </span>
                  </th>
                  <td class="border-t border-base-300 px-4 py-3 text-left align-top font-mono">
                    {step_start(step)}
                  </td>
                  <td class="border-t border-base-300 px-4 py-3 text-right align-top font-mono">
                    {clock(step.planned_ms)}
                  </td>
                  <td class={[
                    "border-t border-base-300 px-4 py-3 text-right align-top font-mono",
                    if(off?(step), do: off_class(), else: "font-semibold")
                  ]}>
                    {clock(step.real_ms)}
                  </td>
                  <td class={[
                    "border-t border-base-300 px-4 py-3 text-right align-top font-mono",
                    step.diff_ms not in [nil, 0] && off_class()
                  ]}>
                    {diff_label(step.diff_ms)}
                  </td>
                  <td class="border-t border-base-300 px-4 py-3 align-top">
                    <span class="flex items-center gap-2.5">
                      <.step_progress step={step} class="w-[72px] shrink-0" />
                      <span class={[
                        "text-[0.8rem]",
                        if(off?(step), do: off_class(), else: "opacity-80")
                      ]}>
                        {status_label(step)}
                      </span>
                    </span>
                  </td>
                </tr>
              </tbody>
              <tfoot>
                <tr class="font-bold">
                  <th scope="row" class="border-t border-base-300 bg-base-200 px-4 py-3 text-left">
                    Total
                  </th>
                  <td class="border-t border-base-300 bg-base-200 px-4 py-3"><br /></td>
                  <td class="border-t border-base-300 bg-base-200 px-4 py-3 text-right font-mono">
                    {clock(@report.planned_ms)}
                  </td>
                  <td class="border-t border-base-300 bg-base-200 px-4 py-3 text-right font-mono">
                    {clock(@report.active_ms)}
                  </td>
                  <td class={[
                    "border-t border-base-300 bg-base-200 px-4 py-3 text-right font-mono",
                    @report.active_ms != @report.planned_ms && off_class()
                  ]}>
                    {diff_label(@report.active_ms - @report.planned_ms)}
                  </td>
                  <td class="border-t border-base-300 bg-base-200 px-4 py-3"><br /></td>
                </tr>
              </tfoot>
            </table>
          </div>

          <ul
            id="execution-list"
            class="divide-y divide-base-300 overflow-hidden rounded-2xl border border-base-300 bg-base-100 shadow-sm sm:hidden"
          >
            <li
              :for={step <- @report.steps}
              id={"step-card-#{step.index}"}
              class="space-y-1.5 px-4 py-3.5"
            >
              <div class="flex items-start justify-between gap-3">
                <div class="flex min-w-0 items-start gap-2.5">
                  <span
                    class="mt-1.5 size-2.5 shrink-0 rounded-[3px]"
                    style={"background: #{Palette.hex(step.color)}"}
                  ></span>
                  <div class="min-w-0">
                    <p class="font-semibold">{step.name}</p>
                    <p :if={step.path} class="text-xs opacity-70">{step.path}</p>
                  </div>
                </div>
                <div class="flex shrink-0 flex-col items-end gap-1">
                  <span class={["font-mono font-bold", off?(step) && off_class()]}>
                    {clock(step.real_ms)}
                  </span>
                  <span :if={off?(step)} class={["text-xs font-bold", off_class()]}>
                    {status_label(step)}
                  </span>
                </div>
              </div>
              <div class="flex items-center justify-between gap-3 text-[0.8rem] opacity-90">
                <span>
                  Início <span class="font-mono">{step_start(step)}</span>
                  · previsto <span class="font-mono">{clock(step.planned_ms)}</span>
                </span>
                <span class={["font-mono font-bold", off_class()]}>
                  {if(step.diff_ms not in [nil, 0], do: diff_label(step.diff_ms))}
                </span>
              </div>
              <.step_progress step={step} class="w-full" />
            </li>
            <li class="flex items-center justify-between gap-3 bg-base-200 px-4 py-3.5 font-bold">
              <span>Total</span>
              <span class="font-mono text-sm">
                {clock(@report.planned_ms)} → {clock(@report.active_ms)}
                <span :if={@report.active_ms != @report.planned_ms} class={off_class()}>
                  {diff_label(@report.active_ms - @report.planned_ms)}
                </span>
              </span>
            </li>
          </ul>
        </section>
      </div>
    </Layouts.app>
    """
  end

  # Cor de "fugiu do previsto": legível nos temas claro e escuro.
  defp off_class, do: "font-bold text-orange-800 dark:text-orange-300"

  defp pauses_note(0), do: "sem pausas"
  defp pauses_note(1), do: "em 1 pausa"
  defp pauses_note(n), do: "em #{n} pausas"

  defp skipped_note(0), do: "nenhuma pulada"
  defp skipped_note(1), do: "1 pulada"
  defp skipped_note(n), do: "#{n} puladas"

  attr :label, :string, required: true
  slot :inner_block, required: true
  slot :note

  defp stat(assigns) do
    ~H"""
    <div class="space-y-1 bg-base-100 px-4 py-3.5 sm:px-5 sm:py-4">
      <dt class="text-xs font-bold uppercase tracking-[0.06em] opacity-70">{@label}</dt>
      <dd class="text-lg font-bold sm:text-xl">
        {render_slot(@inner_block)}
        <span class="block text-[0.8rem] font-normal opacity-70 sm:text-sm">
          {render_slot(@note)}
        </span>
      </dd>
    </div>
    """
  end

  attr :step, :map, required: true
  attr :class, :string, default: nil

  defp step_progress(assigns) do
    ~H"""
    <span
      class={["block h-1.5 overflow-hidden rounded-full bg-base-300", @class]}
      aria-hidden="true"
    >
      <span
        class="block h-full"
        style={"width: #{@step.pct}%; background: #{Palette.hex(@step.color)}"}
      ></span>
    </span>
    """
  end

  attr :n, :integer, required: true

  defp marker_dot(assigns) do
    ~H"""
    <span class="grid size-5 shrink-0 place-items-center rounded-full bg-base-content text-xs font-bold text-base-100">
      {@n}
    </span>
    """
  end

  attr :report, :map, required: true

  defp timeline(assigns) do
    assigns =
      assign(assigns,
        pauses: Enum.with_index(assigns.report.pauses, 1),
        ticks: [{0, "0%"}, {25, "-50%"}, {50, "-50%"}, {75, "-50%"}, {100, "-100%"}],
        label: timeline_label(assigns.report)
      )

    ~H"""
    <div role="img" aria-label={@label} class="flex h-8 gap-0.5 sm:h-9">
      <div
        :for={step <- @report.steps}
        class="flex overflow-hidden rounded"
        style={"flex: #{step.planned_ms} 1 0"}
      >
        <div
          class="flex items-center overflow-hidden whitespace-nowrap px-2.5 text-xs font-semibold text-white"
          style={"flex: #{min(step.real_ms, step.planned_ms)} 1 0; background: #{Palette.hex(step.color)}"}
        >
          <span :if={step.planned_ms * 5 >= @report.planned_ms} class="hidden sm:inline">
            {step.name}
          </span>
        </div>
        <div style={"flex: #{step.planned_ms - min(step.real_ms, step.planned_ms)} 1 0; background: #{hatch()}"}>
        </div>
      </div>
    </div>
    <div class="relative h-[72px] sm:h-[68px]" aria-hidden="true">
      <div
        :for={{pause, n} <- @pauses}
        class="absolute top-0 flex flex-col items-center gap-1"
        style={"left: #{pause.pos_ms * 100 / @report.planned_ms}%; transform: translateX(-50%)"}
      >
        <span class="h-2.5 w-0.5 bg-base-content"></span>
        <span class="hidden whitespace-nowrap text-xs font-semibold sm:block">
          Pausa {clock(pause.ms)} · {hms(pause.at)}
        </span>
        <span class="sm:hidden"><.marker_dot n={n} /></span>
      </div>
      <span
        :for={{pct, shift} <- @ticks}
        class={[
          "absolute bottom-0 font-mono text-xs opacity-70",
          pct in [25, 75] && "max-sm:hidden"
        ]}
        style={"left: #{pct}%; transform: translateX(#{shift})"}
      >
        {clock(div(@report.planned_ms * pct, 100))}
      </span>
    </div>
    """
  end

  defp timeline_label(report) do
    "Linha do tempo do plano: #{report.step_count} etapas, #{report.skipped_count} puladas; " <>
      "#{report.pause_count} pausas."
  end
end
