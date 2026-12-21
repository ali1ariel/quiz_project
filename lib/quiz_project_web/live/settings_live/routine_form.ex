defmodule QuizProjectWeb.SettingsLive.RoutineForm do
  @moduledoc """
  Cadastro e edição de uma rotina (`QuizProject.Routines`): nome, instruções
  em texto livre e a lista de associações (plano, prioridade, categoria,
  livro ou quiz) com a descrição de para que cada uma serve. Associação sem
  alvo é um espaço aberto, preenchido por quem executa a rotina.

  As associações podem ser adicionadas já na criação: ficam numa lista
  provisória (`:pending`) até salvar, e então são gravadas junto com a rotina.
  Na edição elas são gravadas na hora. Salvar ou apagar volta para
  `~p"/settings?tab=routines"`.
  """
  use QuizProjectWeb, :live_view

  alias QuizProject.Routines

  @type_options [
    {"Plano", "plan"},
    {"Prioridade", "priority"},
    {"Categoria", "category"},
    {"Livro", "book"},
    {"Quiz", "quiz"}
  ]

  @type_labels %{
    plan: "Plano",
    priority: "Prioridade",
    category: "Categoria",
    book: "Livro",
    quiz: "Quiz"
  }

  defp routines_url, do: ~p"/settings?tab=routines"

  @impl true
  def mount(%{"id" => id}, _session, %{assigns: %{live_action: :edit}} = socket) do
    case Routines.get_routine(id, socket.assigns.current_user) do
      {:ok, routine} ->
        {:ok,
         socket
         |> assign(page_title: "Editar rotina", routine: routine, pending: [])
         |> assign(routine_form: routine_form(routine))
         |> assign_association_form("plan")}

      {:error, _} ->
        {:ok,
         socket
         |> put_flash(:error, "Rotina não encontrada.")
         |> push_navigate(to: routines_url())}
    end
  end

  def mount(_params, _session, %{assigns: %{live_action: :new}} = socket) do
    {:ok,
     socket
     |> assign(page_title: "Nova rotina", routine: nil, pending: [])
     |> assign(routine_form: routine_form(nil))
     |> assign_association_form("plan")}
  end

  @impl true
  def handle_event("validate", %{"routine" => params}, socket) do
    {:noreply, assign(socket, routine_form: to_form(params, as: :routine))}
  end

  def handle_event("save", %{"routine" => params}, socket) do
    attrs = %{name: String.trim(params["name"] || ""), instructions: params["instructions"] || ""}
    user = socket.assigns.current_user

    result =
      case socket.assigns.routine do
        nil -> Routines.create_routine(user, attrs)
        routine -> Routines.update_routine(routine, user, attrs)
      end

    case result do
      {:ok, routine} ->
        failed = if socket.assigns.routine, do: 0, else: save_pending(routine, socket)

        socket =
          if failed == 0,
            do: put_flash(socket, :info, "Rotina salva."),
            else:
              put_flash(
                socket,
                :error,
                "Rotina criada, mas #{failed} associação(ões) não puderam ser adicionadas."
              )

        {:noreply, push_navigate(socket, to: routines_url())}

      {:error, _} ->
        {:noreply,
         put_flash(
           socket,
           :error,
           "Não foi possível salvar. O nome é obrigatório (até 80 caracteres)."
         )}
    end
  end

  def handle_event("delete_routine", _params, socket) do
    case Routines.delete_routine(socket.assigns.routine, socket.assigns.current_user) do
      :ok ->
        {:noreply,
         socket |> put_flash(:info, "Rotina apagada.") |> push_navigate(to: routines_url())}

      _ ->
        {:noreply, put_flash(socket, :error, "Não foi possível apagar a rotina.")}
    end
  end

  def handle_event("association_change", %{"association" => params}, socket) do
    type = params["type"]
    target_changed? = type != socket.assigns.association_type

    socket =
      if target_changed? do
        assign_association_form(socket, type, params["description"] || "")
      else
        assign(socket, association_form: to_form(params, as: :association))
      end

    {:noreply, socket}
  end

  def handle_event("add_association", %{"association" => params}, socket) do
    type = String.to_existing_atom(params["type"])
    target = blank_to_nil(params["target_id"])
    description = String.trim(params["description"] || "")

    case socket.assigns.routine do
      nil -> add_pending(socket, type, target, description, params["type"])
      routine -> add_saved(socket, routine, type, target, description, params["type"])
    end
  end

  def handle_event("remove_association", %{"id" => id}, %{assigns: %{routine: nil}} = socket) do
    {:noreply, update(socket, :pending, &Enum.reject(&1, fn item -> item.id == id end))}
  end

  def handle_event("remove_association", %{"id" => id}, socket) do
    case Routines.remove_association(id, socket.assigns.current_user) do
      :ok -> {:noreply, reload_routine(socket)}
      _ -> {:noreply, put_flash(socket, :error, "Não foi possível remover a associação.")}
    end
  end

  defp add_saved(socket, routine, type, target, description, type_param) do
    attrs = maybe_put_target(%{type: type, description: description}, type, target)

    case Routines.add_association(routine, socket.assigns.current_user, attrs) do
      {:ok, _association} ->
        {:noreply, socket |> reload_routine() |> assign_association_form(type_param)}

      {:error, _} ->
        {:noreply, association_error(socket)}
    end
  end

  # Rotina ainda não salva: a associação fica só na lista provisória. Só a
  # descrição é checada aqui; o alvo é validado (dono) quando a rotina é salva.
  defp add_pending(socket, type, target, description, type_param) do
    if description == "" or String.length(description) > 200 do
      {:noreply, association_error(socket)}
    else
      label =
        Enum.find_value(socket.assigns.target_options, fn {name, id} -> id == target && name end)

      item = %{
        id: "pending-#{System.unique_integer([:positive])}",
        type: type,
        target_id: target,
        target_label: label,
        description: description
      }

      {:noreply,
       socket |> update(:pending, &(&1 ++ [item])) |> assign_association_form(type_param)}
    end
  end

  defp association_error(socket) do
    put_flash(
      socket,
      :error,
      "Não foi possível adicionar. A descrição é obrigatória (até 200 caracteres)."
    )
  end

  # Grava as associações provisórias na rotina recém-criada e devolve quantas
  # falharam.
  defp save_pending(routine, socket) do
    Enum.count(socket.assigns.pending, fn item ->
      attrs =
        maybe_put_target(
          %{type: item.type, description: item.description},
          item.type,
          item.target_id
        )

      match?({:error, _}, Routines.add_association(routine, socket.assigns.current_user, attrs))
    end)
  end

  defp maybe_put_target(attrs, _type, nil), do: attrs
  defp maybe_put_target(attrs, type, id), do: Map.put(attrs, Routines.target_key(type), id)

  defp reload_routine(socket) do
    {:ok, routine} =
      Routines.get_routine(socket.assigns.routine.id, socket.assigns.current_user)

    assign(socket, routine: routine)
  end

  defp assign_association_form(socket, type, description \\ "") do
    options = Routines.target_options(String.to_existing_atom(type), socket.assigns.current_user)

    assign(socket,
      association_type: type,
      target_options: options,
      association_form:
        to_form(%{"type" => type, "target_id" => "", "description" => description},
          as: :association
        )
    )
  end

  defp routine_form(nil), do: to_form(%{"name" => "", "instructions" => ""}, as: :routine)

  defp routine_form(routine),
    do: to_form(%{"name" => routine.name, "instructions" => routine.instructions}, as: :routine)

  defp blank_to_nil(value) when value in [nil, ""], do: nil
  defp blank_to_nil(value), do: value

  defp type_label(type), do: Map.fetch!(@type_labels, type)

  # Lista única para o template: as gravadas (edição) ou as provisórias (nova).
  defp display_associations(%{routine: nil, pending: pending}), do: pending

  defp display_associations(%{routine: routine}) do
    Enum.map(routine.associations, fn association ->
      %{
        id: association.id,
        type: association.type,
        target_label: Routines.target_name(association),
        description: association.description
      }
    end)
  end

  @impl true
  def render(assigns) do
    assigns =
      assigns
      |> assign(:type_options, @type_options)
      |> assign(:associations, display_associations(assigns))

    ~H"""
    <Layouts.app
      flash={@flash}
      current_user={@current_user}
      loose_captures_count={@loose_captures_count}
      running_plan={@running_plan}
      active_nav={:account}
    >
      <div class="space-y-5">
        <.link
          id="back-to-routines"
          navigate={routines_url()}
          class="flex w-fit items-center gap-1 text-xs font-semibold text-primary hover:underline"
        >
          <.icon name="hero-arrow-left" class="size-3" /> Voltar às rotinas
        </.link>

        <div class="border-b border-base-300 pb-4">
          <h1 class="text-2xl font-bold tracking-tight">{@page_title}</h1>
          <p class="text-sm opacity-70">
            Nome, o roteiro em texto livre e o que a rotina usa.
          </p>
        </div>

        <.form
          for={@routine_form}
          id="routine-form"
          phx-change="validate"
          phx-submit="save"
          class="space-y-4"
        >
          <.input field={@routine_form[:name]} type="text" label="Nome" maxlength="80" required />
          <.input
            field={@routine_form[:instructions]}
            type="textarea"
            label="Instruções"
            rows="6"
            maxlength="2000"
            placeholder="O fluxo que quem executar esta rotina deve seguir, em linguagem normal."
          />
          <div class="flex items-center justify-between gap-3">
            <button
              :if={@routine}
              id="delete-routine"
              type="button"
              phx-click="delete_routine"
              data-confirm="Apagar esta rotina e suas associações?"
              class="btn btn-ghost btn-sm rounded-full text-error"
            >
              Apagar rotina
            </button>
            <span :if={!@routine} />
            <button id="save-routine" type="submit" class="btn btn-primary btn-sm rounded-full px-5">
              Salvar
            </button>
          </div>
        </.form>

        <section id="routine-associations" class="space-y-4">
          <h2 class="text-sm font-bold uppercase tracking-wide opacity-60">Associações</h2>

          <p
            :if={@associations == []}
            id="routine-associations-empty"
            class="rounded-2xl border border-dashed border-base-300 px-6 py-8 text-center text-sm opacity-70"
          >
            Nada associado ainda.
          </p>

          <ul :if={@associations != []} id="routine-association-list" class="space-y-2">
            <li
              :for={association <- @associations}
              id={"association-#{association.id}"}
              class="flex items-start gap-3 rounded-2xl border border-base-300 bg-base-100 px-4 py-3"
            >
              <div class="min-w-0 flex-1">
                <p class="text-sm font-semibold">
                  {type_label(association.type)}:
                  <span :if={association.target_label}>
                    {association.target_label}
                  </span>
                  <span :if={!association.target_label} class="opacity-60">
                    espaço aberto
                  </span>
                </p>
                <p class="mt-0.5 text-sm opacity-70">{association.description}</p>
              </div>
              <button
                id={"remove-association-#{association.id}"}
                type="button"
                phx-click="remove_association"
                phx-value-id={association.id}
                class="shrink-0 rounded-full px-3 py-1 text-xs font-semibold text-error transition hover:bg-error/10"
              >
                Remover
              </button>
            </li>
          </ul>

          <.form
            for={@association_form}
            id="association-form"
            phx-change="association_change"
            phx-submit="add_association"
            class="space-y-3 rounded-2xl border border-base-300 bg-base-200 p-4"
          >
            <div class="grid gap-3 sm:grid-cols-2">
              <.input
                field={@association_form[:type]}
                type="select"
                label="Tipo"
                options={@type_options}
              />
              <.input
                field={@association_form[:target_id]}
                type="select"
                label="Qual"
                options={@target_options}
                prompt="Espaço aberto (preencher na hora)"
              />
            </div>
            <.input
              field={@association_form[:description]}
              type="text"
              label="Para que serve"
              maxlength="200"
              placeholder="Ex.: usar para criar os pomodoros do dia"
              required
            />
            <div class="flex justify-end">
              <button
                id="add-association"
                type="submit"
                class="btn btn-primary btn-sm rounded-full px-5"
              >
                Adicionar
              </button>
            </div>
          </.form>
        </section>
      </div>
    </Layouts.app>
    """
  end
end
