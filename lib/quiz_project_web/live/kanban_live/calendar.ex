defmodule QuizProjectWeb.KanbanLive.Calendar do
  @moduledoc """
  Calendário mensal: instância de hábito e evento aparecem pelo dia marcado
  (`logical_date` — evento independente de já ter sido resolvido ou não, é
  a data real do compromisso); atividade comum presa a item aparece pelo
  `logical_date` enquanto está em aberto e pelo dia em que foi resolvida
  (`resolved_date`) depois, e captura solta só quando resolvida —
  ver `Priorities.list_activities_between/3`. Navega livremente entre
  meses passados e futuros; um dia futuro pode não ter nada resolvido
  ainda, mas mostra os eventos já marcados pra ele.

  Só consulta: sem título clicável, sem editar nada, sem checklist nem
  gerenciar hábito (isso é papel da Tela do dia/`ActivityModal`). A única
  ação daqui é corrigir o desfecho de algo já resolvido — `Priorities.correct_activity_status/3`,
  que não mexe em `resolved_date` nem reabre a atividade, só troca entre
  concluída/não cumprida sem tirá-la do dia em que está.

  Filtro por categoria (`?category=`): mostra só as atividades e logs da
  categoria principal escolhida e, só com o filtro ligado, marca como "dia
  concluído" o dia em que há atividade da categoria e nenhuma ficou
  `:pendente` ou `:nao_cumprida` (descartada não conta). Tarefa avulsa em
  aberto aparece no `logical_date` dela, então segura esse dia aberto até
  ser resolvida (e aí passa para o dia em que foi resolvida).

  "Logs do dia" é uma seção à parte, abaixo das atividades do dia: lista,
  em ordem cronológica reversa, todo evento de histórico (`Priorities.HistoryLog`)
  acontecido naquele dia — de atividade, categoria ou prioridade misturados
  (criação, mudança de coluna, arquivamento, tag, checklist mexido, etc.) —
  independente de a entidade em si aparecer ou não na lista de atividades
  acima (ex: uma atividade só criada hoje, ainda pendente, não aparece nas
  atividades do dia, mas a criação dela aparece no log; categoria e
  prioridade nunca aparecem na lista de atividades, só no log).
  """
  use QuizProjectWeb, :live_view

  alias QuizProject.Priorities
  alias QuizProject.Priorities.Clock
  alias QuizProjectWeb.PrioritiesLive.Components

  @weekday_headers ~w(Seg Ter Qua Qui Sex Sáb Dom)

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assign(socket, page_title: "Calendário", weekday_headers: @weekday_headers)}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    month = parse_month(params["month"]) || Date.beginning_of_month(Clock.today())

    selected_date =
      case parse_date(params["date"]) do
        nil -> if same_month?(month, Clock.today()), do: Clock.today(), else: nil
        date -> date
      end

    categories = Priorities.list_categories(socket.assigns.current_user)

    {:noreply,
     socket
     |> assign(
       month: month,
       selected_date: selected_date,
       categories: categories,
       category_id: parse_category(params["category"], categories)
     )
     |> load_month()}
  end

  @impl true
  def handle_event("correct_status", %{"id" => id, "status" => status}, socket) do
    user = socket.assigns.current_user
    status = String.to_existing_atom(status)

    with {:ok, activity} <- Priorities.get_activity(id, user) do
      Priorities.correct_activity_status(activity, status, user)
    end

    {:noreply, load_month(socket)}
  end

  defp load_month(socket) do
    grid_start = grid_start(socket.assigns.month)
    grid_end = grid_end(socket.assigns.month)

    by_date =
      socket.assigns.current_user
      |> Priorities.list_activities_between(grid_start, grid_end)
      |> Enum.filter(&in_category?(&1, socket.assigns.category_id))
      |> Enum.group_by(&activity_date/1)

    assign(socket,
      weeks: Date.range(grid_start, grid_end) |> Enum.chunk_every(7),
      by_date: by_date,
      selected_activities: Map.get(by_date, socket.assigns.selected_date, []),
      selected_logs:
        load_logs(
          socket.assigns.current_user,
          socket.assigns.selected_date,
          socket.assigns.category_id
        )
    )
  end

  defp load_logs(_user, nil, _category_id), do: []

  defp load_logs(user, date, category_id),
    do: Priorities.list_history_logs_for_date(user, date, category_id)

  defp parse_category(nil, _categories), do: nil

  defp parse_category(id, categories) do
    if Enum.any?(categories, &(&1.id == id)), do: id
  end

  defp in_category?(_activity, nil), do: true
  defp in_category?(activity, category_id), do: activity_category_id(activity) == category_id

  # Categoria principal: a do item da atividade ou, em instância de hábito
  # (que não tem `item_id` próprio), a do item do hábito. Captura solta não
  # tem categoria.
  defp activity_category_id(%{item: %{category_id: id}}), do: id
  defp activity_category_id(%{habit: %{item: %{category_id: id}}}), do: id
  defp activity_category_id(_activity), do: nil

  defp day_complete?(activities) do
    activities != [] and
      not Enum.any?(activities, &(&1.status in [:pendente, :nao_cumprida])) and
      Enum.any?(activities, &(&1.status == :concluida))
  end

  defp selected_date_param(nil), do: %{}
  defp selected_date_param(date), do: %{date: Date.to_iso8601(date)}

  defp calendar_params(month, category_id, extra \\ %{}) do
    base = %{month: month_param(month)}
    base = if category_id, do: Map.put(base, :category, category_id), else: base
    Map.merge(base, extra)
  end

  # `Clock`/`inserted_at` gravam em UTC — mesmo deslocamento fixo de
  # Brasília (ver `QuizProject.Priorities.Clock`) só pra exibir a hora.
  defp local_time(datetime) do
    datetime |> DateTime.add(-3, :hour) |> Calendar.strftime("%H:%M:%S")
  end

  defp activity_date(%{
         habit_id: habit_id,
         kind: kind,
         logical_date: logical_date,
         resolved_date: resolved_date
       }) do
    if habit_id || kind == :evento, do: logical_date, else: resolved_date || logical_date
  end

  defp grid_start(month) do
    start = Date.beginning_of_month(month)
    Date.add(start, -(Date.day_of_week(start) - 1))
  end

  defp grid_end(month) do
    finish = Date.end_of_month(month)
    Date.add(finish, 7 - Date.day_of_week(finish))
  end

  defp same_month?(%Date{year: y, month: m}, %Date{year: y, month: m}), do: true
  defp same_month?(_a, _b), do: false

  defp parse_month(nil), do: nil

  defp parse_month(str) do
    case Date.from_iso8601("#{str}-01") do
      {:ok, date} -> date
      _ -> nil
    end
  end

  defp parse_date(nil), do: nil

  defp parse_date(str) do
    case Date.from_iso8601(str) do
      {:ok, date} -> date
      _ -> nil
    end
  end

  defp month_param(month), do: Calendar.strftime(month, "%Y-%m")

  defp day_summary(activities) do
    %{
      done: Enum.count(activities, &(&1.status == :concluida)),
      not_done: Enum.count(activities, &(&1.status == :nao_cumprida)),
      upcoming: Enum.count(activities, &(&1.kind == :evento and &1.flow != :feito))
    }
  end

  defp weekday_label(date) do
    case Date.day_of_week(date) do
      1 -> "Segunda"
      2 -> "Terça"
      3 -> "Quarta"
      4 -> "Quinta"
      5 -> "Sexta"
      6 -> "Sábado"
      7 -> "Domingo"
    end
  end

  # `Calendar.strftime/2` não traduz `%B` — nomes de mês saem em inglês.
  defp month_label(%Date{month: month, year: year}) do
    name =
      case month do
        1 -> "Janeiro"
        2 -> "Fevereiro"
        3 -> "Março"
        4 -> "Abril"
        5 -> "Maio"
        6 -> "Junho"
        7 -> "Julho"
        8 -> "Agosto"
        9 -> "Setembro"
        10 -> "Outubro"
        11 -> "Novembro"
        12 -> "Dezembro"
      end

    "#{name} de #{year}"
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_user={@current_user}
      loose_captures_count={@loose_captures_count}
      running_plan={@running_plan}
      active_nav={:kanban}
    >
      <div class="space-y-6">
        <div class="border-b border-base-300 pb-4">
          <h1 class="text-2xl font-bold tracking-tight">Calendário</h1>
          <p class="text-sm opacity-70">
            Hábito e evento pelo dia marcado, o resto pelo dia em que foi resolvido — navegue por
            qualquer mês, passado ou futuro. Só consulta: dá pra corrigir se ficou marcado como
            concluída/não cumprida por engano, mais nada.
          </p>
        </div>

        <Components.kanban_sub_nav active={:calendar} />

        <Components.category_filter
          categories={@categories}
          selected_id={@category_id}
          path={~p"/today/calendar"}
          params={calendar_params(@month, nil, selected_date_param(@selected_date))}
        />

        <div class="space-y-4 rounded-3xl border border-base-300 bg-base-100 p-4">
          <div class="flex items-center justify-between gap-3">
            <.link
              patch={
                ~p"/today/calendar?#{calendar_params(Date.add(Date.beginning_of_month(@month), -1), @category_id)}"
              }
              class="btn btn-ghost btn-sm rounded-full"
            >
              <.icon name="hero-chevron-left" class="size-4" />
            </.link>

            <h2 class="text-sm font-bold uppercase tracking-wide opacity-70">
              {month_label(@month)}
            </h2>

            <.link
              patch={
                ~p"/today/calendar?#{calendar_params(Date.add(Date.end_of_month(@month), 1), @category_id)}"
              }
              class="btn btn-ghost btn-sm rounded-full"
            >
              <.icon name="hero-chevron-right" class="size-4" />
            </.link>
          </div>

          <div class="grid grid-cols-7 gap-1 text-center text-xs font-semibold uppercase opacity-50">
            <span :for={label <- @weekday_headers}>{label}</span>
          </div>

          <div class="space-y-1">
            <div :for={week <- @weeks} class="grid grid-cols-7 gap-1">
              <.day_cell
                :for={day <- week}
                day={day}
                month={@month}
                selected?={day == @selected_date}
                summary={day_summary(Map.get(@by_date, day, []))}
                category_id={@category_id}
                complete?={@category_id != nil and day_complete?(Map.get(@by_date, day, []))}
              />
            </div>
          </div>
        </div>

        <div class="space-y-3 rounded-3xl border border-base-300 bg-base-100 p-4">
          <h2 class="text-sm font-bold uppercase tracking-wide opacity-60">
            {if @selected_date,
              do: "#{weekday_label(@selected_date)} — #{Calendar.strftime(@selected_date, "%d/%m")}",
              else: "Nenhum dia selecionado"}
            <span
              :if={@category_id && day_complete?(@selected_activities)}
              id="calendar-day-complete"
              class="ml-2 rounded-full bg-success/15 px-2 py-0.5 text-xs font-bold normal-case text-success"
            >
              Dia concluído
            </span>
          </h2>

          <p :if={is_nil(@selected_date)} class="text-sm opacity-50">
            Escolha um dia no calendário.
          </p>

          <p :if={@selected_date && @selected_activities == []} class="text-sm opacity-50">
            Nada registrado nesse dia.
          </p>

          <div
            :if={@selected_activities != []}
            id="calendar-day-activities"
            class="grid grid-cols-1 gap-2 sm:grid-cols-2"
          >
            <Components.activity_card
              :for={activity <- @selected_activities}
              activity={activity}
              clickable_title?={false}
            >
              <:actions :if={activity.flow == :feito}>
                <.correct_status_buttons activity={activity} />
              </:actions>
            </Components.activity_card>
          </div>
        </div>

        <div :if={@selected_date} class="space-y-3 rounded-3xl border border-base-300 bg-base-100 p-4">
          <h2 class="text-sm font-bold uppercase tracking-wide opacity-60">Logs do dia</h2>

          <p :if={@selected_logs == []} class="text-sm opacity-50">
            Nada aconteceu nesse dia.
          </p>

          <ul :if={@selected_logs != []} id="calendar-day-logs" class="space-y-2">
            <li :for={log <- @selected_logs} class="flex items-baseline gap-2 text-sm">
              <span class="shrink-0 opacity-40">•</span>
              <span class="shrink-0 font-mono text-xs opacity-50">{local_time(log.inserted_at)}</span>
              <span class="opacity-90">{log.message}</span>
            </li>
          </ul>
        </div>
      </div>
    </Layouts.app>
    """
  end

  attr :activity, :map, required: true

  defp correct_status_buttons(assigns) do
    ~H"""
    <button
      type="button"
      phx-click="correct_status"
      phx-value-id={@activity.id}
      phx-value-status="concluida"
      class={[
        "btn btn-xs rounded-full",
        if(@activity.status == :concluida, do: "btn-success", else: "btn-ghost")
      ]}
    >
      <.icon name="hero-check" class="size-3.5" /> Concluída
    </button>
    <button
      type="button"
      phx-click="correct_status"
      phx-value-id={@activity.id}
      phx-value-status="nao_cumprida"
      class={[
        "btn btn-xs rounded-full",
        if(@activity.status == :nao_cumprida, do: "btn-warning", else: "btn-ghost")
      ]}
    >
      <.icon name="hero-x-mark" class="size-3.5" /> Não cumprida
    </button>
    """
  end

  attr :day, :any, required: true
  attr :month, :any, required: true
  attr :selected?, :boolean, required: true
  attr :summary, :map, required: true
  attr :category_id, :any, default: nil
  attr :complete?, :boolean, default: false

  defp day_cell(assigns) do
    assigns = assign(assigns, :outside_month?, assigns.day.month != assigns.month.month)

    ~H"""
    <.link
      id={"calendar-day-#{Date.to_iso8601(@day)}"}
      patch={
        ~p"/today/calendar?#{calendar_params(@month, @category_id, %{date: Date.to_iso8601(@day)})}"
      }
      data-complete={to_string(@complete?)}
      class={[
        "flex flex-col items-center gap-0.5 rounded-xl border p-1.5 text-xs transition",
        @selected? && "border-primary bg-primary/10",
        !@selected? && !@complete? && "border-transparent hover:border-base-300",
        !@selected? && @complete? && "border-success/50 bg-success/10",
        @outside_month? && "opacity-40"
      ]}
    >
      <span class="font-semibold">{@day.day}</span>
      <span class="flex gap-1">
        <span :if={@summary.done > 0} class="font-bold text-success">✓{@summary.done}</span>
        <span :if={@summary.not_done > 0} class="font-bold text-warning">✗{@summary.not_done}</span>
        <span :if={@summary.upcoming > 0} class="font-bold text-info">•{@summary.upcoming}</span>
      </span>
    </.link>
    """
  end
end
