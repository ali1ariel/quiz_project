defmodule QuizProjectWeb.PlansLive.Form do
  @moduledoc """
  Criação e edição de um plano: árvore aninhada com a linha do tempo na
  mesma tela. Todo bloco repete; para repetir um cronômetro só, envolva-o em
  um bloco (menu ⋯). Não há countdown/countup para escolher: planos só
  aceitam countdown.
  """
  use QuizProjectWeb, :live_view

  alias QuizProject.Plans
  alias QuizProject.Plans.Duration
  alias QuizProject.Plans.Palette
  alias QuizProject.Plans.Sounds
  alias QuizProject.Plans.TimelineViews
  alias QuizProject.Plans.Tree
  import QuizProjectWeb.PlansLive.Components
  import QuizProjectWeb.PlansLive.EditParts
  import QuizProjectWeb.PlansLive.MobileEditor
  import QuizProjectWeb.PlansLive.ViewState

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    with {:ok, plan} <- Plans.get_plan(id),
         true <- plan.owner_key == owner_key(socket) do
      cond do
        Plans.archived?(plan) ->
          {:ok,
           socket
           |> put_flash(:error, "Plano arquivado não pode ser editado. Desarquive para editar.")
           |> push_navigate(to: ~p"/plans/#{plan.id}")}

        plan.template ->
          {:ok,
           socket
           |> put_flash(:error, "Um template nunca pode ser editado.")
           |> push_navigate(to: ~p"/plans/#{plan.id}")}

        true ->
          {:ok, setup(socket, plan, plan.name, plan.description || "", plan.tree)}
      end
    else
      _ ->
        {:ok,
         socket
         |> put_flash(:error, "Plano não encontrado.")
         |> push_navigate(to: ~p"/plans")}
    end
  end

  # Novo plano a partir de um template (`/plans/new?from=<id>`): a tela é a de plano
  # novo (`plan: nil`), preenchida com uma cópia do template. Tem rascunho próprio
  # (`new-from-<id>`) para não trocar o conteúdo pelo de um rascunho de plano em branco.
  def mount(%{"from" => from_id}, _session, socket) do
    with {:ok, source} <- Plans.get_plan(from_id),
         true <- source.owner_key == owner_key(socket),
         true <- source.template,
         false <- Plans.archived?(source) do
      name = Plans.copy_name(owner_key(socket), source.name)

      {:ok,
       socket
       |> setup(nil, name, source.description || "", source.tree)
       |> assign(
         sounds: source.sounds,
         copy_source: source.id,
         draft_key: "new-from-#{source.id}"
       )}
    else
      _ ->
        {:ok,
         socket
         |> put_flash(:error, "Template não encontrado.")
         |> push_navigate(to: ~p"/plans")}
    end
  end

  def mount(_params, _session, socket), do: {:ok, setup(socket, nil, "", "", [])}

  defp setup(socket, plan, name, description, nodes) do
    socket
    |> assign(
      page_title: if(plan, do: "Editar plano", else: "Novo plano"),
      plan: plan,
      copy_source: nil,
      form: to_form(%{}, as: :plan),
      name: name,
      description: description,
      nodes: nodes,
      sounds: if(plan, do: plan.sounds, else: %{}),
      selected_id: nil,
      mobile?: false,
      draft_key: if(plan, do: plan.id, else: "new"),
      draft_restored?: false,
      duration_drafts: %{},
      view: TimelineViews.default(),
      views: TimelineViews.all(),
      collapsed: MapSet.new(),
      colors: Palette.keys()
    )
    |> put_timeline()
  end

  defp owner_key(socket), do: "user:#{socket.assigns.current_user.id}"

  # -- eventos ---------------------------------------------------------------

  @impl true
  def handle_event("validate", params, socket) do
    plan = params["plan"] || %{}

    socket =
      socket
      |> assign(
        name: plan |> Map.get("name", socket.assigns.name) |> String.slice(0, Tree.max_name()),
        description:
          plan
          |> Map.get("description", socket.assigns.description)
          |> String.slice(0, Tree.max_description())
      )
      |> apply_sounds(params["sounds"])
      |> apply_node_fields(params["nodes"] || %{})

    {:noreply, socket}
  end

  # Salvar plano: grava no plano aberto (ou cria, na tela de novo plano).
  def handle_event("save", _params, socket),
    do: persist(socket, socket.assigns.plan, "Plano salvo.")

  # Salvar como template: só na primeira criação. O plano nasce como modelo e
  # nunca mais é editável.
  def handle_event("save_template", _params, %{assigns: %{plan: nil}} = socket),
    do:
      persist(socket, nil, "Template salvo. Um template nunca pode ser editado.", template: true)

  def handle_event("save_template", _params, socket), do: {:noreply, socket}

  # Criar plano editado: o que está na tela vira um plano novo e o aberto não muda.
  def handle_event("save_copy", _params, socket),
    do: persist(socket, nil, "Plano editado criado. O original continua como estava.", copy: true)

  # Rascunho guardado no navegador (localStorage), devolvido pelo hook quando a
  # tela monta ou reconecta. Só vale se for deste plano, recente e mais novo que
  # o último salvamento; senão é descartado.
  def handle_event("restore_draft", %{"key" => key, "tree" => tree, "at" => at} = draft, socket)
      when is_binary(key) and is_list(tree) and is_integer(at) do
    nodes = Tree.sanitize(tree)
    name = draft |> Map.get("name", "") |> to_string() |> String.slice(0, Tree.max_name())

    description =
      draft
      |> Map.get("description", "")
      |> to_string()
      |> String.slice(0, Tree.max_description())

    # Rascunho de antes dos sons não tem a chave: nesse caso vale o som atual.
    sounds =
      if Map.has_key?(draft, "sounds"),
        do: plan_sounds(draft["sounds"]),
        else: socket.assigns.sounds

    with true <- key == socket.assigns.draft_key,
         true <- draft_fresh?(socket, at),
         :ok <- Tree.validate(nodes),
         true <- {name, description, nodes, sounds} != current_state(socket) do
      {:noreply,
       socket
       |> assign(
         name: name,
         description: description,
         nodes: nodes,
         sounds: sounds,
         selected_id: nil,
         draft_restored?: true
       )
       |> put_timeline()}
    else
      _ -> {:noreply, push_event(socket, "draft_clear", %{key: key})}
    end
  end

  def handle_event("restore_draft", _params, socket), do: {:noreply, socket}

  def handle_event("discard_draft", _params, socket) do
    {name, description, nodes, sounds} = saved_state(socket)

    {:noreply,
     socket
     |> assign(
       name: name,
       description: description,
       nodes: nodes,
       sounds: sounds,
       selected_id: nil,
       draft_restored?: false
     )
     |> put_timeline()
     |> push_event("draft_clear", %{key: socket.assigns.draft_key})}
  end

  # Toca no navegador o som do fim do plano ou o do item: o escolhido nele ou,
  # sem escolha, o padrão da posição que ele ocupa na árvore.
  def handle_event("preview_sound", %{"id" => "plan"}, socket) do
    {:noreply, preview(socket, Sounds.resolve(socket.assigns.sounds)["plan"])}
  end

  def handle_event("preview_sound", %{"id" => id}, socket) do
    case Tree.ancestors(socket.assigns.nodes, id) do
      [] ->
        {:noreply, socket}

      path ->
        node = List.last(path)
        slot = if node["kind"] == "block", do: Sounds.block_slot(length(path)), else: "timer"
        {:noreply, preview(socket, node["sound"] || Sounds.defaults()[slot])}
    end
  end

  def handle_event("set_view", %{"view" => key}, socket) do
    {:noreply, socket |> assign(view: TimelineViews.fetch_or_default(key)) |> put_timeline()}
  end

  def handle_event("viewport", %{"mobile" => mobile?}, socket) when is_boolean(mobile?) do
    {:noreply, assign(socket, mobile?: mobile?)}
  end

  def handle_event("select", %{"id" => id}, socket),
    do: {:noreply, assign(socket, selected_id: id)}

  def handle_event("done", _params, socket), do: {:noreply, assign(socket, selected_id: nil)}

  def handle_event("toggle", %{"id" => id}, socket) do
    collapsed =
      if MapSet.member?(socket.assigns.collapsed, id),
        do: MapSet.delete(socket.assigns.collapsed, id),
        else: MapSet.put(socket.assigns.collapsed, id)

    {:noreply, assign(socket, collapsed: collapsed)}
  end

  def handle_event("add_timer", %{"parent" => parent}, socket) do
    timer = Tree.new_timer(%{"name" => "Cronômetro"})
    nodes = Tree.append(socket.assigns.nodes, blank_to_nil(parent), timer)
    {:noreply, socket |> commit(nodes) |> select_if_added(timer["id"])}
  end

  def handle_event("add_block", %{"parent" => parent}, socket) do
    nodes = Tree.append(socket.assigns.nodes, blank_to_nil(parent), Tree.new_block())
    {:noreply, commit(socket, nodes)}
  end

  def handle_event("wrap", %{"id" => id}, socket),
    do: {:noreply, commit(socket, Tree.wrap(socket.assigns.nodes, id))}

  def handle_event("unwrap", %{"id" => id}, socket),
    do: {:noreply, commit(socket, Tree.unwrap(socket.assigns.nodes, id))}

  def handle_event("duplicate", %{"id" => id}, socket),
    do: {:noreply, commit(socket, Tree.duplicate(socket.assigns.nodes, id))}

  def handle_event("remove", %{"id" => id}, socket),
    do: {:noreply, commit(socket, Tree.remove(socket.assigns.nodes, id))}

  def handle_event("move", %{"id" => id, "dir" => dir}, socket) when dir in ["up", "down"] do
    direction = if dir == "up", do: :up, else: :down
    {:noreply, commit(socket, Tree.move(socket.assigns.nodes, id, direction))}
  end

  def handle_event("repeat", %{"id" => id, "step" => step}, socket) when step in ["inc", "dec"] do
    delta = if step == "inc", do: 1, else: -1
    {:noreply, commit(socket, Tree.bump_repeat(socket.assigns.nodes, id, delta))}
  end

  # Liga/desliga o bip dos 3 últimos segundos do cronômetro; só `true` é guardado.
  def handle_event("toggle_countdown", %{"id" => id}, socket) do
    case Tree.find(socket.assigns.nodes, id) do
      %{"kind" => "timer"} = timer ->
        muted = if timer["mute_countdown"] == true, do: nil, else: true

        {:noreply,
         commit(socket, Tree.put_field(socket.assigns.nodes, id, "mute_countdown", muted))}

      _ ->
        {:noreply, socket}
    end
  end

  # Liga/desliga a pausa automática ao fim do cronômetro; só `true` é guardado.
  def handle_event("toggle_pause_at_end", %{"id" => id}, socket) do
    case Tree.find(socket.assigns.nodes, id) do
      %{"kind" => "timer"} = timer ->
        value = if timer["pause_at_end"] == true, do: nil, else: true

        {:noreply,
         commit(socket, Tree.put_field(socket.assigns.nodes, id, "pause_at_end", value))}

      _ ->
        {:noreply, socket}
    end
  end

  def handle_event("set_color", %{"id" => id, "color" => color}, socket) do
    {:noreply, commit(socket, Tree.put_field(socket.assigns.nodes, id, "color", color))}
  end

  # -- estado ----------------------------------------------------------------

  # `target`: o plano a atualizar, ou `nil` para criar um novo.
  defp persist(socket, target, message, opts \\ []) do
    # Cópia (plano editado ou novo plano vindo de um template): o nome só ganha
    # "- Copia x" se já houver um plano com ele. Recalculado ao salvar, porque o
    # nome pode ter passado a conflitar (ou deixado de) desde que a tela abriu.
    copy? = Keyword.get(opts, :copy, false) or (is_nil(target) and socket.assigns.copy_source)

    attrs = %{
      name:
        if(copy?,
          do: Plans.copy_name(owner_key(socket), socket.assigns.name),
          else: socket.assigns.name
        ),
      description: socket.assigns.description,
      tree: socket.assigns.nodes,
      sounds: socket.assigns.sounds,
      template: Keyword.get(opts, :template, false)
    }

    result =
      case target do
        nil -> Plans.create_plan(owner_key(socket), attrs)
        plan -> Plans.update_plan(plan, attrs)
      end

    case result do
      {:ok, saved} ->
        # O rascunho é do plano aberto: as alterações já foram guardadas (nele ou
        # na cópia), então não devem voltar como "rascunho recuperado".
        {:noreply,
         socket
         |> put_flash(:info, message)
         |> push_event("draft_clear", %{key: socket.assigns.draft_key})
         |> push_navigate(to: ~p"/plans/#{saved.id}")}

      {:error, reason} ->
        {:noreply, put_flash(socket, :error, error_message(reason))}
    end
  end

  # Aplica a nova árvore se couber nos limites; senão mantém a anterior e avisa.
  defp commit(socket, nodes) do
    case Tree.validate(nodes) do
      :ok ->
        socket
        |> assign(nodes: nodes)
        |> drop_stale_selection()
        |> put_timeline()
        |> push_draft()

      {:error, reason} ->
        put_flash(socket, :error, error_message(reason))
    end
  end

  @draft_max_age_ms 7 * 24 * 3_600_000

  defp push_draft(socket) do
    %{draft_key: key, name: name, description: description, nodes: nodes, sounds: sounds} =
      socket.assigns

    push_event(socket, "draft_save", %{
      key: key,
      name: name,
      description: description,
      tree: nodes,
      sounds: sounds,
      at: System.system_time(:millisecond)
    })
  end

  defp current_state(socket) do
    %{name: name, description: description, nodes: nodes, sounds: sounds} = socket.assigns
    {name, description, nodes, sounds}
  end

  defp saved_state(%{assigns: %{plan: nil}}), do: {"", "", [], %{}}

  defp saved_state(%{assigns: %{plan: plan}}) do
    case Plans.get_plan(plan.id) do
      {:ok, fresh} -> {fresh.name, fresh.description || "", fresh.tree, fresh.sounds}
      _ -> {plan.name, plan.description || "", plan.tree, plan.sounds}
    end
  end

  defp draft_fresh?(socket, at) do
    now = System.system_time(:millisecond)
    now - at <= @draft_max_age_ms and last_saved_ms(socket) < at
  end

  defp last_saved_ms(%{assigns: %{plan: nil}} = socket) do
    case Plans.list_plans(owner_key(socket)) do
      [latest | _] -> to_ms(latest.updated_at)
      [] -> 0
    end
  end

  defp last_saved_ms(%{assigns: %{plan: plan}}) do
    case Plans.get_plan(plan.id) do
      {:ok, fresh} -> to_ms(fresh.updated_at)
      _ -> to_ms(plan.updated_at)
    end
  end

  defp to_ms(datetime), do: DateTime.to_unix(datetime, :millisecond)

  defp drop_stale_selection(socket) do
    %{selected_id: id, nodes: nodes} = socket.assigns

    if id && is_nil(Tree.find(nodes, id)),
      do: assign(socket, selected_id: nil),
      else: socket
  end

  defp selected_item(%{selected_id: nil}), do: nil

  defp selected_item(%{selected_id: id, nodes: nodes}) do
    case Tree.find(nodes, id) do
      nil -> nil
      node -> node
    end
  end

  defp select_if_added(socket, id) do
    if Tree.find(socket.assigns.nodes, id), do: assign(socket, selected_id: id), else: socket
  end

  defp apply_node_fields(socket, fields_by_id) do
    {nodes, drafts} =
      Enum.reduce(fields_by_id, {socket.assigns.nodes, socket.assigns.duration_drafts}, fn
        {id, fields}, {nodes, drafts} -> apply_fields(nodes, drafts, id, fields)
      end)

    socket |> assign(duration_drafts: drafts) |> commit(nodes)
  end

  defp apply_fields(nodes, drafts, id, fields) do
    Enum.reduce(fields, {nodes, drafts}, fn
      {"name", text}, {nodes, drafts} ->
        {Tree.put_field(nodes, id, "name", String.slice(text, 0, Tree.max_name())), drafts}

      {"description", text}, {nodes, drafts} ->
        {Tree.put_field(nodes, id, "description", String.slice(text, 0, Tree.max_description())),
         drafts}

      {"sound", sound}, {nodes, drafts} ->
        {Tree.put_field(nodes, id, "sound", if(sound == "", do: nil, else: sound)), drafts}

      {"duration", text}, {nodes, drafts} ->
        case Duration.parse(text) do
          {:ok, ms} -> {Tree.put_field(nodes, id, "duration_ms", ms), Map.delete(drafts, id)}
          :error -> {nodes, Map.put(drafts, id, text)}
        end

      _other, acc ->
        acc
    end)
  end

  # "Sem som" não toca (o botão Ouvir já fica desativado; isto cobre um evento forjado).
  defp preview(socket, sound) do
    case Sounds.playable(sound) do
      nil -> socket
      id -> push_event(socket, "play_sound", %{id: id})
    end
  end

  # Do plano só o fim do plano (os demais sons são campos dos itens da árvore).
  defp apply_sounds(socket, params) when is_map(params),
    do: assign(socket, sounds: plan_sounds(params))

  defp apply_sounds(socket, _params), do: socket

  defp plan_sounds(params), do: params |> Sounds.sanitize() |> Map.take(["plan"])

  defp blank_to_nil(""), do: nil
  defp blank_to_nil(id), do: id

  defp error_message(:archived), do: "Plano arquivado não pode ser editado."
  defp error_message(:blank_name), do: "Dê um nome ao plano e a cada bloco e cronômetro."
  defp error_message(:no_timers), do: "Adicione ao menos um cronômetro."
  defp error_message(:empty_block), do: "Há um bloco vazio. Adicione itens a ele ou remova-o."
  defp error_message(:too_deep), do: "Blocos aninhados demais."

  defp error_message(:too_many_steps),
    do: "O plano passou do limite de #{Tree.max_steps()} etapas."

  defp error_message(:too_long), do: "O plano passou do limite de 24 horas."
  defp error_message(:invalid_duration), do: "Duração inválida (entre 1 segundo e 24 horas)."
  defp error_message(:invalid_color), do: "Cor inválida."
  defp error_message(:invalid_sound), do: "Som inválido."
  defp error_message(:name_too_long), do: "Nome longo demais."
  defp error_message(_), do: "Não foi possível salvar o plano."

  # -- tela ------------------------------------------------------------------

  @impl true
  def render(assigns) do
    assigns = assign(assigns, :selected_item, selected_item(assigns))

    ~H"""
    <Layouts.app
      flash={@flash}
      current_user={@current_user}
      notifications={@notifications}
      loose_captures_count={@loose_captures_count}
      running_plan={@running_plan}
      active_nav={:plans}
    >
      <.form for={@form} id="plan-form" phx-change="validate" phx-submit="save">
        <div
          id="plan-edit"
          phx-hook=".PlanEditor"
          data-draft-key={@draft_key}
          class="mx-auto max-w-5xl space-y-4"
        >
          <div class="flex flex-wrap items-end gap-4">
            <div class="min-w-0 flex-1 basis-64">
              <.link navigate={~p"/plans"} class="text-sm font-semibold opacity-70 hover:opacity-100">
                Cronômetros / Planos / {if(@plan, do: "Editar", else: "Novo")}
              </.link>
              <input
                id="plan-name"
                name="plan[name]"
                value={@name}
                maxlength={Tree.max_name()}
                placeholder="Nome do plano"
                aria-label="Nome do plano"
                autocomplete="off"
                class="mt-1 block w-full border-0 border-b-2 border-base-300 bg-transparent py-1 text-2xl font-bold sm:text-3xl tracking-tight outline-none transition focus:border-primary"
              />
              <input
                id="plan-description"
                name="plan[description]"
                value={@description}
                maxlength={Tree.max_description()}
                placeholder="Descrição do plano (opcional)"
                aria-label="Descrição do plano"
                autocomplete="off"
                class="mt-2 block w-full border-0 bg-transparent py-0.5 text-sm opacity-80 outline-none placeholder:opacity-70 focus:opacity-100"
              />
            </div>
            <div class="text-right">
              <p class="text-xs font-bold uppercase tracking-[0.08em] opacity-70">Total</p>
              <p id="plan-total" class="font-mono text-2xl font-semibold sm:text-3xl tabular-nums">
                {short(@total_ms)}
              </p>
            </div>
            <div class="flex flex-wrap items-center gap-2">
              <button
                :if={@plan}
                id="plan-save-copy"
                type="button"
                phx-click="save_copy"
                class="inline-flex h-11 items-center rounded-xl border border-primary bg-base-100 px-5 text-sm font-semibold text-primary shadow-sm transition hover:bg-primary/10"
              >
                Criar plano editado
              </button>
              <button
                :if={is_nil(@plan)}
                id="plan-save-template"
                type="button"
                phx-click="save_template"
                data-confirm="Um template nunca pode ser editado depois de salvo. Salvar como template?"
                class="inline-flex h-11 items-center rounded-xl border border-primary bg-base-100 px-5 text-sm font-semibold text-primary shadow-sm transition hover:bg-primary/10"
              >
                Salvar como template
              </button>
              <button
                id="plan-save"
                type="submit"
                class="inline-flex h-11 items-center rounded-xl bg-primary px-6 text-sm font-semibold text-primary-content shadow-sm transition hover:opacity-90"
              >
                Salvar plano
              </button>
            </div>
          </div>

          <div
            :if={@draft_restored?}
            id="draft-banner"
            class="flex items-center justify-between gap-3 rounded-xl border border-warning/40 bg-warning/10 px-4 py-2 text-sm"
          >
            <span>Rascunho recuperado: estas alterações ainda não foram salvas.</span>
            <button
              id="draft-discard"
              type="button"
              phx-click="discard_draft"
              class="shrink-0 font-semibold underline"
            >
              Descartar
            </button>
          </div>

          <.timeline
            views={@views}
            view={@view}
            segments={@segments}
            spans={@spans}
            total_ms={@total_ms}
            selected_id={@selected_id}
            selection_note={selection_note(@selected_id, @nodes, @steps)}
          />
          <.legend :if={@view.color_from == :timer} steps={@steps} />

          <div
            :if={!@mobile?}
            id="plan-tree"
            class="space-y-2.5 rounded-2xl border border-base-300 bg-base-100 p-4 shadow-sm"
          >
            <p :if={@nodes == []} id="plan-tree-empty" class="py-2 text-sm opacity-70">
              Plano vazio. Adicione um cronômetro ou um bloco.
            </p>
            <.edit_node
              :for={node <- @nodes}
              node={node}
              selected_id={@selected_id}
              collapsed={@collapsed}
              drafts={@duration_drafts}
              colors={@colors}
            />
            <.add_buttons parent="" sound_value={@sounds["plan"]} />
          </div>

          <.mobile_tree :if={@mobile?} nodes={@nodes} collapsed={@collapsed} colors={@colors} />
          <.item_editor
            :if={@mobile? && @selected_item}
            node={@selected_item}
            drafts={@duration_drafts}
            colors={@colors}
          />

          <script :type={Phoenix.LiveView.ColocatedHook} name=".PlanEditor">
            // Largura (mobile/desktop) e rascunho local: o servidor manda o estado a cada
            // alteração e o navegador o guarda; ao montar ou reconectar (queda, deploy,
            // recarga) o rascunho volta ao servidor, que o valida antes de aplicar.
            const storageKey = (key) => `plan-draft:${key}`

            export default {
              mounted() {
                this.query = window.matchMedia("(min-width: 768px)")
                this.report = () => this.pushEvent("viewport", {mobile: !this.query.matches})
                this.query.addEventListener("change", this.report)

                this.handleEvent("draft_save", (draft) => {
                  try { localStorage.setItem(storageKey(draft.key), JSON.stringify(draft)) } catch (_) {}
                })
                this.handleEvent("play_sound", ({id}) => window.QuizAlarm?.play(id))
                this.handleEvent("draft_clear", ({key}) => {
                  try { localStorage.removeItem(storageKey(key)) } catch (_) {}
                })

                this.report()
                this.restore()
              },
              reconnected() {
                this.report()
                this.restore()
              },
              destroyed() {
                this.query.removeEventListener("change", this.report)
              },
              restore() {
                try {
                  const raw = localStorage.getItem(storageKey(this.el.dataset.draftKey))
                  if (raw) this.pushEvent("restore_draft", JSON.parse(raw))
                } catch (_) {}
              }
            }
          </script>
        </div>
      </.form>
    </Layouts.app>
    """
  end

  attr :node, :map, required: true
  attr :selected_id, :string, default: nil
  attr :collapsed, :any, required: true
  attr :drafts, :map, required: true
  attr :colors, :list, required: true

  defp edit_node(%{node: %{"kind" => "block"}} = assigns) do
    assigns = assign(assigns, :open?, not MapSet.member?(assigns.collapsed, assigns.node["id"]))

    ~H"""
    <div
      id={"node-#{@node["id"]}"}
      class="rounded-xl border border-base-300"
      style={block_style(@node["color"])}
    >
      <div class="flex flex-wrap items-center gap-x-3 gap-y-2 px-4 pt-3 pb-1">
        <button
          id={"toggle-#{@node["id"]}"}
          type="button"
          phx-click="toggle"
          phx-value-id={@node["id"]}
          aria-expanded={to_string(@open?)}
          aria-label="Recolher ou expandir bloco"
          class="grid size-8 place-items-center rounded-lg opacity-70 transition hover:opacity-100"
        >
          <.icon
            name={if(@open?, do: "hero-chevron-down", else: "hero-chevron-right")}
            class="size-3.5"
          />
        </button>
        <input
          id={"name-#{@node["id"]}"}
          name={"nodes[#{@node["id"]}][name]"}
          value={@node["name"]}
          maxlength={Tree.max_name()}
          aria-label="Nome do bloco"
          autocomplete="off"
          class="min-w-0 flex-1 basis-32 border-0 border-b border-transparent bg-transparent py-1 font-semibold outline-none transition focus:border-base-content/30"
        />
        <span class="hidden text-sm opacity-70 lg:inline">{block_summary(@node)}</span>
        <div class="flex items-center gap-1 text-sm">
          <span class="font-semibold">Repetir</span>
          <div class="flex items-center rounded-xl border border-base-300 bg-base-100 p-0.5">
            <button
              id={"repeat-dec-#{@node["id"]}"}
              type="button"
              phx-click="repeat"
              phx-value-id={@node["id"]}
              phx-value-step="dec"
              aria-label="Diminuir repetições"
              class="size-8 rounded-lg transition hover:bg-base-200"
            >
              −
            </button>
            <b id={"repeat-#{@node["id"]}"} class="w-7 text-center tabular-nums">{@node["repeat"]}</b>
            <button
              id={"repeat-inc-#{@node["id"]}"}
              type="button"
              phx-click="repeat"
              phx-value-id={@node["id"]}
              phx-value-step="inc"
              aria-label="Aumentar repetições"
              class="size-8 rounded-lg transition hover:bg-base-200"
            >
              +
            </button>
          </div>
        </div>
        <.node_menu node={@node} colors={@colors} />
      </div>
      <input
        id={"description-#{@node["id"]}"}
        name={"nodes[#{@node["id"]}][description]"}
        value={@node["description"]}
        maxlength={Tree.max_description()}
        placeholder="Descrição (opcional)"
        aria-label="Descrição do bloco"
        autocomplete="off"
        class="mb-2 ml-[3.25rem] block w-[calc(100%-4.5rem)] border-0 bg-transparent py-0.5 text-sm opacity-80 outline-none placeholder:opacity-70 focus:opacity-100"
      />
      <div
        :if={@open?}
        class="mx-4 mb-4 ml-6 space-y-2 border-l-2 border-base-content/15 pl-4 pt-1"
      >
        <.edit_node
          :for={child <- @node["children"]}
          node={child}
          selected_id={@selected_id}
          collapsed={@collapsed}
          drafts={@drafts}
          colors={@colors}
        />
        <.add_buttons parent={@node["id"]} sound_value={@node["sound"]} />
      </div>
      <div :if={!@open?} class="pb-3"></div>
    </div>
    """
  end

  defp edit_node(%{node: %{"id" => id}, selected_id: id} = assigns) do
    ~H"""
    <div
      id={"node-#{@node["id"]}"}
      class="space-y-3 rounded-xl border-2 border-primary bg-primary/5 p-3"
    >
      <.timer_fields node={@node} drafts={@drafts} colors={@colors} />
    </div>
    """
  end

  defp edit_node(assigns) do
    ~H"""
    <div
      id={"node-#{@node["id"]}"}
      class="flex min-h-[3.1rem] items-center gap-1 rounded-xl border border-base-300 bg-base-100 pl-4 pr-2"
    >
      <button
        id={"select-#{@node["id"]}"}
        type="button"
        phx-click="select"
        phx-value-id={@node["id"]}
        class="flex min-w-0 flex-1 items-center gap-3 py-2 text-left"
      >
        <.dot color={@node["color"]} class="size-3" />
        <span class="min-w-0 flex-1">
          <span class="block truncate font-semibold">{@node["name"]}</span>
          <span :if={@node["description"]} class="block truncate text-xs opacity-70">
            {@node["description"]}
          </span>
        </span>
        <span :if={@node["pause_at_end"] == true} title="Pausa ao terminar" class="shrink-0">
          <.icon name="hero-pause-circle-solid" class="size-4 text-primary" />
        </span>
        <span class="font-mono font-semibold tabular-nums">{clock(@node["duration_ms"])}</span>
      </button>
      <.node_menu node={@node} colors={@colors} />
    </div>
    """
  end
end
