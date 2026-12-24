defmodule QuizProjectWeb.PlansLive.Show do
  @moduledoc """
  Visualização de um plano salvo: só leitura. Sem alças, steppers, menus nem
  botões de adicionar; sobra o botão de editar. Recolher blocos e trocar a
  visão da linha do tempo só mudam a leitura.
  """
  use QuizProjectWeb, :live_view

  alias QuizProject.Plans
  alias QuizProject.Plans.TimelineViews
  alias QuizProject.Priorities.ActivityPlans
  alias QuizProject.Routines
  import QuizProjectWeb.PlansLive.Components
  import QuizProjectWeb.PlansLive.ViewState

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    with {:ok, plan} <- Plans.get_plan(id),
         true <- plan.owner_key == "user:#{socket.assigns.current_user.id}" do
      {:ok,
       socket
       |> assign(
         page_title: plan.name,
         plan: plan,
         archived?: Plans.archived?(plan),
         nodes: plan.tree,
         tab: "plan",
         routines: [],
         activities: [],
         editing_details?: false,
         selected_id: nil,
         view: TimelineViews.default(),
         views: TimelineViews.all(),
         collapsed: MapSet.new()
       )
       |> put_timeline()}
    else
      _ ->
        {:ok,
         socket
         |> put_flash(:error, "Plano não encontrado.")
         |> push_navigate(to: ~p"/plans")}
    end
  end

  @impl true
  def handle_event("set_tab", %{"tab" => "associations"}, socket) do
    user = socket.assigns.current_user
    plan_id = socket.assigns.plan.id

    {:noreply,
     assign(socket,
       tab: "associations",
       routines: Routines.list_routines_for_plan(plan_id, user),
       activities: ActivityPlans.list_activities(plan_id, user)
     )}
  end

  def handle_event("set_tab", _params, socket), do: {:noreply, assign(socket, tab: "plan")}

  def handle_event("set_view", %{"view" => key}, socket) do
    {:noreply, socket |> assign(view: TimelineViews.fetch_or_default(key)) |> put_timeline()}
  end

  # Nome e descrição são a única coisa que um template aceita mudar.
  def handle_event(
        "edit_details",
        _params,
        %{assigns: %{plan: %{template: true, archived_at: nil}}} = socket
      ),
      do: {:noreply, assign(socket, editing_details?: true)}

  def handle_event("cancel_details", _params, socket),
    do: {:noreply, assign(socket, editing_details?: false)}

  def handle_event(
        "save_details",
        %{"plan" => params},
        %{assigns: %{plan: %{template: true, archived_at: nil}}} = socket
      ) do
    case Plans.update_details(socket.assigns.plan, params) do
      {:ok, plan} ->
        {:noreply,
         socket
         |> assign(plan: plan, page_title: plan.name, editing_details?: false)
         |> put_flash(:info, "Nome e descrição atualizados.")}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, details_error(reason))}
    end
  end

  def handle_event(event, _params, socket) when event in ["edit_details", "save_details"],
    do: {:noreply, socket}

  def handle_event("toggle", %{"id" => id}, socket) do
    collapsed =
      if MapSet.member?(socket.assigns.collapsed, id),
        do: MapSet.delete(socket.assigns.collapsed, id),
        else: MapSet.put(socket.assigns.collapsed, id)

    {:noreply, assign(socket, collapsed: collapsed)}
  end

  defp tab_class(true),
    do: "-mb-px border-b-2 border-primary px-1 py-2.5 text-sm font-semibold text-primary"

  defp tab_class(false),
    do:
      "-mb-px border-b-2 border-transparent px-1 py-2.5 text-sm font-semibold opacity-60 transition hover:opacity-100"

  defp status_label(:pendente), do: "Pendente"
  defp status_label(:concluida), do: "Concluída"
  defp status_label(:nao_cumprida), do: "Não cumprida"
  defp status_label(:descartada), do: "Descartada"

  # Categoria › prioridade da atividade, ou só o que houver.
  defp activity_owner(activity) do
    owner = activity.item || (activity.habit && activity.habit.item)

    case owner do
      nil -> "sem prioridade"
      %{category: %{name: category}, title: title} -> "#{category} › #{title}"
      %{title: title} -> title
    end
  end

  defp details_error(:blank_name), do: "Dê um nome ao template."
  defp details_error(:name_too_long), do: "Nome longo demais."
  defp details_error(:description_too_long), do: "Descrição longa demais."
  defp details_error(_), do: "Não foi possível salvar."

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
      <div id="plan-show" class="mx-auto max-w-5xl space-y-4">
        <div class="flex flex-wrap items-end justify-between gap-4">
          <div class="min-w-0">
            <.link
              navigate={~p"/plans"}
              class="text-sm font-semibold opacity-70 transition hover:opacity-100"
            >
              Cronômetros / Planos
            </.link>
            <h1 id="plan-title" class="mt-1 text-2xl font-bold sm:text-3xl tracking-tight">
              {@plan.name}
              <span
                :if={@plan.template}
                id="plan-template-badge"
                title="Um template nunca pode ser editado nem executado; serve de modelo."
                class="ml-2 inline-block rounded-full border border-base-300 bg-base-200 px-2.5 py-0.5 align-middle text-xs font-semibold uppercase tracking-wide opacity-80"
              >
                Template
              </span>
            </h1>
            <p :if={@plan.description} id="plan-description" class="mt-1 text-sm opacity-70">
              {@plan.description}
            </p>
            <button
              :if={@plan.template and !@archived? and !@editing_details?}
              id="plan-details-edit"
              type="button"
              phx-click="edit_details"
              class="mt-2 text-sm font-semibold text-primary underline-offset-2 hover:underline"
            >
              Editar nome e descrição
            </button>
            <.form
              :if={@plan.template and !@archived? and @editing_details?}
              for={%{}}
              as={:plan}
              id="plan-details-form"
              phx-submit="save_details"
              class="mt-2 flex w-full max-w-xl flex-col gap-2"
            >
              <input
                id="plan-details-name"
                name="plan[name]"
                value={@plan.name}
                maxlength={QuizProject.Plans.Tree.max_name()}
                aria-label="Nome do template"
                autocomplete="off"
                class="h-10 rounded-lg border border-base-300 bg-base-100 px-3 font-semibold"
              />
              <input
                id="plan-details-description"
                name="plan[description]"
                value={@plan.description}
                maxlength={QuizProject.Plans.Tree.max_description()}
                placeholder="Descrição (opcional)"
                aria-label="Descrição do template"
                autocomplete="off"
                class="h-10 rounded-lg border border-base-300 bg-base-100 px-3 text-sm"
              />
              <div class="flex gap-2">
                <button
                  id="plan-details-save"
                  type="submit"
                  class="h-9 rounded-xl bg-primary px-4 text-sm font-semibold text-primary-content transition hover:opacity-90"
                >
                  Salvar
                </button>
                <button
                  id="plan-details-cancel"
                  type="button"
                  phx-click="cancel_details"
                  class="h-9 rounded-xl border border-base-300 px-4 text-sm font-semibold transition hover:bg-base-200"
                >
                  Cancelar
                </button>
              </div>
            </.form>
          </div>
          <div class="flex items-center gap-4">
            <div class="text-right">
              <p class="text-xs font-bold uppercase tracking-[0.08em] opacity-70">Total</p>
              <p id="plan-total" class="font-mono text-2xl font-semibold sm:text-3xl tabular-nums">
                {short(@total_ms)}
              </p>
            </div>
            <a
              id="plan-export"
              href={~p"/plans/#{@plan.id}/export"}
              download
              class="inline-flex h-11 items-center gap-2 rounded-xl border border-base-300 px-5 text-sm font-semibold transition hover:bg-base-200"
            >
              <.icon name="hero-arrow-down-tray" class="size-4" /> Exportar
            </a>
            <.link
              :if={!@plan.template and !@archived?}
              id="plan-run"
              navigate={~p"/plans/#{@plan.id}/run"}
              class="inline-flex h-11 items-center gap-2 rounded-xl border border-primary px-5 text-sm font-semibold text-primary transition hover:bg-primary/10"
            >
              <.icon name="hero-play-solid" class="size-4" /> Executar
            </.link>
            <.link
              :if={!@plan.template and !@archived?}
              id="plan-edit"
              navigate={~p"/plans/#{@plan.id}/edit"}
              class="inline-flex h-11 items-center rounded-xl bg-primary px-6 text-sm font-semibold text-primary-content shadow-sm transition hover:opacity-90"
            >
              Editar plano
            </.link>
          </div>
        </div>

        <p
          :if={@archived?}
          id="plan-archived-note"
          class="rounded-xl border border-dashed border-base-300 px-4 py-3 text-sm opacity-80"
        >
          Plano arquivado: só leitura. Desarquive para editar, executar ou ver o histórico.
        </p>

        <nav id="plan-tabs" class="flex gap-4 border-b border-base-300">
          <button
            id="plan-tab-plan"
            type="button"
            phx-click="set_tab"
            phx-value-tab="plan"
            class={tab_class(@tab == "plan")}
          >
            Plano
          </button>
          <button
            id="plan-tab-associations"
            type="button"
            phx-click="set_tab"
            phx-value-tab="associations"
            class={tab_class(@tab == "associations")}
          >
            Associações
          </button>
        </nav>

        <section :if={@tab == "associations"} id="plan-associations" class="space-y-6">
          <div class="space-y-2">
            <h2 class="text-sm font-bold uppercase tracking-wide opacity-60">Rotinas</h2>
            <p :if={@routines == []} id="plan-routines-empty" class="text-sm opacity-60">
              Nenhuma rotina usa este plano.
            </p>
            <ul :if={@routines != []} id="plan-routines" class="space-y-2">
              <li :for={%{routine: routine, description: description} <- @routines}>
                <.link
                  id={"plan-routine-#{routine.id}"}
                  navigate={~p"/settings/routines/#{routine.id}/edit"}
                  class="block rounded-2xl border border-base-300 px-4 py-3 transition hover:border-primary"
                >
                  <span class="block text-sm font-semibold">{routine.name}</span>
                  <span class="block text-sm opacity-70">{description}</span>
                </.link>
              </li>
            </ul>
          </div>

          <div class="space-y-2">
            <h2 class="text-sm font-bold uppercase tracking-wide opacity-60">Atividades</h2>
            <p :if={@activities == []} id="plan-activities-empty" class="text-sm opacity-60">
              Nenhuma atividade usa este plano.
            </p>
            <ul :if={@activities != []} id="plan-activities" class="space-y-2">
              <li
                :for={activity <- @activities}
                id={"plan-activity-#{activity.id}"}
                class="flex items-center justify-between gap-3 rounded-2xl border border-base-300 px-4 py-3"
              >
                <span class="min-w-0">
                  <span class="block truncate text-sm font-semibold">{activity.title}</span>
                  <span class="block text-xs opacity-60">
                    {Calendar.strftime(activity.logical_date, "%d/%m/%Y")} · {activity_owner(activity)}
                  </span>
                </span>
                <span class="shrink-0 text-xs font-semibold opacity-70">
                  {status_label(activity.status)}
                </span>
              </li>
            </ul>
          </div>
        </section>

        <p :if={@tab == "plan"} id="plan-stats" class="flex flex-wrap gap-x-5 text-sm opacity-80">
          <span><b>{@timer_count}</b> cronômetros</span>
          <span><b>{@block_count}</b> blocos</span>
          <span><b>{@step_count}</b> etapas</span>
        </p>

        <.timeline
          :if={@tab == "plan"}
          views={@views}
          view={@view}
          segments={@segments}
          spans={@spans}
          total_ms={@total_ms}
        />
        <.legend :if={@tab == "plan" and @view.color_from == :timer} steps={@steps} />

        <div
          :if={@tab == "plan"}
          id="plan-tree"
          class="space-y-2.5 rounded-2xl border border-base-300 bg-base-100 p-4 shadow-sm"
        >
          <.read_node :for={node <- @nodes} node={node} collapsed={@collapsed} />
        </div>
      </div>
    </Layouts.app>
    """
  end

  attr :node, :map, required: true
  attr :collapsed, :any, required: true

  defp read_node(%{node: %{"kind" => "block"}} = assigns) do
    assigns = assign(assigns, :open?, not MapSet.member?(assigns.collapsed, assigns.node["id"]))

    ~H"""
    <div
      id={"node-#{@node["id"]}"}
      class="rounded-xl border border-base-300"
      style={block_style(@node["color"])}
    >
      <button
        id={"toggle-#{@node["id"]}"}
        type="button"
        phx-click="toggle"
        phx-value-id={@node["id"]}
        aria-expanded={to_string(@open?)}
        class="flex w-full flex-wrap items-center gap-x-3 gap-y-1 px-4 pt-3 pb-1 text-left"
      >
        <.icon
          name={if(@open?, do: "hero-chevron-down", else: "hero-chevron-right")}
          class="size-3.5 opacity-70"
        />
        <span class="font-semibold">{@node["name"]}</span>
        <.repeat_pill repeat={@node["repeat"]} color={@node["color"]} />
        <span class="text-sm opacity-70">{block_summary(@node)}</span>
      </button>
      <p :if={@node["description"]} class="px-4 pb-2 pl-10 text-sm opacity-70">
        {@node["description"]}
      </p>
      <div :if={@open?} class="mx-4 mb-4 ml-6 space-y-2 border-l-2 border-base-content/15 pl-4 pt-2">
        <.read_node :for={child <- @node["children"]} node={child} collapsed={@collapsed} />
      </div>
      <div :if={!@open?} class="pb-3"></div>
    </div>
    """
  end

  defp read_node(assigns) do
    ~H"""
    <div
      id={"node-#{@node["id"]}"}
      class="flex min-h-[3.1rem] items-center gap-3 rounded-xl border border-base-300 bg-base-100 px-4 py-2"
    >
      <.dot color={@node["color"]} class="size-3" />
      <div class="min-w-0 flex-1">
        <p class="truncate font-semibold">{@node["name"]}</p>
        <p :if={@node["description"]} class="truncate text-xs opacity-70">{@node["description"]}</p>
      </div>
      <span :if={@node["pause_at_end"] == true} title="Pausa ao terminar" class="shrink-0">
        <.icon name="hero-pause-circle-solid" class="size-4 text-primary" />
      </span>
      <span class="font-mono font-semibold tabular-nums">{clock(@node["duration_ms"])}</span>
    </div>
    """
  end
end
