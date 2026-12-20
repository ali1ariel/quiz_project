defmodule QuizProjectWeb.PlansLive.Index do
  @moduledoc "Lista dos planos de cronômetros do usuário."
  use QuizProjectWeb, :live_view

  alias QuizProject.Plans
  alias QuizProject.Plans.Tree
  import QuizProjectWeb.PlansLive.Components, only: [short: 1]

  @impl true
  def mount(_params, _session, socket) do
    plans = Plans.list_plans("user:#{socket.assigns.current_user.id}")

    {:ok,
     socket
     |> assign(page_title: "Planos de cronômetros")
     |> stream(:plans, plans)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_user={@current_user}
      notifications={@notifications}
      loose_captures_count={@loose_captures_count}
    >
      <div id="plans-index" class="mx-auto max-w-3xl space-y-6">
        <div class="flex items-end justify-between gap-3">
          <div>
            <p class="text-sm font-semibold opacity-70">Cronômetros</p>
            <h1 class="text-3xl font-bold tracking-tight">Planos</h1>
          </div>
          <.link
            id="plan-new"
            navigate={~p"/plans/new"}
            class="inline-flex h-11 items-center gap-2 rounded-xl bg-primary px-5 text-sm font-semibold text-primary-content shadow-sm transition hover:opacity-90"
          >
            <.icon name="hero-plus" class="size-4" /> Novo plano
          </.link>
        </div>

        <div id="plans" phx-update="stream" class="space-y-3">
          <p
            id="plans-empty"
            class="hidden rounded-2xl border border-dashed border-base-300 p-8 text-center text-sm opacity-70 only:block"
          >
            Nenhum plano ainda. Crie o primeiro para montar uma sequência de cronômetros.
          </p>
          <.link
            :for={{id, plan} <- @streams.plans}
            id={id}
            navigate={~p"/plans/#{plan.id}"}
            class="flex items-center justify-between gap-4 rounded-2xl border border-base-300 bg-base-100 px-5 py-4 shadow-sm transition hover:-translate-y-0.5 hover:shadow-md"
          >
            <div class="min-w-0">
              <p class="truncate font-semibold">
                {plan.name}
                <span
                  :if={plan.template}
                  class="ml-2 rounded-full border border-base-300 bg-base-200 px-2 py-0.5 align-middle text-[0.65rem] font-semibold uppercase tracking-wide opacity-80"
                >
                  Template
                </span>
              </p>
              <p :if={plan.description} class="truncate text-sm opacity-70">{plan.description}</p>
              <p class="mt-1 text-xs opacity-70">
                {Tree.timer_count(plan.tree)} cronômetros · {Tree.step_count(plan.tree)} etapas
              </p>
            </div>
            <span class="font-mono text-xl font-semibold tabular-nums">
              {short(Tree.duration_ms(plan.tree))}
            </span>
          </.link>
        </div>
      </div>
    </Layouts.app>
    """
  end
end
