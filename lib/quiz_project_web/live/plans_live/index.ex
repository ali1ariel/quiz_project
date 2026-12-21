defmodule QuizProjectWeb.PlansLive.Index do
  @moduledoc """
  Listagem de cronômetros do usuário em três abas (`?tab=`): planos, templates
  e o cronômetro simples. Planos e templates aparecem como cards com miniatura;
  a aba do cronômetro simples abre direto no cronômetro do usuário (um só,
  sincronizado entre aparelhos), pronto para configurar e iniciar.
  """
  use QuizProjectWeb, :live_view

  alias QuizProject.Clocks
  alias QuizProject.Plans
  alias QuizProject.Plans.Duration
  alias QuizProject.Plans.Notifier, as: PlansNotifier
  alias QuizProject.Plans.Palette
  alias QuizProject.Plans.Sounds
  import QuizProjectWeb.PlansLive.ClockParts, only: [history_modal: 1, screen: 1]
  import QuizProjectWeb.PlansLive.IndexParts, only: [card: 1]

  # A aba "archived" fica encostada à direita da barra.
  @tabs ~w(plans templates clocks archived)

  @impl true
  def mount(_params, _session, socket) do
    # A lista acompanha o que outros aparelhos da conta criam ou salvam.
    if connected?(socket), do: PlansNotifier.subscribe(owner_key(socket))

    # Valores iniciais completos: um evento pode chegar antes do `handle_params`.
    {:ok,
     socket
     |> assign(
       page_title: "Cronômetros",
       tab: "plans",
       clock: nil,
       duration_draft: nil,
       focus?: false,
       history_open?: false,
       members: Map.new(~w(plans templates), &{&1, MapSet.new()})
     )
     |> put_counts()
     |> stream(:items, [])
     |> stream(:history, [])}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    tab = if params["tab"] in @tabs, do: params["tab"], else: "plans"

    {templates, plans} =
      socket |> owner_key() |> Plans.list_plans() |> Enum.split_with(& &1.template)

    members =
      Map.new(%{"plans" => plans, "templates" => templates}, fn {key, list} ->
        {key, MapSet.new(list, & &1.id)}
      end)

    lists = %{
      "plans" => plans,
      "templates" => templates,
      "archived" =>
        if(tab == "archived", do: Plans.list_archived_plans(owner_key(socket)), else: [])
    }

    {:noreply,
     socket
     |> assign(
       tab: tab,
       members: members,
       duration_draft: nil,
       focus?: false,
       history_open?: false
     )
     |> put_counts()
     |> load_clock(tab)
     |> stream(:items, Map.get(lists, tab, []), reset: true)}
  end

  # Só a aba do cronômetro carrega (e, na primeira vez, cria) o cronômetro e
  # passa a ouvir as mudanças dele vindas de qualquer aparelho.
  defp load_clock(socket, "clocks") do
    {:ok, clock} = Clocks.current(owner_key(socket))

    if connected?(socket) and socket.assigns.clock == nil, do: Clocks.subscribe(clock.id)
    assign(socket, clock: clock)
  end

  defp load_clock(socket, _tab), do: socket

  # Plano criado ou salvo em outro aparelho.
  @impl true
  def handle_info({:plan_saved, plan}, socket) do
    key = if plan.template, do: "templates", else: "plans"
    socket = socket |> track(key, plan.id) |> put_counts()

    # Na tela de arquivados, "salvo" é um plano que voltou (desarquivado em outro aparelho).
    case socket.assigns.tab do
      ^key -> {:noreply, stream_insert(socket, :items, plan, at: 0)}
      "archived" -> {:noreply, stream_delete(socket, :items, plan)}
      _ -> {:noreply, socket}
    end
  end

  # Plano arquivado neste ou em outro aparelho.
  def handle_info({:plan_archived, plan}, socket), do: {:noreply, drop_plan(socket, plan)}

  def handle_info({:clock_updated, snapshot}, socket) do
    case socket.assigns.clock do
      %{id: id} when id == snapshot.id ->
        {:noreply, assign(socket, clock: snapshot, duration_draft: nil)}

      _ ->
        {:noreply, socket}
    end
  end

  # -- planos ----------------------------------------------------------------

  @impl true
  def handle_event("archive", %{"id" => id}, socket) do
    with {:ok, plan} <- Plans.get_plan(id),
         true <- plan.owner_key == owner_key(socket),
         {:ok, archived} <- Plans.archive_plan(plan) do
      {:noreply,
       socket
       |> drop_plan(archived)
       |> put_flash(:info, "\"#{archived.name}\" foi arquivado.")}
    else
      _ -> {:noreply, put_flash(socket, :error, "Não foi possível arquivar o plano.")}
    end
  end

  def handle_event("unarchive", %{"id" => id}, socket) do
    with {:ok, plan} <- Plans.get_plan(id),
         true <- plan.owner_key == owner_key(socket),
         {:ok, restored} <- Plans.unarchive_plan(plan) do
      {:noreply,
       socket
       |> stream_delete(:items, restored)
       |> put_flash(:info, "\"#{restored.name}\" voltou para a lista.")}
    else
      _ -> {:noreply, put_flash(socket, :error, "Não foi possível desarquivar o plano.")}
    end
  end

  # -- cronômetro simples ----------------------------------------------------

  @impl true
  def handle_event("play", _params, socket), do: command(socket, &Clocks.play/1)
  def handle_event("pause", _params, socket), do: command(socket, &Clocks.pause/1)
  def handle_event("reset", _params, socket), do: command(socket, &Clocks.reset/1)

  def handle_event("restart", _params, socket) do
    command(socket, fn id ->
      with {:ok, _} <- Clocks.reset(id), do: Clocks.play(id)
    end)
  end

  # O servidor pode estar uns ms atrás do navegador no fim: ler o contador
  # aplica o fim preguiçoso, persiste e publica para todos os aparelhos.
  def handle_event("sync_clock", _params, %{assigns: %{clock: %{id: id}}} = socket) do
    case Clocks.snapshot(id) do
      {:ok, snapshot} -> {:noreply, assign(socket, clock: snapshot)}
      {:error, _} -> {:noreply, socket}
    end
  end

  # Lê na hora de abrir: o que outro aparelho fez desde a última vez já aparece.
  def handle_event("open_history", _params, socket) do
    sessions = socket |> owner_key() |> Clocks.list_sessions()

    {:noreply,
     socket
     |> assign(history_open?: true)
     |> stream(:history, sessions, reset: true)}
  end

  def handle_event("close_history", _params, socket),
    do: {:noreply, assign(socket, history_open?: false)}

  def handle_event("toggle_focus", _params, socket),
    do: {:noreply, update(socket, :focus?, &(not &1))}

  def handle_event("set_mode", %{"mode" => mode}, socket) when mode in ~w(countdown countup) do
    # Countdown precisa de duração; count-up conta sem limite até o usuário pôr um.
    duration =
      cond do
        mode == "countup" -> nil
        socket.assigns.clock.duration_ms -> socket.assigns.clock.duration_ms
        true -> 300_000
      end

    configure(socket, %{mode: String.to_existing_atom(mode), duration_ms: duration})
  end

  def handle_event("set_color", %{"color" => color}, socket) do
    if Palette.valid?(color), do: configure(socket, %{color: color}), else: {:noreply, socket}
  end

  def handle_event("toggle_countdown", _params, socket),
    do: configure(socket, %{mute_countdown: not socket.assigns.clock.mute_countdown})

  # Um dos campos do formulário mudou (nome, duração ou som).
  def handle_event("configure", %{"clock" => params}, socket) do
    with {:ok, attrs} <- form_attrs(params, socket.assigns.clock) do
      configure(socket, attrs)
    else
      {:invalid_duration, text} -> {:noreply, assign(socket, duration_draft: text)}
    end
  end

  # Quem toca é o navegador; "Sem som" não manda nada.
  def handle_event("preview_sound", _params, socket) do
    case Sounds.playable(socket.assigns.clock.sound) do
      nil -> {:noreply, socket}
      id -> {:noreply, push_event(socket, "play_sound", %{id: id})}
    end
  end

  defp configure(socket, attrs) do
    case Clocks.configure(socket.assigns.clock.id, attrs) do
      {:ok, snapshot} ->
        {:noreply, assign(socket, clock: snapshot, duration_draft: nil)}

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Não foi possível salvar a configuração.")}
    end
  end

  defp command(socket, fun) do
    case fun.(socket.assigns.clock.id) do
      {:ok, snapshot} -> {:noreply, assign(socket, clock: snapshot, focus?: false)}
      {:error, _reason} -> {:noreply, socket}
    end
  end

  # Campos presentes no formulário que mudou. "" no som é o "Padrão" do seletor.
  defp form_attrs(params, clock) do
    attrs =
      params
      |> Map.take(["name", "sound"])
      |> Map.new(fn
        {"sound", ""} -> {:sound, Sounds.defaults()["timer"]}
        {key, value} -> {String.to_existing_atom(key), value}
      end)

    case Map.fetch(params, "duration") do
      :error -> {:ok, attrs}
      {:ok, text} -> put_duration(attrs, text, clock)
    end
  end

  defp put_duration(attrs, text, %{mode: mode}) do
    case {String.trim(text), mode} do
      {"", :countup} -> {:ok, Map.put(attrs, :duration_ms, nil)}
      {trimmed, _mode} -> parse_duration(attrs, trimmed)
    end
  end

  defp parse_duration(attrs, text) do
    case Duration.parse(text) do
      {:ok, ms} when ms > 0 -> {:ok, Map.put(attrs, :duration_ms, ms)}
      _ -> {:invalid_duration, text}
    end
  end

  # -- lista -----------------------------------------------------------------

  defp owner_key(socket), do: "user:#{socket.assigns.current_user.id}"

  defp drop_plan(socket, plan) do
    key = if plan.template, do: "templates", else: "plans"

    socket =
      socket
      |> update(:members, &Map.update!(&1, key, fn ids -> MapSet.delete(ids, plan.id) end))
      |> put_counts()

    case socket.assigns.tab do
      ^key -> stream_delete(socket, :items, plan)
      "archived" -> stream_insert(socket, :items, plan, at: 0)
      _ -> socket
    end
  end

  defp track(socket, key, id),
    do: update(socket, :members, &Map.update!(&1, key, fn ids -> MapSet.put(ids, id) end))

  defp put_counts(socket),
    do:
      assign(socket,
        counts: Map.new(socket.assigns.members, fn {k, ids} -> {k, MapSet.size(ids)} end)
      )

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_user={@current_user}
      notifications={@notifications}
      loose_captures_count={@loose_captures_count}
    >
      <div id="plans-index" class="mx-auto max-w-6xl space-y-6">
        <%!-- `min-h-11` é a altura do botão "Novo plano": sem ele (cronômetro simples,
             arquivados) o cabeçalho não encolhe e as abas ficam no mesmo lugar. --%>
        <div class="flex min-h-11 flex-wrap items-end justify-between gap-4">
          <h1 class="text-3xl font-bold tracking-tight">Cronômetros</h1>
          <.link
            :if={@tab not in ["clocks", "archived"]}
            id="plan-new"
            navigate={~p"/plans/new"}
            class="inline-flex h-11 items-center gap-2 rounded-xl bg-primary px-5 text-sm font-semibold text-primary-content shadow-sm transition hover:opacity-90"
          >
            <.icon name="hero-plus" class="size-4" /> Novo plano
          </.link>
        </div>

        <nav id="plans-tabs" class="flex flex-wrap gap-x-7 border-b border-base-300">
          <.tab id="tab-plans" current={@tab} key="plans" count={@counts["plans"]} label="Planos" />
          <.tab
            id="tab-templates"
            current={@tab}
            key="templates"
            count={@counts["templates"]}
            label="Templates"
          />
          <.tab id="tab-clocks" current={@tab} key="clocks" label="Cronômetro simples" />
          <.tab id="tab-archived" current={@tab} key="archived" label="Arquivados" class="ml-auto" />
        </nav>

        <p :if={@tab == "archived"} id="archived-note" class="text-sm opacity-70">
          Planos arquivados não aparecem nas outras abas. Desarquive para trazer de volta.
        </p>

        <p :if={@tab == "templates"} id="templates-note" class="text-sm opacity-70">
          Templates são modelos: não podem ser editados nem executados, só visualizados.
        </p>

        <.screen
          :if={@tab == "clocks" and @clock}
          clock={@clock}
          duration_text={duration_text(@clock, @duration_draft)}
          duration_error?={@duration_draft != nil}
          focus?={@focus?}
        />

        <.history_modal :if={@tab == "clocks" and @history_open?} rows={@streams.history} />

        <div
          :if={@tab != "clocks"}
          id="items"
          phx-update="stream"
          class="grid grid-cols-[repeat(auto-fill,minmax(16rem,1fr))] items-start gap-5"
        >
          <p
            id="items-empty"
            class="col-span-full hidden rounded-2xl border border-dashed border-base-300 p-8 text-center text-sm opacity-70 only:block"
          >
            {empty_text(@tab)}
          </p>
          <.card
            :for={{id, item} <- @streams.items}
            id={id}
            item={item}
            archived?={@tab == "archived"}
          />
        </div>
      </div>
    </Layouts.app>
    """
  end

  attr :id, :string, required: true
  attr :current, :string, required: true
  attr :key, :string, required: true
  attr :count, :integer, default: nil
  attr :label, :string, required: true
  attr :class, :string, default: nil

  defp tab(assigns) do
    ~H"""
    <.link
      id={@id}
      patch={if(@key == "plans", do: ~p"/plans", else: ~p"/plans?tab=#{@key}")}
      aria-current={if(@key == @current, do: "page", else: "false")}
      class={[
        "-mb-px border-b-2 py-2.5 text-[0.95rem] font-semibold transition",
        if(@key == @current,
          do: "border-primary",
          else: "border-transparent opacity-70 hover:opacity-100"
        ),
        @class
      ]}
    >
      {@label} <span :if={@count} class="ml-1.5 text-xs opacity-70">{@count}</span>
    </.link>
    """
  end

  # Duração inválida digitada fica no campo até a próxima mudança válida.
  defp duration_text(_clock, draft) when is_binary(draft), do: draft
  defp duration_text(%{duration_ms: nil}, _draft), do: ""
  defp duration_text(%{duration_ms: ms}, _draft), do: Duration.clock(ms)

  defp empty_text("plans"),
    do: "Nenhum plano ainda. Crie o primeiro para montar uma sequência de cronômetros."

  defp empty_text("templates"), do: "Nenhum template ainda."
  defp empty_text("archived"), do: "Nenhum plano arquivado."
end
