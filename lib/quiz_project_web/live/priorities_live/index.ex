defmodule QuizProjectWeb.PrioritiesLive.Index do
  @moduledoc """
  Visão por categoria: cada categoria é uma seção com seus itens ativos,
  formulário inline pra criar categoria/item, e reordenação por
  arrastar-e-soltar (pelo handle do card, ver `Components.draggable/1`).
  """
  use QuizProjectWeb, :live_view

  alias QuizProject.AdaptiveStudy
  alias QuizProject.Priorities
  alias QuizProject.Quizzes
  alias QuizProjectWeb.PrioritiesLive.Components
  alias QuizProjectWeb.PrioritiesLive.ItemModal

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(
       page_title: "Prioridades",
       show_new_category?: false,
       editing_category_id: nil,
       item_form_category_id: nil,
       item_form_type: "manual",
       item_form_expanded?: false,
       add_menu_open?: false,
       categories_sheet_open?: false,
       collapsed_ids: MapSet.new(),
       modal_item_id: nil
     )
     |> load_data()}
  end

  @impl true
  def handle_event("open_item", %{"id" => id}, socket) do
    {:noreply, assign(socket, modal_item_id: id)}
  end

  @impl true
  def handle_event("close_item_modal", _params, socket) do
    {:noreply, socket |> assign(modal_item_id: nil) |> load_data()}
  end

  @impl true
  def handle_event("toggle_new_category", _params, socket) do
    {:noreply,
     socket
     |> assign(add_menu_open?: false, categories_sheet_open?: false)
     |> update(:show_new_category?, &(!&1))}
  end

  @impl true
  def handle_event("toggle_add_menu", _params, socket) do
    {:noreply, update(socket, :add_menu_open?, &(!&1))}
  end

  @impl true
  def handle_event("toggle_categories_sheet", _params, socket) do
    {:noreply, update(socket, :categories_sheet_open?, &(!&1))}
  end

  @impl true
  def handle_event("toggle_collapse", %{"category_id" => id}, socket) do
    collapsed = socket.assigns.collapsed_ids

    collapsed =
      if MapSet.member?(collapsed, id),
        do: MapSet.delete(collapsed, id),
        else: MapSet.put(collapsed, id)

    {:noreply, assign(socket, collapsed_ids: collapsed)}
  end

  @impl true
  def handle_event("toggle_category_hidden", %{"category_id" => id}, socket) do
    user = socket.assigns.current_user

    case Enum.find(socket.assigns.categories, &(&1.id == id)) do
      nil ->
        {:noreply, socket}

      category ->
        {:ok, _} = Priorities.set_category_hidden(category, !category.hidden, user)
        {:noreply, load_data(socket)}
    end
  end

  @impl true
  def handle_event("create_category", params, socket) do
    user = socket.assigns.current_user
    name = params |> Map.get("name", "") |> String.trim()

    if name == "" do
      {:noreply, put_flash(socket, :error, "Dê um nome para a categoria.")}
    else
      attrs = %{
        name: name,
        default_item_store_points: parse_int(params["default_item_store_points"])
      }

      {:ok, _} = Priorities.create_category(user, attrs)

      {:noreply,
       socket
       |> put_flash(:info, "Categoria criada.")
       |> assign(show_new_category?: false)
       |> load_data()}
    end
  end

  @impl true
  def handle_event("toggle_edit_category", %{"category_id" => id}, socket) do
    new_id = if socket.assigns.editing_category_id == id, do: nil, else: id
    {:noreply, assign(socket, editing_category_id: new_id, categories_sheet_open?: false)}
  end

  @impl true
  def handle_event("update_category", %{"category_id" => id} = params, socket) do
    user = socket.assigns.current_user
    category = Enum.find(socket.assigns.categories, &(&1.id == id))
    name = params |> Map.get("name", "") |> String.trim()

    cond do
      is_nil(category) ->
        {:noreply, socket}

      name == "" ->
        {:noreply, put_flash(socket, :error, "Dê um nome para a categoria.")}

      true ->
        attrs = %{
          name: name,
          default_item_store_points: parse_int(params["default_item_store_points"])
        }

        case Priorities.update_category(category, attrs, user) do
          {:ok, updated} ->
            apply_visibility(updated, params["visible"], user)

            {:noreply,
             socket
             |> put_flash(:info, "Categoria atualizada.")
             |> assign(editing_category_id: nil)
             |> load_data()}

          _ ->
            {:noreply, put_flash(socket, :error, "Não foi possível salvar.")}
        end
    end
  end

  @impl true
  def handle_event("toggle_item_form", %{"category_id" => id}, socket) do
    new_id = if socket.assigns.item_form_category_id == id, do: nil, else: id

    {:noreply,
     assign(socket,
       item_form_category_id: new_id,
       item_form_type: "manual",
       item_form_expanded?: false,
       add_menu_open?: false
     )}
  end

  @impl true
  def handle_event("toggle_item_form_expanded", _params, socket) do
    {:noreply, update(socket, :item_form_expanded?, &(!&1))}
  end

  @impl true
  def handle_event("item_form_change", %{"item_type" => type} = params, socket) do
    category_id =
      case Enum.find(socket.assigns.categories, &(&1.id == params["category_id"])) do
        nil -> socket.assigns.item_form_category_id
        category -> category.id
      end

    {:noreply, assign(socket, item_form_type: type, item_form_category_id: category_id)}
  end

  @impl true
  def handle_event("create_item", params, socket) do
    user = socket.assigns.current_user
    category = Enum.find(socket.assigns.categories, &(&1.id == params["category_id"]))

    with true <- not is_nil(category),
         default_points =
           category.default_item_store_points || socket.assigns.point_defaults.item_points,
         {:ok, attrs} <- build_item_attrs(params, default_points),
         {:ok, _item} <- Priorities.create_item(user, category, attrs) do
      {:noreply,
       socket
       |> put_flash(:info, "Item adicionado.")
       |> assign(item_form_category_id: nil, item_form_type: "manual", item_form_expanded?: false)
       |> load_data()}
    else
      _ ->
        {:noreply, put_flash(socket, :error, "Não foi possível criar o item. Confira os campos.")}
    end
  end

  @impl true
  def handle_event("reorder_items", %{"zone_id" => category_id, "ordered_ids" => ids}, socket) do
    reorder(
      Priorities.list_primary_items(category_id),
      ids,
      &Priorities.reposition_item/3,
      socket
    )

    {:noreply, load_data(socket)}
  end

  @impl true
  def handle_event("reorder_categories", %{"ordered_ids" => ids}, socket) do
    reorder(socket.assigns.categories, ids, &Priorities.reposition_category/3, socket)
    {:noreply, load_data(socket)}
  end

  @impl true
  def handle_info({:priorities_flash, kind, message}, socket) do
    {:noreply, put_flash(socket, kind, message)}
  end

  @impl true
  def handle_info({:priorities_item_deleted, _id}, socket) do
    {:noreply,
     socket
     |> put_flash(:info, "Item excluído definitivamente.")
     |> assign(modal_item_id: nil)
     |> load_data()}
  end

  # Recebe a ordem final dos ids que o drag-and-drop já refletiu na tela, e só
  # grava a posição de cada um — o hook `.DropZone` (`Components.drop_zone/1`)
  # é quem decide, no navegador, qual é essa ordem.
  defp reorder(records, ids, reposition_fun, socket) do
    user = socket.assigns.current_user
    by_id = Map.new(records, &{&1.id, &1})

    ids
    |> Enum.with_index()
    |> Enum.each(fn {id, index} ->
      case Map.get(by_id, id) do
        nil -> :ok
        record -> reposition_fun.(record, index, user)
      end
    end)
  end

  # O formulário manda `visible=false` (hidden) e, marcado, `visible=true`;
  # sem o campo (outros chamadores), a visibilidade não muda.
  defp apply_visibility(category, "true", user) when category.hidden,
    do: Priorities.set_category_hidden(category, false, user)

  defp apply_visibility(category, "false", user) when not category.hidden,
    do: Priorities.set_category_hidden(category, true, user)

  defp apply_visibility(_category, _visible, _user), do: :ok

  defp load_data(socket) do
    user = socket.assigns.current_user
    categories = Priorities.list_categories(user)

    sections =
      Enum.map(categories, fn category ->
        {primary, secondary} =
          category.id
          |> Priorities.list_items_by_category()
          |> Enum.split_with(&(&1.category_id == category.id))

        %{
          category: category,
          primary_items: primary,
          secondary_items: secondary,
          total_store_points: Enum.reduce(primary, 0, &(&1.store_points + &2))
        }
      end)

    assign(socket,
      categories: categories,
      sections: sections,
      visible_sections: Enum.reject(sections, & &1.category.hidden),
      books: AdaptiveStudy.list_books(user),
      quizzes: Quizzes.list_created(user),
      point_defaults: Priorities.get_point_defaults(user)
    )
  end

  defp build_item_attrs(params, default_points) do
    with {:ok, item_type} <- parse_item_type(params["item_type"]),
         {:ok, tier} <- parse_tier(params["tier"] || "") do
      base = %{
        item_type: item_type,
        title: String.trim(params["title"] || ""),
        notes: params["notes"] || "",
        store_points: parse_int(params["store_points"]) || default_points,
        tier: tier
      }

      attrs =
        case item_type do
          :book ->
            Map.put(base, :study_material_id, blank_to_nil(params["study_material_id"]))

          :quiz_goal ->
            Map.put(base, :quiz_id, blank_to_nil(params["quiz_id"]))

          :course ->
            Map.merge(base, %{
              course_total_steps: parse_int(params["course_total_steps"]),
              course_access_link: blank_to_nil(params["course_access_link"]),
              course_access_login: blank_to_nil(params["course_access_login"]),
              course_access_password: blank_to_nil(params["course_access_password"])
            })

          _ ->
            base
        end

      {:ok, attrs}
    end
  end

  @item_types ~w(book quiz_goal course checklist manual)

  defp parse_item_type(value) when value in @item_types,
    do: {:ok, String.to_existing_atom(value)}

  defp parse_item_type(_value), do: :error

  @tiers ~w(S A B C D)

  defp parse_tier(""), do: {:ok, nil}
  defp parse_tier(value) when value in @tiers, do: {:ok, String.to_existing_atom(value)}
  defp parse_tier(_value), do: :error

  defp blank_to_nil(nil), do: nil
  defp blank_to_nil(""), do: nil
  defp blank_to_nil(value), do: value

  defp parse_int(nil), do: nil
  defp parse_int(""), do: nil

  defp parse_int(value) do
    case Integer.parse(value) do
      {int, _rest} -> int
      :error -> nil
    end
  end

  defp quiz_name(%{versions: [latest | _]}), do: latest.name || "Quiz sem nome"
  defp quiz_name(_quiz), do: "Quiz sem nome"

  @impl true
  def render(assigns) do
    assigns =
      assigns
      |> assign(:item_type_options, Components.item_type_options())
      |> assign(
        :editing_category,
        Enum.find(assigns.categories, &(&1.id == assigns.editing_category_id))
      )
      |> assign(
        :item_form_category,
        Enum.find(assigns.categories, &(&1.id == assigns.item_form_category_id))
      )
      |> assign(:hidden_count, Enum.count(assigns.categories, & &1.hidden))

    ~H"""
    <Layouts.app
      flash={@flash}
      current_user={@current_user}
      loose_captures_count={@loose_captures_count}
      running_plan={@running_plan}
      active_nav={:priorities}
    >
      <div class="space-y-6">
        <div class="flex flex-wrap items-end justify-between gap-3">
          <div>
            <h1 class="text-2xl font-bold tracking-tight">Prioridades</h1>
            <p class="text-sm opacity-70">
              Categorias e itens que você quer acompanhar ao longo do tempo.
            </p>
          </div>
          <div class="flex items-center gap-2">
            <button
              id="new-category-btn"
              phx-click="toggle_new_category"
              class="btn btn-primary hidden rounded-xl px-5 lg:inline-flex"
            >
              <.icon name="hero-plus" class="size-4" /> Nova categoria
            </button>
            <button
              id="categories-sheet-btn"
              phx-click="toggle_categories_sheet"
              class="btn btn-ghost rounded-xl lg:hidden"
            >
              <.icon name="hero-adjustments-horizontal" class="size-4" /> Categorias
            </button>
            <button
              id="add-menu-btn"
              phx-click="toggle_add_menu"
              class="btn btn-primary btn-square rounded-xl lg:hidden"
              aria-label="Adicionar"
            >
              <.icon name="hero-plus" class="size-5" />
            </button>
          </div>
        </div>

        <Components.sub_nav active={:categories} />

        <%= if @categories == [] do %>
          <div class="rounded-3xl border border-dashed border-base-300 p-10 text-center">
            <.icon name="hero-flag" class="mx-auto size-10 opacity-40" />
            <h2 class="mt-3 text-lg font-bold">Nenhuma categoria ainda</h2>
            <p class="mx-auto mt-1 max-w-md text-sm opacity-70">
              Crie uma categoria — "Livros", "Hábitos", "Cursos" — e comece a adicionar itens.
            </p>
          </div>
        <% else %>
          <div class="lg:grid lg:grid-cols-[13.5rem_minmax(0,1fr)] lg:items-start lg:gap-10">
            <aside id="categories-rail" class="hidden lg:sticky lg:top-6 lg:block">
              <p class="px-2.5 pb-1.5 text-[0.68rem] font-semibold uppercase tracking-widest opacity-60">
                Categorias
              </p>
              <ul class="space-y-0.5">
                <li
                  :for={section <- @sections}
                  class="flex items-center rounded-lg pr-1 transition-colors hover:bg-base-200"
                >
                  <a
                    href={"#category-#{section.category.id}"}
                    class={[
                      "flex min-h-10 min-w-0 flex-1 items-center gap-2.5 px-2.5 text-sm",
                      section.category.hidden && "opacity-50"
                    ]}
                  >
                    <span class={[
                      "size-2 shrink-0 rounded-full",
                      elem(Components.category_colors(section.category.id), 1)
                    ]}></span>
                    <span class="flex-1 truncate">{section.category.name}</span>
                    <span class="text-xs opacity-60">{length(section.primary_items)}</span>
                  </a>
                  <button
                    id={"toggle-hidden-#{section.category.id}"}
                    type="button"
                    phx-click="toggle_category_hidden"
                    phx-value-category_id={section.category.id}
                    aria-pressed={to_string(!section.category.hidden)}
                    aria-label={
                      if section.category.hidden,
                        do: "Mostrar #{section.category.name} na lista",
                        else: "Ocultar #{section.category.name} da lista"
                    }
                    title={
                      if section.category.hidden, do: "Mostrar na lista", else: "Ocultar da lista"
                    }
                    class="grid size-8 shrink-0 place-items-center rounded-lg opacity-60 transition hover:opacity-100"
                  >
                    <.icon
                      name={if section.category.hidden, do: "hero-eye-slash", else: "hero-eye"}
                      class="size-[1.125rem]"
                    />
                  </button>
                </li>
              </ul>
              <p
                :if={@hidden_count > 0}
                id="hidden-categories-note"
                class="mt-2 px-2.5 text-xs opacity-60"
              >
                {@hidden_count} {if @hidden_count == 1,
                  do: "categoria oculta",
                  else: "categorias ocultas"} da lista
              </p>
            </aside>

            <div id="categories-main" class="min-w-0">
              <div
                :if={@visible_sections == []}
                id="all-categories-hidden"
                class="rounded-3xl border border-dashed border-base-300 p-10 text-center"
              >
                <.icon name="hero-eye-slash" class="mx-auto size-9 opacity-40" />
                <h2 class="mt-3 text-lg font-bold">Todas as categorias estão ocultas</h2>
                <p class="mx-auto mt-1 max-w-md text-sm opacity-70">
                  Use o olho ao lado de uma categoria (ou o botão Categorias) para mostrá-la de novo.
                </p>
              </div>

              <Components.drop_zone
                :if={@visible_sections != []}
                id="categories-drop-zone"
                drag_group="categories-list"
                event="reorder_categories"
                handle={true}
                class="space-y-9"
              >
                <Components.draggable
                  :for={section <- @visible_sections}
                  id={"category-#{section.category.id}"}
                  drag_id={section.category.id}
                  handle={true}
                >
                  <section class="scroll-mt-6 space-y-2.5">
                    <div class="flex items-center justify-between gap-3">
                      <div class="flex min-w-0 items-center gap-1.5">
                        <button
                          type="button"
                          phx-click="toggle_collapse"
                          phx-value-category_id={section.category.id}
                          aria-expanded={
                            to_string(!MapSet.member?(@collapsed_ids, section.category.id))
                          }
                          aria-label={"Recolher ou expandir #{section.category.name}"}
                          class="-ml-2 grid size-9 shrink-0 place-items-center rounded-lg opacity-60 transition hover:opacity-100"
                        >
                          <.icon
                            name="hero-chevron-down"
                            class={[
                              "size-4 transition-transform",
                              MapSet.member?(@collapsed_ids, section.category.id) && "-rotate-90"
                            ]}
                          />
                        </button>
                        <span class={[
                          "size-2.5 shrink-0 rounded-full",
                          elem(Components.category_colors(section.category.id), 1)
                        ]}></span>
                        <h2 class="truncate text-lg font-bold">{section.category.name}</h2>
                        <span class="text-xs opacity-60">{length(section.primary_items)}</span>
                        <button
                          type="button"
                          phx-click="toggle_edit_category"
                          phx-value-category_id={section.category.id}
                          class="ml-1 min-h-9 rounded-lg px-2 text-sm opacity-60 transition hover:opacity-100"
                        >
                          Editar
                        </button>
                      </div>
                      <div class="flex shrink-0 items-center gap-3">
                        <span class="flex items-center gap-1 text-xs font-semibold opacity-60">
                          <.icon name="hero-star-solid" class="size-3.5" /> {section.total_store_points}
                        </span>
                        <button
                          phx-click="toggle_item_form"
                          phx-value-category_id={section.category.id}
                          class="btn btn-primary btn-sm rounded-lg"
                          aria-label={"Novo item em #{section.category.name}"}
                        >
                          <.icon name="hero-plus" class="size-3.5" />
                          <span class="max-sm:hidden">Novo item</span>
                        </button>
                      </div>
                    </div>

                    <div :if={!MapSet.member?(@collapsed_ids, section.category.id)} class="space-y-3">
                      <p
                        :if={section.primary_items == []}
                        class="rounded-2xl border border-dashed border-base-300 px-4 py-6 text-center text-sm opacity-60"
                      >
                        Nenhum item ainda.
                      </p>

                      <Components.drop_zone
                        :if={section.primary_items != []}
                        id={"items-drop-zone-#{section.category.id}"}
                        drag_group={"category-items-#{section.category.id}"}
                        event="reorder_items"
                        value={section.category.id}
                        class="divide-y divide-base-300/60 overflow-hidden rounded-2xl border border-base-300 bg-base-200"
                      >
                        <Components.draggable
                          :for={item <- section.primary_items}
                          id={"item-row-#{item.id}"}
                          drag_id={item.id}
                        >
                          <Components.item_row item={item} />
                        </Components.draggable>
                      </Components.drop_zone>

                      <div :if={section.secondary_items != []} class="space-y-2 pt-1">
                        <p class="text-xs font-semibold opacity-50">
                          Também aqui via categoria secundária
                        </p>
                        <div class="divide-y divide-base-300/60 overflow-hidden rounded-2xl border border-base-300 bg-base-200">
                          <Components.item_row
                            :for={item <- section.secondary_items}
                            item={item}
                          />
                        </div>
                      </div>
                    </div>
                  </section>
                </Components.draggable>
              </Components.drop_zone>
            </div>
          </div>
        <% end %>
      </div>

      <Components.dialog
        :if={@add_menu_open?}
        id="add-menu"
        title="Adicionar"
        on_close="toggle_add_menu"
        size="sm"
      >
        <div class="-mx-2 divide-y divide-base-300/60">
          <button
            id="add-menu-category"
            type="button"
            phx-click="toggle_new_category"
            class="flex min-h-[4.25rem] w-full items-center gap-3.5 rounded-xl px-2 text-left transition hover:bg-base-100"
          >
            <span class="grid size-10 shrink-0 place-items-center rounded-xl bg-base-100">
              <.icon name="hero-folder-plus" class="size-5" />
            </span>
            <span>
              <span class="block font-semibold">Nova categoria</span>
              <span class="block text-sm opacity-60">Agrupa prioridades, como Livros ou Cursos</span>
            </span>
          </button>
          <button
            :if={@visible_sections != []}
            id="add-menu-item"
            type="button"
            phx-click="toggle_item_form"
            phx-value-category_id={hd(@visible_sections).category.id}
            class="flex min-h-[4.25rem] w-full items-center gap-3.5 rounded-xl px-2 text-left transition hover:bg-base-100"
          >
            <span class="grid size-10 shrink-0 place-items-center rounded-xl bg-base-100">
              <.icon name="hero-plus" class="size-5" />
            </span>
            <span>
              <span class="block font-semibold">Novo item</span>
              <span class="block text-sm opacity-60">Você escolhe a categoria no próximo passo</span>
            </span>
          </button>
        </div>
      </Components.dialog>

      <Components.dialog
        :if={@categories_sheet_open?}
        id="categories-sheet"
        title="Categorias"
        on_close="toggle_categories_sheet"
        size="sm"
      >
        <Components.drop_zone
          id="categories-sheet-zone"
          drag_group="categories-sheet"
          event="reorder_categories"
          handle={true}
          class="-mx-2"
        >
          <div
            :for={section <- @sections}
            id={"sheet-category-#{section.category.id}"}
            data-drag-id={section.category.id}
            class="flex min-h-14 items-center gap-1 border-b border-base-300/60 bg-base-200"
          >
            <button
              type="button"
              data-drag-handle
              class="grid size-11 shrink-0 cursor-grab touch-none place-items-center opacity-50"
              aria-label={"Arrastar #{section.category.name} para reordenar"}
            >
              <.icon name="hero-bars-2" class="size-4" />
            </button>
            <span class={[
              "flex min-w-0 flex-1 items-center gap-2.5",
              section.category.hidden && "opacity-50"
            ]}>
              <span class={[
                "size-2 shrink-0 rounded-full",
                elem(Components.category_colors(section.category.id), 1)
              ]}></span>
              <span class="truncate font-semibold">{section.category.name}</span>
              <span class="text-xs opacity-60">{length(section.primary_items)}</span>
            </span>
            <button
              type="button"
              phx-click="toggle_edit_category"
              phx-value-category_id={section.category.id}
              class="min-h-11 px-2.5 text-sm font-medium text-primary"
            >
              Editar
            </button>
            <button
              type="button"
              phx-click="toggle_category_hidden"
              phx-value-category_id={section.category.id}
              aria-pressed={to_string(!section.category.hidden)}
              aria-label={
                if section.category.hidden,
                  do: "Mostrar #{section.category.name} na lista",
                  else: "Ocultar #{section.category.name} da lista"
              }
              class="grid size-11 shrink-0 place-items-center"
            >
              <.icon
                name={if section.category.hidden, do: "hero-eye-slash", else: "hero-eye"}
                class="size-5"
              />
            </button>
          </div>
        </Components.drop_zone>
        <p class="text-sm opacity-60">
          O olho mostra ou oculta a categoria na lista. Nada é apagado.
        </p>
        <:footer>
          <button
            type="button"
            phx-click="toggle_new_category"
            class="btn btn-soft h-12 rounded-xl"
          >
            <.icon name="hero-plus" class="size-4" /> Nova categoria
          </button>
        </:footer>
      </Components.dialog>

      <Components.dialog
        :if={@show_new_category?}
        id="new-category-dialog"
        title="Nova categoria"
        on_close="toggle_new_category"
        size="sm"
      >
        <form id="new-category-form" phx-submit="create_category" class="space-y-1">
          <.input
            type="text"
            name="name"
            label="Nome da categoria"
            value=""
            placeholder="Ex: Livros"
            required
          />
          <.input
            type="number"
            name="default_item_store_points"
            label="Pontos padrão das prioridades"
            value=""
            placeholder={"Config. (#{@point_defaults.item_points})"}
            min="0"
          />
          <p class="text-xs opacity-60">Em branco usa o padrão das Configurações.</p>
        </form>
        <:footer>
          <button type="button" phx-click="toggle_new_category" class="btn btn-ghost rounded-xl">
            Cancelar
          </button>
          <button type="submit" form="new-category-form" class="btn btn-primary rounded-xl px-6">
            Criar
          </button>
        </:footer>
      </Components.dialog>

      <Components.dialog
        :if={@editing_category}
        id="edit-category-dialog"
        title="Editar categoria"
        on_close="toggle_edit_category"
        size="sm"
      >
        <:subtitle>{@editing_category.name}</:subtitle>
        <form
          id={"edit-category-form-#{@editing_category.id}"}
          phx-submit="update_category"
          class="space-y-1"
        >
          <input type="hidden" name="category_id" value={@editing_category.id} />
          <.input
            type="text"
            name="name"
            label="Nome da categoria"
            value={@editing_category.name}
            required
          />
          <.input
            type="number"
            name="default_item_store_points"
            label="Pontos padrão das prioridades"
            value={@editing_category.default_item_store_points}
            placeholder={"Config. (#{@point_defaults.item_points})"}
            min="0"
          />
          <input type="hidden" name="visible" value="false" />
          <label class="mt-3 flex min-h-14 cursor-pointer items-center justify-between gap-4 rounded-xl border border-base-300 px-3.5">
            <span>
              <span class="block text-sm font-semibold">Visível na lista</span>
              <span class="block text-xs opacity-60">Oculta a categoria da lista, sem apagar nada.</span>
            </span>
            <input
              type="checkbox"
              name="visible"
              value="true"
              checked={!@editing_category.hidden}
              class="toggle toggle-primary"
            />
          </label>
        </form>
        <:footer>
          <button
            type="button"
            phx-click="toggle_edit_category"
            phx-value-category_id={@editing_category.id}
            class="btn btn-ghost rounded-xl"
          >
            Cancelar
          </button>
          <button
            type="submit"
            form={"edit-category-form-#{@editing_category.id}"}
            class="btn btn-primary rounded-xl px-6"
          >
            Salvar
          </button>
        </:footer>
      </Components.dialog>

      <Components.dialog
        :if={@item_form_category}
        id="new-item-dialog"
        title="Novo item"
        on_close="toggle_item_form"
        size="md"
      >
        <:subtitle>{@item_form_category.name}</:subtitle>
        <form
          id="new-item-form"
          phx-submit="create_item"
          phx-change="item_form_change"
          class="space-y-3"
        >
          <.input
            type="select"
            name="category_id"
            label="Categoria"
            value={@item_form_category.id}
            options={Enum.map(@categories, &{&1.name, &1.id})}
          />

          <fieldset class="space-y-1.5">
            <legend class="mb-1 text-sm font-semibold">Tipo</legend>
            <div class="flex flex-wrap gap-1.5">
              <label
                :for={{label, value} <- @item_type_options}
                class="flex min-h-10 cursor-pointer items-center rounded-lg bg-base-100 px-3.5 text-sm font-semibold transition hover:bg-base-300/60 has-checked:bg-primary has-checked:text-primary-content"
              >
                <input
                  type="radio"
                  name="item_type"
                  value={value}
                  checked={@item_form_type == value}
                  class="hidden"
                />
                {label}
              </label>
            </div>
          </fieldset>

          <.input
            type="text"
            name="title"
            label={
              if @item_form_type == "book",
                do: "Título (opcional — usa o do livro)",
                else: "Título"
            }
            value=""
            required={@item_form_type != "book"}
          />

          <.input
            :if={@item_form_type == "book"}
            type="select"
            name="study_material_id"
            label="Livro"
            value=""
            options={Enum.map(@books, &{&1.title, &1.id})}
            prompt="Escolha um livro"
          />

          <.input
            :if={@item_form_type == "quiz_goal"}
            type="select"
            name="quiz_id"
            label="Quiz"
            value=""
            options={Enum.map(@quizzes, &{quiz_name(&1), &1.id})}
            prompt="Escolha um quiz"
          />

          <.input
            :if={@item_form_type == "course"}
            type="number"
            name="course_total_steps"
            label="Total de etapas (opcional)"
            min="1"
            value=""
          />

          <div :if={@item_form_type == "course"} class="grid grid-cols-1 gap-3 sm:grid-cols-3">
            <.input type="text" name="course_access_link" label="Link de acesso" value="" />
            <.input type="text" name="course_access_login" label="Login" value="" />
            <.input type="text" name="course_access_password" label="Senha" value="" />
          </div>

          <button
            type="button"
            phx-click="toggle_item_form_expanded"
            class="flex min-h-11 items-center gap-1 text-sm font-semibold text-primary"
          >
            <.icon
              name="hero-chevron-right"
              class={["size-3.5 transition-transform", @item_form_expanded? && "rotate-90"]}
            /> Mais opções: notas, pontos e tier
          </button>

          <div :if={@item_form_expanded?} class="space-y-3 border-t border-base-300 pt-3">
            <.input type="textarea" name="notes" label="Notas (opcional)" value="" rows="2" />
            <div class="w-32">
              <.input
                type="number"
                name="store_points"
                label="Pontos"
                value={@item_form_category.default_item_store_points || @point_defaults.item_points}
                min="0"
              />
            </div>
            <fieldset class="space-y-1.5">
              <legend class="mb-1 text-sm font-semibold">Tier</legend>
              <div class="flex flex-wrap gap-1.5">
                <label
                  :for={t <- ["" | ~w(S A B C D)]}
                  class="flex min-h-10 min-w-10 cursor-pointer items-center justify-center rounded-lg bg-base-100 px-3 text-sm font-semibold transition hover:bg-base-300/60 has-checked:bg-primary has-checked:text-primary-content"
                >
                  <input type="radio" name="tier" value={t} checked={t == ""} class="hidden" />
                  {if t == "", do: "Sem tier", else: t}
                </label>
              </div>
            </fieldset>
          </div>
        </form>
        <:footer>
          <button
            type="button"
            phx-click="toggle_item_form"
            class="btn btn-ghost rounded-xl"
            phx-value-category_id={@item_form_category.id}
          >
            Cancelar
          </button>
          <button type="submit" form="new-item-form" class="btn btn-primary rounded-xl px-6">
            Adicionar
          </button>
        </:footer>
      </Components.dialog>

      <.live_component
        :if={@modal_item_id}
        module={ItemModal}
        id={"item-modal-#{@modal_item_id}"}
        item_id={@modal_item_id}
        current_user={@current_user}
        standalone={false}
      />
    </Layouts.app>
    """
  end
end
