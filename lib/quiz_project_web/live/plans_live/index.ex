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
  alias QuizProject.Plans.Preview
  alias QuizProject.Plans.Sounds
  alias QuizProject.Plans.Transfer
  alias QuizProject.Plans.Tree
  import QuizProjectWeb.PlansLive.ClockParts, only: [history_modal: 1, screen: 1]
  import QuizProjectWeb.PlansLive.IndexParts, only: [card: 1, thumb: 1]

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
       import_open?: false,
       import_errors: [],
       import_text: "",
       import_file: nil,
       import_preview: nil,
       members: Map.new(~w(plans templates), &{&1, MapSet.new()})
     )
     |> allow_upload(:plan_file,
       accept: ~w(.json application/json),
       max_entries: 1,
       max_file_size: 1_000_000,
       auto_upload: true,
       progress: &handle_progress/3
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
       history_open?: false,
       import_open?: false,
       import_errors: [],
       import_text: "",
       import_file: nil,
       import_preview: nil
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

  # -- importar --------------------------------------------------------------

  def handle_event("open_import", _params, socket), do: {:noreply, reset_import(socket, true)}

  def handle_event("close_import", _params, socket) do
    socket =
      Enum.reduce(
        socket.assigns.uploads.plan_file.entries,
        socket,
        &cancel_upload(&2, :plan_file, &1.ref)
      )

    {:noreply, reset_import(socket, false)}
  end

  # Arquivo ainda enviando (ou recusado): só sai da fila.
  def handle_event("cancel_import_file", %{"ref" => ref}, socket),
    do: {:noreply, cancel_upload(socket, :plan_file, ref)}

  # Arquivo já lido: descarta o conteúdo e volta a zona de soltar.
  def handle_event("clear_import_file", _params, socket),
    do: {:noreply, socket |> assign(import_file: nil, import_errors: []) |> put_preview()}

  # Guarda o texto colado (não se perde ao errar) e atualiza a prévia.
  def handle_event("validate_import", params, socket),
    do: {:noreply, socket |> assign(import_text: params["json"] || "") |> put_preview()}

  # O arquivo escolhido tem prioridade sobre o texto colado.
  def handle_event("import", params, socket) do
    socket = socket |> assign(import_text: params["json"] || "") |> put_preview()

    case import_source(socket) do
      nil ->
        {:noreply, assign(socket, import_errors: ["Escolha um arquivo .json ou cole o JSON."])}

      json ->
        finish_import(socket, Transfer.import_json(owner_key(socket), json))
    end
  end

  # -- cronômetro simples ----------------------------------------------------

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

  # Com `auto_upload`, o arquivo sobe assim que é escolhido; ao terminar, o texto
  # é lido na hora (o upload é consumido) para alimentar a prévia.
  defp handle_progress(:plan_file, %{done?: true} = entry, socket) do
    [file] =
      consume_uploaded_entries(socket, :plan_file, fn %{path: path}, _entry ->
        {:ok, %{name: entry.client_name, size: entry.client_size, content: File.read!(path)}}
      end)

    {:noreply, socket |> assign(import_file: file, import_errors: []) |> put_preview()}
  end

  defp handle_progress(:plan_file, _entry, socket), do: {:noreply, socket}

  defp reset_import(socket, open?) do
    socket
    |> assign(import_open?: open?, import_errors: [], import_text: "", import_file: nil)
    |> put_preview()
  end

  defp import_source(%{assigns: %{import_file: %{content: content}}}), do: content

  defp import_source(%{assigns: %{import_text: text}}) do
    case String.trim(text) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  # `nil` = nada escolhido ainda; senão `{:ok, attrs}` ou `{:error, mensagens}`.
  defp put_preview(socket) do
    preview =
      case import_source(socket) do
        nil -> nil
        json -> Transfer.preview_json(owner_key(socket), json)
      end

    assign(socket, import_preview: preview)
  end

  defp finish_import(socket, {:ok, plan}) do
    {:noreply,
     socket
     |> put_flash(:info, "\"#{plan.name}\" importado.")
     |> push_navigate(to: ~p"/plans/#{plan.id}")}
  end

  defp finish_import(socket, {:error, errors}),
    do: {:noreply, assign(socket, import_errors: errors)}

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
      running_plan={@running_plan}
      active_nav={:plans}
    >
      <div id="plans-index" class="mx-auto max-w-6xl space-y-6">
        <%!-- `min-h-11` é a altura do botão "Novo plano": sem ele (cronômetro simples,
             arquivados) o cabeçalho não encolhe e as abas ficam no mesmo lugar. --%>
        <div class="flex min-h-11 flex-wrap items-end justify-between gap-4">
          <h1 class="text-3xl font-bold tracking-tight">Cronômetros</h1>
          <div :if={@tab not in ["clocks", "archived"]} class="flex items-center gap-3">
            <button
              id="plan-import-open"
              type="button"
              phx-click={if(@import_open?, do: "close_import", else: "open_import")}
              aria-expanded={to_string(@import_open?)}
              class="inline-flex h-11 items-center gap-2 rounded-xl border border-base-300 px-5 text-sm font-semibold transition hover:bg-base-200"
            >
              <.icon name="hero-arrow-up-tray" class="size-4" /> Importar
            </button>
            <.link
              id="plan-new"
              navigate={~p"/plans/new"}
              class="inline-flex h-11 items-center gap-2 rounded-xl bg-primary px-5 text-sm font-semibold text-primary-content shadow-sm transition hover:opacity-90"
            >
              <.icon name="hero-plus" class="size-4" /> Novo plano
            </.link>
          </div>
        </div>

        <.form
          :if={@import_open? and @tab not in ["clocks", "archived"]}
          for={%{}}
          id="plan-import-form"
          phx-change="validate_import"
          phx-submit="import"
          class="space-y-4 rounded-2xl border border-base-300 bg-base-100 p-4 shadow-sm"
        >
          <p class="text-sm opacity-80">
            Envie um arquivo .json exportado de um plano (máx. 1 MB) ou cole o JSON. Ele entra
            como um plano novo; a prévia mostra o que será criado.
          </p>
          <div class="flex flex-wrap items-center gap-3">
            <a
              id="plan-import-download-format"
              href={~p"/formato-importacao-cronometros.md"}
              download="formato-importacao-cronometros.md"
              class="inline-flex h-8 items-center gap-1.5 rounded-full border border-base-300 px-3 text-xs font-semibold transition hover:bg-base-200"
            >
              <.icon name="hero-arrow-down-tray" class="size-4" /> Baixar formato para IA
            </a>
            <span class="text-xs opacity-70">
              Envie esse arquivo para a IA de sua preferência: ele traz as regras e exemplos para gerar o plano já no formato aceito.
            </span>
          </div>
          <div class="grid items-start gap-5 lg:grid-cols-2">
            <div class="min-w-0 space-y-3">
              <%!-- O input fica dentro do label (invisível, mas focável por teclado): clicar em
               qualquer ponto da zona abre o seletor, e soltar um arquivo nela também envia.
               Com um arquivo escolhido, o label some (o input continua no form) e entra o chip. --%>
              <label
                id="plan-import-drop"
                phx-drop-target={@uploads.plan_file.ref}
                class={[
                  "group flex cursor-pointer flex-col items-center gap-2 rounded-2xl border-2 border-dashed border-base-300 bg-base-200/40 px-4 py-7 text-center transition",
                  "hover:border-primary/60 hover:bg-base-200 focus-within:border-primary focus-within:ring-2 focus-within:ring-primary/30",
                  "[&.phx-drop-target-active]:border-primary [&.phx-drop-target-active]:bg-primary/10",
                  (@uploads.plan_file.entries != [] or @import_file != nil) && "hidden"
                ]}
              >
                <span class="grid size-11 place-items-center rounded-full bg-base-100 shadow-sm ring-1 ring-base-300 transition group-hover:text-primary">
                  <.icon name="hero-arrow-up-tray" class="size-5" />
                </span>
                <span class="text-sm font-semibold">
                  Arraste o arquivo aqui ou
                  <span class="text-primary underline-offset-2 group-hover:underline">escolha do computador</span>
                </span>
                <span class="text-xs opacity-60">Arquivo .json de um plano, até 1 MB</span>
                <.live_file_input upload={@uploads.plan_file} class="sr-only" />
              </label>

              <div
                :if={@import_file}
                id="plan-import-file"
                class="flex items-center gap-3 rounded-2xl border border-base-300 bg-base-200/40 px-4 py-3"
              >
                <span class="grid size-10 shrink-0 place-items-center rounded-xl bg-primary/10 text-primary">
                  <.icon name="hero-document-text" class="size-5" />
                </span>
                <div class="min-w-0 flex-1">
                  <p class="truncate text-sm font-semibold">{@import_file.name}</p>
                  <p class="text-xs opacity-60">{file_size(@import_file.size)}</p>
                </div>
                <button
                  id="plan-import-file-remove"
                  type="button"
                  phx-click="clear_import_file"
                  aria-label="Remover arquivo"
                  class="grid size-8 shrink-0 place-items-center rounded-full transition hover:bg-base-300"
                >
                  <.icon name="hero-x-mark" class="size-4" />
                </button>
              </div>

              <div
                :for={entry <- @uploads.plan_file.entries}
                id={"plan-import-file-#{entry.ref}"}
                class="flex items-center gap-3 rounded-2xl border border-base-300 bg-base-200/40 px-4 py-3"
              >
                <span class="grid size-10 shrink-0 place-items-center rounded-xl bg-primary/10 text-primary">
                  <.icon name="hero-document-text" class="size-5" />
                </span>
                <div class="min-w-0 flex-1">
                  <p class="truncate text-sm font-semibold">{entry.client_name}</p>
                  <p class="text-xs opacity-60">{file_size(entry.client_size)}</p>
                  <p
                    :for={error <- upload_errors(@uploads.plan_file, entry)}
                    class="text-xs text-error"
                  >
                    {upload_error_text(error)}
                  </p>
                </div>
                <button
                  id={"plan-import-entry-remove-#{entry.ref}"}
                  type="button"
                  phx-click="cancel_import_file"
                  phx-value-ref={entry.ref}
                  aria-label="Remover arquivo"
                  class="grid size-8 shrink-0 place-items-center rounded-full transition hover:bg-base-300"
                >
                  <.icon name="hero-x-mark" class="size-4" />
                </button>
              </div>

              <p :for={error <- upload_errors(@uploads.plan_file)} class="text-sm text-error">
                {upload_error_text(error)}
              </p>

              <div class="flex items-center gap-3 text-xs font-semibold uppercase tracking-wide opacity-60">
                <span class="h-px flex-1 bg-base-300"></span>
                ou cole o JSON <span class="h-px flex-1 bg-base-300"></span>
              </div>
              <textarea
                id="plan-import-json"
                name="json"
                rows="8"
                spellcheck="false"
                placeholder={~s({"format": "quiz_project.plan", "version": 1, ...})}
                phx-debounce="300"
                class="w-full rounded-2xl border border-base-300 bg-base-100 p-3 font-mono text-xs leading-5 transition placeholder:opacity-50 focus:border-primary focus:outline-none focus:ring-2 focus:ring-primary/30"
              >{@import_text}</textarea>
            </div>

            <.import_preview preview={@import_preview} />
          </div>
          <ul
            :if={@import_errors != [] and not match?({:error, _}, @import_preview)}
            id="plan-import-errors"
            class="list-inside list-disc text-sm text-error"
          >
            <li :for={error <- @import_errors}>{error}</li>
          </ul>
          <div class="flex gap-2">
            <button
              id="plan-import-submit"
              type="submit"
              class="h-9 rounded-xl bg-primary px-4 text-sm font-semibold text-primary-content transition hover:opacity-90"
            >
              Importar plano
            </button>
            <button
              id="plan-import-cancel"
              type="button"
              phx-click="close_import"
              class="h-9 rounded-xl border border-base-300 px-4 text-sm font-semibold transition hover:bg-base-200"
            >
              Cancelar
            </button>
          </div>
        </.form>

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

  attr :preview, :any, required: true

  # Prévia do que a importação criaria: nada escolhido, problemas no documento
  # ou o resumo do plano (miniatura, totais e o nome final, que ganha sufixo se
  # já existir um plano igual).
  defp import_preview(%{preview: {:ok, attrs}} = assigns) do
    assigns =
      assign(assigns,
        attrs: attrs,
        thumb: Preview.build(attrs.tree),
        total: Duration.short(Tree.duration_ms(attrs.tree)),
        timers: Tree.timer_count(attrs.tree),
        steps: Tree.step_count(attrs.tree)
      )

    ~H"""
    <section id="plan-import-preview" class="min-w-0 space-y-3">
      <p class="text-xs font-bold uppercase tracking-[0.08em] opacity-70">Prévia</p>
      <div aria-hidden="true" class="h-[184px] overflow-hidden rounded-2xl bg-base-200 p-3">
        <.thumb preview={@thumb} />
      </div>
      <div class="space-y-0.5">
        <div class="flex items-baseline justify-between gap-2.5">
          <span id="plan-import-preview-name" class="truncate font-semibold">{@attrs.name}</span>
          <span class="shrink-0 font-mono text-sm font-semibold tabular-nums">{@total}</span>
        </div>
        <p
          :if={@attrs.name != @attrs.original_name}
          id="plan-import-preview-renamed"
          class="text-xs opacity-70"
        >
          Já existe um plano "{@attrs.original_name}"; este entra com o nome acima.
        </p>
        <p :if={@attrs.description} class="line-clamp-2 text-xs opacity-70">{@attrs.description}</p>
        <p class="text-xs opacity-70">{@timers} cronômetros · {@steps} etapas</p>
      </div>
    </section>
    """
  end

  defp import_preview(%{preview: {:error, errors}} = assigns) do
    assigns = assign(assigns, :errors, errors)

    ~H"""
    <section
      id="plan-import-preview"
      class="min-w-0 space-y-2 rounded-2xl border border-error/40 bg-error/5 p-4"
    >
      <p class="text-sm font-semibold text-error">Não dá para importar assim</p>
      <ul id="plan-import-errors" class="list-inside list-disc text-sm text-error">
        <li :for={error <- @errors}>{error}</li>
      </ul>
    </section>
    """
  end

  defp import_preview(assigns) do
    ~H"""
    <section
      id="plan-import-preview"
      class="grid min-h-[12rem] place-items-center rounded-2xl border border-dashed border-base-300 p-6 text-center text-sm opacity-60"
    >
      A prévia do plano aparece aqui quando você escolher um arquivo ou colar o JSON.
    </section>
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

  defp file_size(bytes) when bytes < 1024, do: "#{bytes} B"
  defp file_size(bytes), do: "#{Float.round(bytes / 1024, 1)} KB"

  defp upload_error_text(:too_large), do: "Arquivo grande demais (máx. 1 MB)."
  defp upload_error_text(:not_accepted), do: "Só arquivos .json."
  defp upload_error_text(_), do: "Não foi possível enviar o arquivo."

  defp empty_text("plans"),
    do: "Nenhum plano ainda. Crie o primeiro para montar uma sequência de cronômetros."

  defp empty_text("templates"), do: "Nenhum template ainda."
  defp empty_text("archived"), do: "Nenhum plano arquivado."
end
