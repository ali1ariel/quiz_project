defmodule QuizProjectWeb.Layouts do
  @moduledoc """
  This module holds layouts and related functionality
  used by your application.
  """
  use QuizProjectWeb, :html

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  @doc """
  Renders your app layout.

  This function is typically invoked from every template,
  and it often contains your application menu, sidebar,
  or similar.

  ## Examples

      <Layouts.app flash={@flash}>
        <h1>Content</h1>
      </Layouts.app>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_user, :map, default: nil, doc: "usuário logado, se houver"

  attr :wide, :boolean,
    default: true,
    doc: "usa container largo (padrão); false volta pro estreito"

  attr :sticky_header?, :boolean,
    default: true,
    doc: "falso nas telas que já têm seu próprio header sticky (ex: leitura de conteúdos)"

  attr :active_nav, :atom,
    default: nil,
    doc:
      "destino principal ativo: :quizzes, :contents, :priorities, :kanban, :adaptive_study, :wish_store, :plans, :body_metrics ou :account"

  attr :attempt_started_at, :any,
    default: nil,
    doc: "início da tentativa em andamento; quando presente, exibe o cronômetro na navbar"

  attr :notifications, :list,
    default: [],
    doc: "notificações fixas de execuções em background (assign do hook :notify_attempts)"

  attr :loose_captures_count, :integer,
    default: 0,
    doc: "capturas soltas sem definição (assign do hook :notify_loose_captures)"

  attr :running_plan, :map,
    default: nil,
    doc:
      "execução de plano rodando ou pausada (assign do hook :notify_running_plan); exibe o atalho na navbar"

  slot :inner_block, required: true

  def app(assigns) do
    ~H"""
    <%!-- `min-h-dvh` + coluna flex: o rodapé fica sempre no fim da tela, mesmo
         com pouco conteúdo — cresce com o `<main>` (`flex-1`) e só desce pela
         página de verdade quando o conteúdo passa da viewport. --%>
    <div class="flex min-h-dvh flex-col">
      <header class={[
        "relative flex h-14 shrink-0 items-center gap-3 border-b border-base-300 bg-base-100 px-4 sm:px-6 md:h-16 lg:px-8",
        @sticky_header? && "sticky top-0 z-50"
      ]}>
        <.link navigate={~p"/"} class="flex w-fit shrink-0 items-center gap-2 text-lg font-bold">
          <img src={~p"/images/logo.png"} alt="Quizzes" class="size-8 shrink-0 rounded-full" />
          <span class="md:hidden lg:inline">Quiz<span class="text-primary">zes</span></span>
        </.link>

        <%!-- navegação principal (md+): só texto a partir de xl; abaixo disso, só
             ícones, e apenas o destino ativo mostra o nome. O item ativo continua
             clicável: clicar de novo nele é o atalho para voltar à raiz do menu. --%>
        <nav
          :if={@current_user}
          id="desktop-primary-nav"
          class="absolute left-1/2 hidden -translate-x-1/2 items-center gap-1 md:flex"
          aria-label="Navegação principal"
        >
          <.nav_item
            id="desktop-nav-quizzes"
            navigate={~p"/dashboard"}
            icon="hero-rectangle-stack"
            label="Meus quizzes"
            active?={@active_nav == :quizzes}
            title_active="Voltar para Meus quizzes"
            title_inactive="Criar, editar e acompanhar seus quizzes"
          />
          <.nav_item
            id="desktop-nav-contents"
            navigate={~p"/contents"}
            icon="hero-book-open"
            label="Conteúdos"
            active?={@active_nav == :contents}
            title_active="Voltar para a biblioteca de Conteúdos"
            title_inactive="Sua biblioteca de livros, focada na leitura"
          />
          <.nav_item
            id="desktop-nav-priorities"
            navigate={~p"/priorities"}
            icon="hero-flag"
            label="Prioridades"
            active?={@active_nav == :priorities}
            title_active="Voltar para Prioridades"
            title_inactive="Categorias, itens e evolução pessoal"
          />
          <.nav_item
            id="desktop-nav-kanban"
            navigate={~p"/today"}
            icon="hero-view-columns"
            label="Kanban"
            active?={@active_nav == :kanban}
            title_active="Voltar para o Kanban"
            title_inactive="Raias por prioridade, com o que é hoje"
            badge={@loose_captures_count}
          />
          <.nav_item
            id="desktop-nav-adaptive-study"
            navigate={~p"/study"}
            icon="hero-academic-cap"
            label="Estudo Adaptativo"
            active?={@active_nav == :adaptive_study}
            title_active="Voltar para a lista de Estudo Adaptativo"
            title_inactive="Ingestão e curadoria de materiais de estudo com Mapa Mental"
          />
          <.nav_item
            id="desktop-nav-wish-store"
            navigate={~p"/wish-store"}
            icon="hero-gift"
            label="Wish Store"
            active?={@active_nav == :wish_store}
            title_active="Voltar para a Wish Store"
            title_inactive="Carteira de pontos e recompensas"
          />
          <.nav_item
            id="desktop-nav-plans"
            navigate={~p"/plans"}
            icon="hero-clock"
            label="Cronômetros"
            active?={@active_nav == :plans}
            title_active="Voltar para Cronômetros"
            title_inactive="Planos de cronômetros e cronômetro simples"
          />
          <.nav_item
            id="desktop-nav-body-metrics"
            navigate={~p"/body-metrics/day"}
            icon="hero-heart"
            label="Saúde"
            active?={@active_nav == :body_metrics}
            title_active="Voltar para Saúde"
            title_inactive="Medições do corpo e sua evolução"
          />
        </nav>
        <div class="flex-1"></div>

        <%!-- cronômetro da tentativa (todas as larguras) --%>
        <div
          :if={@attempt_started_at}
          id="attempt-timer"
          phx-hook=".AttemptTimer"
          phx-update="ignore"
          data-elapsed={DateTime.diff(DateTime.utc_now(), @attempt_started_at)}
          class="flex-none"
        >
          <button
            type="button"
            data-timer-toggle
            class="inline-flex h-11 items-center gap-2 rounded-full border border-base-300 px-3 text-sm font-semibold transition hover:border-primary hover:text-primary md:h-10"
            aria-pressed="false"
            aria-label="Mostrar ou ocultar o cronômetro da tentativa"
            title="Cronômetro da tentativa"
          >
            <.icon name="hero-clock" class="size-5" />
            <span data-timer-value class="hidden font-mono tabular-nums">00:00</span>
          </button>
        </div>
        <script :type={Phoenix.LiveView.ColocatedHook} name=".AttemptTimer">
          export default {
            mounted() {
              // Âncora no relógio local a partir do tempo decorrido calculado no
              // servidor, imune a fuso/desvio de relógio do participante.
              this.base = Date.now() - parseInt(this.el.dataset.elapsed, 10) * 1000
              this.value = this.el.querySelector("[data-timer-value]")
              this.toggle = this.el.querySelector("[data-timer-toggle]")
              this.toggle.addEventListener("click", () => {
                const hidden = this.value.classList.toggle("hidden")
                this.toggle.setAttribute("aria-pressed", String(!hidden))
              })
              this.tick()
              this.interval = setInterval(() => this.tick(), 1000)
            },
            destroyed() {
              clearInterval(this.interval)
            },
            tick() {
              const total = Math.max(0, Math.floor((Date.now() - this.base) / 1000))
              const h = Math.floor(total / 3600)
              const m = Math.floor((total % 3600) / 60)
              const s = total % 60
              const pad = (n) => String(n).padStart(2, "0")
              this.value.textContent =
                h > 0 ? `${h}:${pad(m)}:${pad(s)}` : `${pad(m)}:${pad(s)}`
            }
          }
        </script>
        <%!-- plano em execução (todas as larguras) --%>
        <QuizProjectWeb.RunningPlan.widget :if={@running_plan} run={@running_plan} />
        <script :type={Phoenix.LiveView.ColocatedHook} name=".MenuDismiss">
          export default {
            mounted() {
              this.close = () => { this.el.open = false }
              this.onDocClick = (e) => {
                if (this.el.open && !this.el.contains(e.target)) this.close()
              }
              this.onKey = (e) => {
                if (e.key === "Escape" && this.el.open) this.close()
              }
              this.onInside = (e) => {
                if (e.target.closest("a, [data-dismiss]")) this.close()
              }
              document.addEventListener("click", this.onDocClick)
              document.addEventListener("keydown", this.onKey)
              this.el.addEventListener("click", this.onInside)
            },
            destroyed() {
              document.removeEventListener("click", this.onDocClick)
              document.removeEventListener("keydown", this.onKey)
            }
          }
        </script>

        <%!-- conta e aparência (desktop) --%>
        <div class="hidden flex-none items-center gap-2 md:flex">
          <%= if @current_user do %>
            <details id="account-menu" class="relative" phx-hook=".MenuDismiss">
              <summary
                id="account-menu-trigger"
                class="flex h-10 cursor-pointer list-none items-center gap-1.5 rounded-full border border-base-300 p-[3px] pr-2.5 transition hover:border-primary/50 hover:bg-base-200 [&::-webkit-details-marker]:hidden"
                aria-label="Abrir menu da conta"
                title={@current_user.email}
              >
                <span class="grid size-8 place-items-center rounded-full bg-primary text-sm font-bold text-primary-content">
                  {avatar_initial(@current_user)}
                </span>
                <.icon name="hero-chevron-down-micro" class="size-4 opacity-60" />
              </summary>
              <div class="absolute right-0 top-full z-50 mt-2 w-80 space-y-1 rounded-2xl border border-base-300 bg-base-100 p-2 shadow-xl">
                <div class="flex items-center gap-3 px-2.5 pb-3 pt-2">
                  <span class="grid size-10 shrink-0 place-items-center rounded-full bg-primary font-bold text-primary-content">
                    {avatar_initial(@current_user)}
                  </span>
                  <span class="min-w-0">
                    <span class="block text-xs opacity-65">Conectado como</span>
                    <span class="block truncate text-sm font-semibold">{@current_user.email}</span>
                  </span>
                </div>
                <.link
                  id="desktop-nav-account"
                  navigate={~p"/settings"}
                  aria-current={@active_nav == :account && "page"}
                  class={[
                    "flex items-center gap-3 rounded-xl px-2.5 py-2.5 transition",
                    if(@active_nav == :account,
                      do: "bg-primary/10 text-primary",
                      else: "hover:bg-base-200"
                    )
                  ]}
                >
                  <.icon name="hero-user-circle" class="size-5 shrink-0 opacity-70" />
                  <span class="text-sm font-semibold">
                    Configurações de conta
                    <span class="block text-xs font-normal opacity-65">
                      Perfil, senha e tokens da API
                    </span>
                  </span>
                </.link>
                <.link
                  href={~p"/api/docs"}
                  class="flex items-center gap-3 rounded-xl px-2.5 py-2.5 text-sm font-semibold transition hover:bg-base-200"
                >
                  <.icon name="hero-code-bracket" class="size-5 shrink-0 opacity-70" />
                  Docs para desenvolvedores
                </.link>
                <div class="mx-1 my-1 h-px bg-base-300"></div>
                <.appearance_panel id="appearance-control" skin_id="skin-select" />
                <div class="mx-1 my-1 h-px bg-base-300"></div>
                <.link
                  id="desktop-logout"
                  href={~p"/logout"}
                  method="delete"
                  class="flex items-center gap-3 rounded-xl px-2.5 py-2.5 text-sm font-semibold text-error transition hover:bg-error/10"
                >
                  <.icon name="hero-arrow-right-on-rectangle" class="size-5 shrink-0" /> Sair
                </.link>
              </div>
            </details>
          <% else %>
            <.link navigate={~p"/login"} class="rounded-full px-4 py-2 text-sm font-semibold">
              Entrar
            </.link>
            <.link
              navigate={~p"/register"}
              class="rounded-full bg-primary px-4 py-2 text-sm font-semibold text-primary-content"
            >
              Criar conta
            </.link>
            <details id="guest-appearance-menu" class="relative" phx-hook=".MenuDismiss">
              <summary
                class="grid size-10 cursor-pointer list-none place-items-center rounded-full border border-base-300 transition hover:bg-base-200 [&::-webkit-details-marker]:hidden"
                aria-label="Abrir controles de aparência"
                title="Aparência"
              >
                <.icon name="hero-swatch" class="size-5 opacity-70" />
              </summary>
              <div class="absolute right-0 top-full z-50 mt-2 w-80 rounded-2xl border border-base-300 bg-base-100 p-2 shadow-xl">
                <.appearance_panel id="appearance-control" skin_id="skin-select" />
              </div>
            </details>
          <% end %>
        </div>

        <%!-- menu compacto (mobile) --%>
        <details id="mobile-menu" class="flex-none md:hidden" phx-hook=".MenuDismiss">
          <summary
            class="grid size-11 cursor-pointer list-none place-items-center rounded-full transition hover:bg-base-200 [&::-webkit-details-marker]:hidden"
            aria-label="Abrir menu"
          >
            <.icon name="hero-bars-3" class="size-6" />
          </summary>
          <div data-dismiss class="fixed inset-x-0 bottom-0 top-14 z-40 bg-black/35"></div>
          <div class="absolute inset-x-0 top-full z-50 max-h-[calc(100dvh-3.5rem)] space-y-4 overflow-y-auto rounded-b-3xl border-b border-base-300 bg-base-100 p-4 shadow-xl">
            <%= if @current_user do %>
              <.link
                id="mobile-nav-account"
                navigate={~p"/settings"}
                class="flex items-center gap-3 rounded-2xl bg-base-200 px-3 py-2.5"
              >
                <span class="grid size-10 shrink-0 place-items-center rounded-full bg-primary font-bold text-primary-content">
                  {avatar_initial(@current_user)}
                </span>
                <span class="min-w-0 flex-1">
                  <span class="block truncate text-sm font-semibold">{@current_user.email}</span>
                  <span class="block text-xs opacity-65">Conta e API · perfil, senha e tokens</span>
                </span>
                <.icon name="hero-chevron-right-micro" class="size-4 opacity-60" />
              </.link>

              <nav class="grid grid-cols-2 gap-2" aria-label="Navegação principal">
                <.mobile_tile
                  navigate={~p"/dashboard"}
                  icon="hero-rectangle-stack"
                  label="Meus quizzes"
                  sub="Criar e acompanhar"
                  active?={@active_nav == :quizzes}
                />
                <.mobile_tile
                  navigate={~p"/contents"}
                  icon="hero-book-open"
                  label="Conteúdos"
                  sub="Biblioteca e leitura"
                  active?={@active_nav == :contents}
                />
                <.mobile_tile
                  navigate={~p"/priorities"}
                  icon="hero-flag"
                  label="Prioridades"
                  sub="Categorias e evolução"
                  active?={@active_nav == :priorities}
                />
                <.mobile_tile
                  navigate={~p"/today"}
                  icon="hero-view-columns"
                  label="Kanban"
                  sub="Raias, hoje"
                  active?={@active_nav == :kanban}
                  badge={@loose_captures_count}
                />
                <.mobile_tile
                  navigate={~p"/study"}
                  icon="hero-academic-cap"
                  label="Estudo Adaptativo"
                  sub="Materiais e Mapa Mental"
                  active?={@active_nav == :adaptive_study}
                />
                <.mobile_tile
                  navigate={~p"/wish-store"}
                  icon="hero-gift"
                  label="Wish Store"
                  sub="Pontos e recompensas"
                  active?={@active_nav == :wish_store}
                />
                <.mobile_tile
                  id="mobile-nav-plans"
                  navigate={~p"/plans"}
                  icon="hero-clock"
                  label="Cronômetros"
                  sub="Planos e cronômetro simples"
                  active?={@active_nav == :plans}
                />
                <.mobile_tile
                  id="mobile-nav-body-metrics"
                  navigate={~p"/body-metrics/day"}
                  icon="hero-heart"
                  label="Saúde"
                  sub="Medições do corpo"
                  active?={@active_nav == :body_metrics}
                />
              </nav>
            <% else %>
              <div class="grid grid-cols-2 gap-2">
                <.link navigate={~p"/login"} class="btn btn-outline rounded-full">Entrar</.link>
                <.link navigate={~p"/register"} class="btn btn-primary rounded-full">
                  Criar conta
                </.link>
              </div>
            <% end %>

            <.appearance_panel id="appearance-control-mobile" skin_id="skin-select-mobile" />

            <div class="flex gap-2">
              <.link
                href={~p"/api/docs"}
                class="flex h-11 flex-1 items-center justify-center rounded-full border border-base-300 text-sm font-semibold"
              >
                Docs para devs
              </.link>
              <.link
                :if={@current_user}
                id="mobile-logout"
                href={~p"/logout"}
                method="delete"
                class="flex h-11 flex-1 items-center justify-center rounded-full border border-error/30 bg-error/10 text-sm font-semibold text-error"
              >
                Sair
              </.link>
            </div>
          </div>
        </details>
      </header>

      <main class="flex-1 px-4 py-8 sm:px-6 lg:px-8">
        <div class={["mx-auto space-y-4", if(@wide, do: "qlayout-wide", else: "max-w-2xl")]}>
          {render_slot(@inner_block)}
        </div>
      </main>

      <footer class="shrink-0 border-t border-base-300 px-4 py-6 text-center text-xs opacity-60 sm:px-6 lg:px-8">
        <.link navigate={~p"/privacy"} class="hover:underline">Privacidade</.link>
        <span class="px-2">·</span>
        <.link navigate={~p"/terms"} class="hover:underline">Termos de Serviço</.link>
      </footer>
    </div>

    <.flash_group flash={@flash} />
    <.notification_stack notifications={@notifications} />
    """
  end

  attr :id, :string, required: true
  attr :navigate, :string, required: true
  attr :icon, :string, required: true
  attr :label, :string, required: true
  attr :active?, :boolean, required: true
  attr :title_active, :string, required: true
  attr :title_inactive, :string, required: true
  attr :badge, :integer, default: nil

  # Item da navegação principal. Continua `<.link>` ativo ou não — só a
  # aparência e o `title` mudam — porque a raiz de cada menu também precisa
  # de destino quando já se está nela. Até `xl` só o ícone (e o nome, se
  # ativo); de `xl` em diante, ícone e texto.
  defp nav_item(assigns) do
    ~H"""
    <.link
      id={@id}
      navigate={@navigate}
      aria-current={@active? && "page"}
      aria-label={@label}
      class={[
        "relative inline-flex h-10 shrink-0 items-center justify-center gap-2 whitespace-nowrap rounded-full text-sm font-semibold transition",
        if(@active?,
          do: "bg-primary/10 px-3.5 text-primary xl:gap-1.5 xl:px-2.5 2xl:px-4",
          else:
            "w-10 text-base-content/65 hover:bg-base-200 hover:text-base-content xl:w-auto xl:gap-1.5 xl:px-2.5 2xl:px-4"
        )
      ]}
      title={if @active?, do: @title_active, else: @title_inactive}
    >
      <.icon name={@icon} class="size-5 shrink-0 xl:size-4" />
      <span class={[!@active? && "hidden xl:inline"]}>{@label}</span>
      <span
        :if={@badge && @badge > 0}
        class="absolute -right-0.5 -top-0.5 inline-flex min-w-4 items-center justify-center rounded-full bg-error px-1 text-[0.65rem] font-bold text-error-content xl:static xl:ml-0.5"
      >
        {@badge}
      </span>
    </.link>
    """
  end

  attr :id, :string, default: nil
  attr :navigate, :string, required: true
  attr :icon, :string, required: true
  attr :label, :string, required: true
  attr :sub, :string, required: true
  attr :active?, :boolean, required: true
  attr :badge, :integer, default: nil
  attr :class, :string, default: nil

  defp mobile_tile(assigns) do
    ~H"""
    <.link
      id={@id}
      navigate={@navigate}
      aria-current={@active? && "page"}
      class={[
        "relative flex min-h-21 flex-col gap-2 rounded-2xl border p-3 transition",
        if(@active?,
          do: "border-primary bg-primary/10",
          else: "border-base-300 hover:border-primary/50 hover:bg-base-200"
        ),
        @class
      ]}
    >
      <.icon name={@icon} class="size-5 text-primary" />
      <span>
        <span class="block text-sm font-semibold">{@label}</span>
        <span class="block text-xs opacity-65">{@sub}</span>
      </span>
      <span
        :if={@badge && @badge > 0}
        class="absolute right-2.5 top-2.5 inline-flex min-w-4 items-center justify-center rounded-full bg-error px-1 text-[0.65rem] font-bold text-error-content"
      >
        {@badge}
      </span>
    </.link>
    """
  end

  defp avatar_initial(user), do: user.email |> to_string() |> String.first() |> String.upcase()

  attr :id, :string, required: true
  attr :skin_id, :string, required: true

  @doc "Estilo visual e tema, juntos — usado dentro dos menus de conta."
  def appearance_panel(assigns) do
    ~H"""
    <div id={@id} class="space-y-2 px-2.5 py-2">
      <div class="flex items-center justify-between gap-3">
        <label class="text-xs font-semibold opacity-65" for={@skin_id}>Estilo</label>
        <select
          id={@skin_id}
          data-skin-select
          phx-update="ignore"
          class="select select-sm w-40 rounded-full"
          title="Estilo visual"
        >
          <option value="sobrio">Sóbrio</option>
          <option value="aurora">Aurora</option>
          <option value="classico">Clássico</option>
          <option value="neutro">Neutro</option>
        </select>
      </div>
      <div class="flex items-center justify-between gap-3">
        <span class="text-xs font-semibold opacity-65">Tema</span>
        <div class="w-40"><.theme_toggle /></div>
      </div>
    </div>
    """
  end

  @doc """
  Pilha fixa de notificações de execuções em background (canto inferior
  direito). Persistem entre páginas e recargas até serem dispensadas ou
  abertas; os eventos são tratados pelo hook `:notify_attempts`.
  """
  attr :notifications, :list, required: true

  def notification_stack(assigns) do
    ~H"""
    <div
      :if={@notifications != []}
      id="notification-stack"
      class="fixed bottom-4 right-4 z-50 flex w-80 max-w-[calc(100vw-2rem)] flex-col gap-2"
      aria-live="polite"
      aria-label="Notificações"
    >
      <div
        :for={notification <- @notifications}
        id={"notification-#{notification.id}"}
        class="rounded-2xl border border-base-300 bg-base-100 p-3 shadow-lg space-y-1"
      >
        <div class="flex items-start justify-between gap-2">
          <p class="text-sm font-semibold flex items-center gap-1.5 min-w-0">
            <.icon name="hero-bell-alert" class="size-4 shrink-0 text-primary" />
            <span class="break-words">{notification.title}</span>
          </p>
          <button
            id={"dismiss-notification-#{notification.id}"}
            phx-click="dismiss_notification"
            phx-value-id={notification.id}
            class="btn btn-ghost btn-xs btn-circle shrink-0"
            aria-label="Dispensar notificação"
          >
            <.icon name="hero-x-mark" class="size-4" />
          </button>
        </div>
        <p :if={notification.body} class="text-xs opacity-70">{notification.body}</p>
        <button
          id={"open-notification-#{notification.id}"}
          phx-click="open_notification"
          phx-value-id={notification.id}
          class="text-sm font-semibold text-primary underline decoration-primary/35 underline-offset-2 hover:decoration-primary"
        >
          Clique aqui para ver o resultado
        </button>
      </div>
    </div>
    """
  end

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div
      id={@id}
      aria-live="polite"
      class="pointer-events-none fixed left-3 right-3 top-16 z-40 flex flex-col gap-2 sm:left-auto sm:right-4 sm:w-80"
    >
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title={gettext("We can't find the internet")}
        phx-disconnected={
          show(".phx-client-error #client-error")
          |> JS.remove_attribute("hidden", to: ".phx-client-error #client-error")
        }
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title={gettext("Something went wrong!")}
        phx-disconnected={
          show(".phx-server-error #server-error")
          |> JS.remove_attribute("hidden", to: ".phx-server-error #server-error")
        }
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end

  @doc """
  Provides dark vs light theme toggle based on themes defined in app.css.

  The appearance preferences are applied by assets/js/app.js.
  """
  def theme_toggle(assigns) do
    ~H"""
    <div class="card relative flex flex-row items-center overflow-hidden border-2 border-base-300 bg-base-300 rounded-full">
      <div class="absolute w-1/3 h-full rounded-full border-1 border-base-200 bg-base-100 brightness-200 left-0 [[data-theme=light]_&]:left-1/3 [[data-theme=dark]_&]:left-2/3 [[data-theme-source=system]_&]:!left-0 transition-[left]" />

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="system"
        aria-label="Usar tema do sistema"
        title="Sistema"
      >
        <.icon name="hero-computer-desktop-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="light"
        aria-label="Usar tema claro"
        title="Claro"
      >
        <.icon name="hero-sun-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="dark"
        aria-label="Usar tema escuro"
        title="Escuro"
      >
        <.icon name="hero-moon-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>
    </div>
    """
  end
end
