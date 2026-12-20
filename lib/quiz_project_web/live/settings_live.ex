defmodule QuizProjectWeb.SettingsLive do
  @moduledoc "Configurações de perfil, senha e credenciais de API do usuário."

  use QuizProjectWeb, :live_view

  alias QuizProject.Accounts
  alias QuizProject.GoogleCalendar
  alias QuizProject.Notion
  alias QuizProject.Priorities
  alias QuizProject.Store
  alias QuizProjectWeb.WishStoreLive.Components, as: StoreComponents

  @tabs ~w(profile security tokens calendar notion store)
  @store_tabs ~w(gift_card products defaults)

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_user={@current_user}
      notifications={@notifications}
      loose_captures_count={@loose_captures_count}
      active_nav={:account}
      wide
    >
      <div id="settings-page" class="grid gap-8 lg:grid-cols-[15rem_minmax(0,1fr)]">
        <aside class="space-y-5">
          <div>
            <p class="text-xs font-semibold uppercase tracking-[0.18em] text-primary">Área pessoal</p>
            <h1 class="mt-2 text-3xl font-bold tracking-tight">Conta e API</h1>
            <p class="mt-2 text-sm leading-6 opacity-70">
              Perfil, senha e credenciais para integrações.
            </p>
          </div>

          <nav
            id="settings-tabs"
            class="grid grid-cols-2 gap-2 lg:grid-cols-1"
            aria-label="Conta e API"
          >
            <button
              id="settings-tab-profile"
              type="button"
              phx-click="switch_tab"
              phx-value-tab="profile"
              class={tab_class(@tab == "profile")}
            >
              <.icon name="hero-user-circle" class="size-5" />
              <span>Perfil</span>
            </button>
            <button
              id="settings-tab-security"
              type="button"
              phx-click="switch_tab"
              phx-value-tab="security"
              class={tab_class(@tab == "security")}
            >
              <.icon name="hero-lock-closed" class="size-5" />
              <span>Segurança</span>
            </button>
            <button
              id="settings-tab-tokens"
              type="button"
              phx-click="switch_tab"
              phx-value-tab="tokens"
              class={tab_class(@tab == "tokens")}
            >
              <.icon name="hero-key" class="size-5" />
              <span>Tokens</span>
            </button>
            <button
              id="settings-tab-calendar"
              type="button"
              phx-click="switch_tab"
              phx-value-tab="calendar"
              class={tab_class(@tab == "calendar")}
            >
              <.icon name="hero-calendar-days" class="size-5" />
              <span>Google Agenda</span>
            </button>
            <button
              id="settings-tab-notion"
              type="button"
              phx-click="switch_tab"
              phx-value-tab="notion"
              class={tab_class(@tab == "notion")}
            >
              <.icon name="hero-document-text" class="size-5" />
              <span>Notion</span>
            </button>
            <button
              id="settings-tab-store"
              type="button"
              phx-click="switch_tab"
              phx-value-tab="store"
              class={tab_class(@tab == "store")}
            >
              <.icon name="hero-gift" class="size-5" />
              <span>Loja</span>
            </button>
          </nav>
        </aside>

        <div class="min-w-0">
          <section
            :if={@tab == "profile"}
            id="profile-settings"
            class="rounded-3xl border border-base-300 bg-base-200 p-6 shadow-sm sm:p-8"
          >
            <div class="mb-7 flex items-start gap-4">
              <span class="grid size-12 shrink-0 place-items-center rounded-2xl bg-primary/10 text-primary">
                <.icon name="hero-identification" class="size-6" />
              </span>
              <div>
                <h2 class="text-xl font-bold">Dados do perfil</h2>
                <p class="mt-1 text-sm leading-6 opacity-70">
                  Seu e-mail é usado para entrar. Esses dados nunca são revelados aos criadores dos
                  quizzes que você responde.
                </p>
              </div>
            </div>

            <.form for={@profile_form} id="profile-form" phx-submit="save_profile" class="space-y-5">
              <.input
                field={@profile_form[:name]}
                type="text"
                label="Nome"
                autocomplete="name"
                maxlength="120"
                placeholder="Como devemos chamar você?"
              />
              <.input
                field={@profile_form[:email]}
                type="email"
                label="E-mail"
                autocomplete="email"
                required
              />
              <div class="flex justify-end pt-2">
                <button
                  id="save-profile"
                  type="submit"
                  class="rounded-full bg-primary px-6 py-2.5 text-sm font-semibold text-primary-content transition hover:-translate-y-0.5 hover:shadow-lg disabled:cursor-wait disabled:opacity-60"
                  phx-disable-with="Salvando…"
                >
                  Salvar perfil
                </button>
              </div>
            </.form>
          </section>

          <section
            :if={@tab == "security"}
            id="security-settings"
            class="rounded-3xl border border-base-300 bg-base-200 p-6 shadow-sm sm:p-8"
          >
            <div class="mb-7 flex items-start gap-4">
              <span class="grid size-12 shrink-0 place-items-center rounded-2xl bg-primary/10 text-primary">
                <.icon name="hero-shield-check" class="size-6" />
              </span>
              <div>
                <h2 class="text-xl font-bold">Alterar senha</h2>
                <p class="mt-1 text-sm leading-6 opacity-70">
                  Confirme sua senha atual antes de definir uma nova senha com pelo menos 8 caracteres.
                </p>
              </div>
            </div>

            <.form
              for={@password_form}
              id="password-form"
              phx-submit="change_password"
              class="space-y-5"
            >
              <.input
                field={@password_form[:current_password]}
                type="password"
                label="Senha atual"
                autocomplete="current-password"
                required
              />
              <div class="grid gap-5 sm:grid-cols-2">
                <.input
                  field={@password_form[:password]}
                  type="password"
                  label="Nova senha"
                  autocomplete="new-password"
                  minlength="8"
                  required
                />
                <.input
                  field={@password_form[:password_confirmation]}
                  type="password"
                  label="Confirmar nova senha"
                  autocomplete="new-password"
                  minlength="8"
                  required
                />
              </div>
              <div class="flex justify-end pt-2">
                <button
                  id="change-password"
                  type="submit"
                  class="rounded-full bg-primary px-6 py-2.5 text-sm font-semibold text-primary-content transition hover:-translate-y-0.5 hover:shadow-lg disabled:cursor-wait disabled:opacity-60"
                  phx-disable-with="Alterando…"
                >
                  Alterar senha
                </button>
              </div>
            </.form>
          </section>

          <section :if={@tab == "tokens"} id="token-settings" class="space-y-5">
            <div class="rounded-3xl border border-base-300 bg-base-200 p-6 shadow-sm sm:p-8">
              <div class="flex flex-col justify-between gap-5 sm:flex-row sm:items-start">
                <div class="flex items-start gap-4">
                  <span class="grid size-12 shrink-0 place-items-center rounded-2xl bg-primary/10 text-primary">
                    <.icon name="hero-command-line" class="size-6" />
                  </span>
                  <div>
                    <h2 class="text-xl font-bold">Tokens de API</h2>
                    <p class="mt-1 max-w-2xl text-sm leading-6 opacity-70">
                      Use tokens em scripts, integrações e futuros servidores MCP. Cada segredo é
                      mostrado uma única vez.
                    </p>
                    <.link
                      id="token-api-docs-link"
                      href={~p"/api/docs"}
                      target="_blank"
                      rel="noreferrer"
                      class="mt-2 inline-flex items-center gap-1 text-xs font-semibold text-primary hover:underline"
                    >
                      Abrir documentação da API <.icon name="hero-arrow-up-right" class="size-3.5" />
                    </.link>
                  </div>
                </div>
                <span class="w-fit rounded-full bg-base-200 px-3 py-1 text-xs font-semibold">
                  {@token_count} {if @token_count == 1, do: "token", else: "tokens"}
                </span>
              </div>

              <.form
                for={@token_form}
                id="token-form"
                phx-submit="create_token"
                class="mt-7 flex flex-col gap-3 sm:flex-row sm:items-end"
              >
                <div class="flex-1">
                  <.input
                    field={@token_form[:name]}
                    type="text"
                    label="Nome do novo token"
                    maxlength="100"
                    placeholder="Ex.: Automação pessoal"
                    required
                  />
                </div>
                <button
                  id="create-token"
                  type="submit"
                  class="mb-2 shrink-0 rounded-full bg-primary px-6 py-2.5 text-sm font-semibold text-primary-content transition hover:-translate-y-0.5 hover:shadow-lg disabled:cursor-wait disabled:opacity-60"
                  phx-disable-with="Criando…"
                >
                  Criar token
                </button>
              </.form>
            </div>

            <div
              :if={@new_token}
              id="new-token-panel"
              class="rounded-3xl border border-success/40 bg-success/10 p-6 sm:p-7"
            >
              <div class="flex items-start justify-between gap-4">
                <div>
                  <p class="font-bold text-success">Token criado</p>
                  <p class="mt-1 text-sm leading-6 opacity-70">
                    Copie agora. Por segurança, ele não poderá ser exibido novamente.
                  </p>
                </div>
                <button
                  id="close-new-token"
                  type="button"
                  phx-click="close_new_token"
                  class="rounded-full p-2 opacity-70 transition hover:bg-base-100 hover:opacity-100"
                  aria-label="Fechar"
                >
                  <.icon name="hero-x-mark" class="size-5" />
                </button>
              </div>
              <div class="mt-4 flex flex-col gap-3 sm:flex-row">
                <code
                  id="new-token-value"
                  class="min-w-0 flex-1 overflow-x-auto rounded-2xl bg-neutral px-4 py-3 text-sm text-neutral-content"
                >{@new_token.value}</code>
                <button
                  id={"copy-new-token-#{@new_token.id}"}
                  type="button"
                  phx-hook=".CopyToken"
                  phx-update="ignore"
                  data-token={@new_token.value}
                  class="rounded-full border border-success/50 px-5 py-2.5 text-sm font-semibold text-success transition hover:bg-success hover:text-success-content"
                >
                  Copiar token
                </button>
              </div>
            </div>

            <div class="rounded-3xl border border-base-300 bg-base-200 p-3 shadow-sm sm:p-5">
              <div id="api-token-list" phx-update="stream" class="space-y-2">
                <div
                  id="tokens-empty"
                  class="hidden only:block rounded-2xl border border-dashed border-base-300 px-6 py-12 text-center"
                >
                  <.icon name="hero-key" class="mx-auto size-8 opacity-30" />
                  <p class="mt-3 font-semibold">Nenhum token criado</p>
                  <p class="mt-1 text-sm opacity-70">Crie um acima quando precisar integrar a API.</p>
                </div>

                <article
                  :for={{dom_id, token} <- @streams.api_tokens}
                  id={dom_id}
                  class="group flex flex-col gap-4 rounded-2xl px-4 py-4 transition hover:bg-base-200 sm:flex-row sm:items-center"
                >
                  <span class="grid size-10 shrink-0 place-items-center rounded-xl bg-base-200 text-primary group-hover:bg-base-100">
                    <.icon name="hero-key" class="size-5" />
                  </span>
                  <div class="min-w-0 flex-1">
                    <p class="truncate font-semibold">{token.name}</p>
                    <p class="mt-1 text-xs opacity-70">
                      Criado em {format_datetime(token.inserted_at)} · {last_used_label(
                        token.last_used_at
                      )}
                    </p>
                    <div class="mt-2 flex flex-wrap gap-1.5">
                      <span
                        :for={scope <- token.scopes}
                        class="rounded-full bg-base-200 px-2.5 py-1 font-mono text-[0.68rem] opacity-70"
                      >
                        {scope}
                      </span>
                    </div>
                  </div>
                  <button
                    id={"revoke-token-#{token.id}"}
                    type="button"
                    phx-click="revoke_token"
                    phx-value-id={token.id}
                    data-confirm="Revogar este token? Integrações que o utilizam perderão o acesso imediatamente."
                    class="w-fit rounded-full px-4 py-2 text-sm font-semibold text-error transition hover:bg-error/10"
                  >
                    Revogar
                  </button>
                </article>
              </div>
            </div>
          </section>

          <section :if={@tab == "calendar"} id="calendar-settings" class="space-y-5">
            <div class="rounded-3xl border border-base-300 bg-base-200 p-6 shadow-sm sm:p-8">
              <div class="flex items-start gap-4">
                <span class="grid size-12 shrink-0 place-items-center rounded-2xl bg-primary/10 text-primary">
                  <.icon name="hero-calendar-days" class="size-6" />
                </span>
                <div>
                  <h2 class="text-xl font-bold">Google Agenda</h2>
                  <p class="mt-1 max-w-2xl text-sm leading-6 opacity-70">
                    Conecte sua conta Google para espelhar suas atividades num calendário
                    dedicado ("QuizProject — Atividades"), sincronizado nos dois sentidos.
                  </p>
                </div>
              </div>

              <div
                :if={!@google_configured?}
                class="mt-6 rounded-2xl border border-dashed border-base-300 px-6 py-8 text-center text-sm opacity-70"
              >
                Integração com Google Agenda ainda não configurada neste ambiente.
              </div>

              <div :if={@google_configured? && is_nil(@google_connection)} class="mt-6">
                <a
                  id="connect-google-calendar"
                  href={~p"/settings/google/connect"}
                  class="inline-flex items-center gap-2 rounded-full bg-primary px-6 py-2.5 text-sm font-semibold text-primary-content transition hover:-translate-y-0.5 hover:shadow-lg"
                >
                  <.icon name="hero-link" class="size-4" /> Conectar Google Agenda
                </a>
              </div>

              <div :if={@google_configured? && @google_connection} class="mt-6 space-y-4">
                <div class="flex flex-col justify-between gap-4 rounded-2xl bg-base-200 px-5 py-4 sm:flex-row sm:items-center">
                  <div>
                    <p class="font-semibold">
                      Conectado como {@google_connection.google_account_email}
                    </p>
                    <p class="mt-1 text-xs opacity-70">{sync_status_label(@google_connection)}</p>
                  </div>
                  <a
                    id="open-google-calendar"
                    href={google_calendar_url(@google_connection)}
                    target="_blank"
                    rel="noreferrer"
                    class="inline-flex items-center gap-1 text-sm font-semibold text-primary hover:underline"
                  >
                    Abrir no Google Agenda <.icon name="hero-arrow-up-right" class="size-3.5" />
                  </a>
                </div>

                <div
                  :if={@google_connection.last_sync_error}
                  class="rounded-2xl border border-warning/40 bg-warning/10 px-5 py-4 text-sm text-warning"
                >
                  Última sincronização falhou: {@google_connection.last_sync_error}
                </div>

                <button
                  id="disconnect-google-calendar"
                  type="button"
                  phx-click="disconnect_google_calendar"
                  data-confirm="Desconectar sua conta do Google Agenda? Os eventos já criados continuam lá, só paramos de sincronizar."
                  class="rounded-full px-5 py-2.5 text-sm font-semibold text-error transition hover:bg-error/10"
                >
                  Desconectar
                </button>
              </div>
            </div>
          </section>

          <section :if={@tab == "notion"} id="notion-settings" class="space-y-5">
            <div class="rounded-3xl border border-base-300 bg-base-200 p-6 shadow-sm sm:p-8">
              <div class="flex items-start gap-4">
                <span class="grid size-12 shrink-0 place-items-center rounded-2xl bg-primary/10 text-primary">
                  <.icon name="hero-document-text" class="size-6" />
                </span>
                <div>
                  <h2 class="text-xl font-bold">Notion</h2>
                  <p class="mt-1 max-w-2xl text-sm leading-6 opacity-70">
                    Conecte seu workspace Notion e escolha uma página para servir de pasta —
                    conteúdo exportado do QuizProject vai virar subpágina dela.
                  </p>
                </div>
              </div>

              <div
                :if={!@notion_configured?}
                class="mt-6 rounded-2xl border border-dashed border-base-300 px-6 py-8 text-center text-sm opacity-70"
              >
                Integração com Notion ainda não configurada neste ambiente.
              </div>

              <div :if={@notion_configured? && is_nil(@notion_connection)} class="mt-6">
                <a
                  id="connect-notion"
                  href={~p"/settings/notion/connect"}
                  class="inline-flex items-center gap-2 rounded-full bg-primary px-6 py-2.5 text-sm font-semibold text-primary-content transition hover:-translate-y-0.5 hover:shadow-lg"
                >
                  <.icon name="hero-link" class="size-4" /> Conectar Notion
                </a>
              </div>

              <div :if={@notion_configured? && @notion_connection} class="mt-6 space-y-4">
                <div class="flex flex-col justify-between gap-4 rounded-2xl bg-base-200 px-5 py-4 sm:flex-row sm:items-center">
                  <div>
                    <p class="font-semibold">
                      Conectado ao workspace {@notion_connection.workspace_name || "Notion"}
                    </p>
                    <p class="mt-1 text-xs opacity-70">
                      {notion_parent_page_label(@notion_connection)}
                    </p>
                  </div>
                  <button
                    id="disconnect-notion"
                    type="button"
                    phx-click="disconnect_notion"
                    data-confirm="Desconectar o Notion? Nenhuma página criada lá é afetada, só paramos de usar a conexão."
                    class="rounded-full px-5 py-2.5 text-sm font-semibold text-error transition hover:bg-error/10"
                  >
                    Desconectar
                  </button>
                </div>

                <div
                  :if={@notion_connection.last_sync_error}
                  class="rounded-2xl border border-warning/40 bg-warning/10 px-5 py-4 text-sm text-warning"
                >
                  {@notion_connection.last_sync_error}
                </div>

                <.form
                  for={@notion_parent_page_form}
                  id="notion-parent-page-form"
                  phx-submit="save_notion_parent_page"
                  class="flex flex-col gap-3 sm:flex-row sm:items-end"
                >
                  <div class="flex-1">
                    <.input
                      field={@notion_parent_page_form[:page_id]}
                      type="text"
                      label="Página-pai no Notion"
                      placeholder="Cole o ID ou a URL da página"
                      required
                    />
                  </div>
                  <button
                    type="submit"
                    class="mb-2 shrink-0 rounded-full bg-primary px-6 py-2.5 text-sm font-semibold text-primary-content transition hover:-translate-y-0.5 hover:shadow-lg disabled:cursor-wait disabled:opacity-60"
                    phx-disable-with="Salvando…"
                  >
                    Salvar página
                  </button>
                </.form>
              </div>
            </div>
          </section>

          <section :if={@tab == "store"} id="store-settings" class="space-y-5">
            <nav
              id="store-subtabs"
              class="flex flex-wrap gap-2 text-sm font-semibold"
              aria-label="Loja"
            >
              <button
                id="store-subtab-products"
                type="button"
                phx-click="switch_store_tab"
                phx-value-tab="products"
                class={[
                  "flex items-center gap-1.5 rounded-full px-4 py-1.5 transition",
                  subtab_class(@store_tab == "products")
                ]}
              >
                <.icon name="hero-shopping-bag" class="size-4" />
                <span>Produtos</span>
              </button>
              <button
                id="store-subtab-gift_card"
                type="button"
                phx-click="switch_store_tab"
                phx-value-tab="gift_card"
                class={[
                  "flex items-center gap-1.5 rounded-full px-4 py-1.5 transition",
                  subtab_class(@store_tab == "gift_card")
                ]}
              >
                <.icon name="hero-gift" class="size-4" />
                <span>Gift card</span>
              </button>
              <button
                id="store-subtab-defaults"
                type="button"
                phx-click="switch_store_tab"
                phx-value-tab="defaults"
                class={[
                  "flex items-center gap-1.5 rounded-full px-4 py-1.5 transition",
                  subtab_class(@store_tab == "defaults")
                ]}
              >
                <.icon name="hero-adjustments-horizontal" class="size-4" />
                <span>Padrões</span>
              </button>
            </nav>

            <div
              :if={@store_tab == "gift_card"}
              id="store-gift-card"
              class="rounded-3xl border border-base-300 bg-base-200 p-6 shadow-sm sm:p-8"
            >
              <div class="flex flex-wrap items-start gap-4">
                <span class="grid size-12 shrink-0 place-items-center rounded-2xl bg-warning/15 text-warning">
                  <.icon name="hero-gift" class="size-6" />
                </span>
                <div class="min-w-0 flex-1">
                  <h2 class="text-xl font-bold">Gift card</h2>
                  <p class="mt-1 max-w-2xl text-sm leading-6 opacity-70">
                    Credita pontos na carteira na hora, com um motivo — para ajustes que não vêm
                    de nenhuma atividade ou prioridade concluída.
                  </p>
                </div>
                <span class="flex shrink-0 items-center gap-2 rounded-full border border-base-300 bg-base-100 px-4 py-2">
                  <StoreComponents.points_badge />
                  <span class="text-sm font-bold tabular-nums">{@store_balance}</span>
                </span>
              </div>

              <.form
                for={@gift_card_form}
                id="gift-card-form"
                phx-submit="grant_gift_card"
                class="mt-7 grid gap-4 sm:grid-cols-[8rem_1fr_auto] sm:items-end"
              >
                <.input
                  field={@gift_card_form[:amount]}
                  type="number"
                  label="Pontos"
                  min="1"
                  required
                />
                <.input
                  field={@gift_card_form[:reason]}
                  type="text"
                  label="Motivo"
                  maxlength="200"
                  placeholder="Ex.: compensação por bug no app"
                  required
                />
                <button
                  id="grant-gift-card"
                  type="submit"
                  class="mb-2 shrink-0 rounded-full bg-primary px-6 py-2.5 text-sm font-semibold text-primary-content transition hover:-translate-y-0.5 hover:shadow-lg disabled:cursor-wait disabled:opacity-60"
                  phx-disable-with="Creditando…"
                >
                  Creditar
                </button>
              </.form>
            </div>

            <div
              :if={@store_tab == "products"}
              id="store-products"
              class="rounded-3xl border border-base-300 bg-base-200 p-3 shadow-sm sm:p-5"
            >
              <div class="flex items-center justify-between gap-4 px-3 pt-2">
                <h2 class="text-sm font-bold uppercase tracking-wide opacity-60">
                  Produtos cadastrados
                </h2>
                <.link
                  navigate={~p"/settings/products/new"}
                  class="btn btn-primary btn-sm gap-1.5 rounded-full"
                >
                  <.icon name="hero-plus" class="size-4" /> Novo produto
                </.link>
              </div>

              <div id="store-product-list" phx-update="stream" class="mt-2 space-y-2">
                <div
                  id="store-products-empty"
                  class="hidden only:block rounded-2xl border border-dashed border-base-300 px-6 py-12 text-center"
                >
                  <.icon name="hero-shopping-bag" class="mx-auto size-8 opacity-30" />
                  <p class="mt-3 font-semibold">Nenhum produto cadastrado</p>
                  <p class="mt-1 text-sm opacity-70">Cadastre um acima para começar o catálogo.</p>
                </div>

                <article
                  :for={{dom_id, product} <- @streams.store_products}
                  id={dom_id}
                  class="flex items-center gap-4 rounded-2xl px-4 py-4 transition hover:bg-base-200"
                >
                  <div class="size-12 shrink-0 overflow-hidden rounded-xl bg-base-200">
                    <img
                      :if={StoreComponents.cover_image_url(product)}
                      src={StoreComponents.cover_image_url(product)}
                      class="h-full w-full object-cover"
                      alt=""
                    />
                    <div
                      :if={!StoreComponents.cover_image_url(product)}
                      class="grid h-full place-items-center text-base-content/30"
                    >
                      <.icon name="hero-photo" class="size-5" />
                    </div>
                  </div>
                  <div class="min-w-0 flex-1">
                    <p class="truncate font-semibold">{product.name}</p>
                    <p class="mt-1 truncate text-xs opacity-70">{product.description}</p>
                  </div>
                  <StoreComponents.price_tag price={product.price} size="text-sm" />
                  <.link
                    id={"edit-store-product-#{product.id}"}
                    navigate={~p"/settings/products/#{product.id}/edit"}
                    class="shrink-0 rounded-full px-4 py-2 text-sm font-semibold text-primary transition hover:bg-primary/10"
                  >
                    Editar
                  </.link>
                </article>
              </div>
            </div>

            <div
              :if={@store_tab == "defaults"}
              id="store-defaults"
              class="rounded-3xl border border-base-300 bg-base-200 p-6 shadow-sm sm:p-8"
            >
              <div class="flex items-start gap-4">
                <span class="grid size-12 shrink-0 place-items-center rounded-2xl bg-primary/10 text-primary">
                  <.icon name="hero-adjustments-horizontal" class="size-6" />
                </span>
                <div>
                  <h2 class="text-xl font-bold">Pontuação padrão</h2>
                  <p class="mt-1 max-w-2xl text-sm leading-6 opacity-70">
                    Preenche o campo "Pontos" ao criar cada tipo de elemento, em vez de sempre
                    começar do zero. Uma prioridade pode sobrescrever o valor de atividade só
                    para o que for gerado dentro dela — atividades soltas do Kanban sempre usam
                    o valor daqui.
                  </p>
                </div>
              </div>

              <.form
                for={@point_defaults_form}
                id="point-defaults-form"
                phx-submit="save_point_defaults"
                class="mt-7 space-y-5"
              >
                <div class="grid gap-4 sm:grid-cols-2">
                  <.input
                    field={@point_defaults_form[:activity_points]}
                    type="number"
                    label="Atividade"
                    min="0"
                    required
                  />
                  <.input
                    field={@point_defaults_form[:activity_task_points]}
                    type="number"
                    label="Subitem de checklist"
                    min="0"
                    required
                  />
                  <.input
                    field={@point_defaults_form[:item_points]}
                    type="number"
                    label="Prioridade"
                    min="0"
                    required
                  />
                  <.input
                    field={@point_defaults_form[:habit_points]}
                    type="number"
                    label="Hábito"
                    min="0"
                    required
                  />
                </div>
                <div class="flex justify-end pt-2">
                  <button
                    id="save-point-defaults"
                    type="submit"
                    class="rounded-full bg-primary px-6 py-2.5 text-sm font-semibold text-primary-content transition hover:-translate-y-0.5 hover:shadow-lg disabled:cursor-wait disabled:opacity-60"
                    phx-disable-with="Salvando…"
                  >
                    Salvar padrões
                  </button>
                </div>
              </.form>
            </div>
          </section>
        </div>
      </div>

      <script :type={Phoenix.LiveView.ColocatedHook} name=".CopyToken">
        export default {
          mounted() {
            this.el.addEventListener("click", async () => {
              await navigator.clipboard.writeText(this.el.dataset.token)
              this.el.textContent = "Copiado!"
              window.setTimeout(() => { this.el.textContent = "Copiar token" }, 1800)
            })
          }
        }
      </script>
    </Layouts.app>
    """
  end

  @impl true
  def mount(params, _session, socket) do
    user = socket.assigns.current_user
    tokens = Accounts.list_api_tokens(user)

    {:ok,
     socket
     |> assign(:page_title, "Conta e API - Quizzes")
     |> assign(:tab, tab_from_params(params))
     |> assign(:profile_form, profile_form(user))
     |> assign(:password_form, password_form())
     |> assign(:token_form, token_form())
     |> assign(:new_token, nil)
     |> assign(:token_count, length(tokens))
     |> assign(:google_configured?, google_configured?())
     |> assign(:google_connection, google_connection(user))
     |> assign(:notion_configured?, notion_configured?())
     |> assign(:notion_connection, notion_connection(user))
     |> assign(:notion_parent_page_form, notion_parent_page_form())
     |> assign(:gift_card_form, gift_card_form())
     |> assign(:store_balance, Priorities.wallet_balance(user))
     |> assign(:point_defaults_form, point_defaults_form(Priorities.get_point_defaults(user)))
     |> assign(:store_tab, store_tab_from_params(params))
     |> stream(:api_tokens, tokens, dom_id: &"api-token-#{&1.id}")
     |> stream(:store_products, Store.list_products(user), dom_id: &"store-product-#{&1.id}")}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    {:noreply,
     socket
     |> assign(:tab, tab_from_params(params))
     |> assign(:store_tab, store_tab_from_params(params))}
  end

  @impl true
  def handle_event("switch_tab", %{"tab" => tab}, socket) when tab in @tabs do
    socket = assign(socket, :tab, tab)
    socket = if tab == "store", do: refresh_store_products(socket), else: socket
    {:noreply, socket}
  end

  def handle_event("switch_tab", _params, socket), do: {:noreply, socket}

  def handle_event("switch_store_tab", %{"tab" => tab}, socket) when tab in @store_tabs do
    socket = assign(socket, :store_tab, tab)
    socket = if tab == "products", do: refresh_store_products(socket), else: socket
    {:noreply, socket}
  end

  def handle_event("switch_store_tab", _params, socket), do: {:noreply, socket}

  def handle_event("save_profile", %{"profile" => params}, socket) do
    attrs = %{
      name: blank_to_nil(params["name"]),
      email: String.trim(params["email"] || "")
    }

    case Accounts.update_profile(socket.assigns.current_user, attrs) do
      {:ok, user} ->
        {:noreply,
         socket
         |> assign(:current_user, user)
         |> assign(:profile_form, profile_form(user))
         |> put_flash(:info, "Perfil atualizado com sucesso.")}

      {:error, error} ->
        {:noreply, put_flash(socket, :error, humanize_error(error))}
    end
  end

  def handle_event("change_password", %{"password" => params}, socket) do
    password = params["password"] || ""

    if password != (params["password_confirmation"] || "") do
      {:noreply, put_flash(socket, :error, "A confirmação da nova senha não confere.")}
    else
      case Accounts.change_password(
             socket.assigns.current_user,
             params["current_password"] || "",
             password
           ) do
        {:ok, user} ->
          {:noreply,
           socket
           |> assign(:current_user, user)
           |> assign(:password_form, password_form())
           |> put_flash(:info, "Senha alterada com sucesso.")}

        {:error, error} ->
          {:noreply, put_flash(socket, :error, humanize_error(error))}
      end
    end
  end

  def handle_event("create_token", %{"token" => params}, socket) do
    name = params["name"] |> blank_to_nil()

    if is_nil(name) do
      {:noreply, put_flash(socket, :error, "Dê um nome ao token.")}
    else
      case Accounts.issue_api_token(socket.assigns.current_user, %{name: name}) do
        {:ok, raw_token, token} ->
          {:noreply,
           socket
           |> assign(:new_token, %{id: token.id, value: raw_token})
           |> assign(:token_form, token_form())
           |> update(:token_count, &(&1 + 1))
           |> stream_insert(:api_tokens, token, at: 0)}

        {:error, error} ->
          {:noreply, put_flash(socket, :error, humanize_error(error))}
      end
    end
  end

  def handle_event("close_new_token", _params, socket) do
    {:noreply, assign(socket, :new_token, nil)}
  end

  def handle_event("revoke_token", %{"id" => id}, socket) do
    case Accounts.revoke_api_token(id, socket.assigns.current_user) do
      {:ok, token} ->
        {:noreply,
         socket
         |> stream_delete(:api_tokens, token)
         |> update(:token_count, &max(&1 - 1, 0))
         |> put_flash(:info, "Token revogado.")}

      {:error, _error} ->
        {:noreply, put_flash(socket, :error, "Token não encontrado.")}
    end
  end

  def handle_event("disconnect_google_calendar", _params, socket) do
    GoogleCalendar.disconnect(socket.assigns.current_user)

    {:noreply,
     socket
     |> assign(:google_connection, nil)
     |> put_flash(:info, "Google Agenda desconectado.")}
  end

  def handle_event("disconnect_notion", _params, socket) do
    Notion.disconnect(socket.assigns.current_user)

    {:noreply,
     socket
     |> assign(:notion_connection, nil)
     |> put_flash(:info, "Notion desconectado.")}
  end

  def handle_event("save_notion_parent_page", %{"notion_parent_page" => params}, socket) do
    case Notion.set_parent_page(socket.assigns.current_user, params["page_id"]) do
      {:ok, connection} ->
        {:noreply,
         socket
         |> assign(:notion_connection, connection)
         |> assign(:notion_parent_page_form, notion_parent_page_form())
         |> put_flash(:info, "Página do Notion configurada.")}

      {:error, :invalid_page_id} ->
        {:noreply,
         put_flash(socket, :error, "Isso não parece ser um ID ou link de página do Notion.")}

      {:error, :page_not_accessible} ->
        {:noreply,
         put_flash(
           socket,
           :error,
           "Não encontramos acesso a essa página. Compartilhe-a com a integração no Notion e tente de novo."
         )}

      {:error, :not_connected} ->
        {:noreply, put_flash(socket, :error, "Conecte o Notion antes de configurar a página.")}

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Não foi possível salvar a página agora.")}
    end
  end

  def handle_event("grant_gift_card", %{"gift_card" => params}, socket) do
    user = socket.assigns.current_user
    reason = String.trim(params["reason"] || "")

    with {:ok, amount} <- parse_positive_int(params["amount"]),
         true <- reason != "",
         {:ok, _entry} <- Priorities.grant_gift_card(user, amount, reason) do
      {:noreply,
       socket
       |> assign(:store_balance, Priorities.wallet_balance(user))
       |> assign(:gift_card_form, gift_card_form())
       |> put_flash(:info, "#{amount} pontos creditados.")}
    else
      _ -> {:noreply, put_flash(socket, :error, "Informe um valor válido e um motivo.")}
    end
  end

  def handle_event("save_point_defaults", %{"point_defaults" => params}, socket) do
    user = socket.assigns.current_user

    with {:ok, activity} <- parse_non_negative_int(params["activity_points"]),
         {:ok, activity_task} <- parse_non_negative_int(params["activity_task_points"]),
         {:ok, item} <- parse_non_negative_int(params["item_points"]),
         {:ok, habit} <- parse_non_negative_int(params["habit_points"]),
         {:ok, defaults} <-
           Priorities.save_point_defaults(user, %{
             activity_points: activity,
             activity_task_points: activity_task,
             item_points: item,
             habit_points: habit
           }) do
      {:noreply,
       socket
       |> assign(:point_defaults_form, point_defaults_form(defaults))
       |> put_flash(:info, "Pontuação padrão atualizada.")}
    else
      _ -> {:noreply, put_flash(socket, :error, "Informe valores válidos.")}
    end
  end

  # Streams populados no mount, dentro de uma seção que começa fechada
  # (:if={@tab == "store"} / :if={@store_tab == "products"}), não chegam a
  # ser enviados ao cliente até o contêiner aparecer de verdade no DOM — só
  # trocar a aba por `phx-click` não é um novo mount, então o insert original
  # se perde. Re-empurrar a stream (com `reset: true`) no momento em que a
  # aba abre garante que o catálogo apareça, em vez de ficar preso ao que
  # foi computado (e descartado) na primeira renderização.
  defp refresh_store_products(socket) do
    stream(socket, :store_products, Store.list_products(socket.assigns.current_user), reset: true)
  end

  defp parse_positive_int(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {int, ""} when int > 0 -> {:ok, int}
      _ -> :error
    end
  end

  defp parse_positive_int(_value), do: :error

  defp parse_non_negative_int(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {int, ""} when int >= 0 -> {:ok, int}
      _ -> :error
    end
  end

  defp parse_non_negative_int(_value), do: :error

  defp profile_form(user) do
    to_form(%{"name" => user.name || "", "email" => to_string(user.email)}, as: :profile)
  end

  defp password_form do
    to_form(
      %{"current_password" => "", "password" => "", "password_confirmation" => ""},
      as: :password
    )
  end

  defp token_form, do: to_form(%{"name" => ""}, as: :token)

  defp gift_card_form, do: to_form(%{"amount" => "", "reason" => ""}, as: :gift_card)

  defp point_defaults_form(defaults) do
    to_form(
      %{
        "activity_points" => to_string(defaults.activity_points),
        "activity_task_points" => to_string(defaults.activity_task_points),
        "item_points" => to_string(defaults.item_points),
        "habit_points" => to_string(defaults.habit_points)
      },
      as: :point_defaults
    )
  end

  defp tab_from_params(%{"tab" => tab}) when tab in @tabs, do: tab
  defp tab_from_params(_params), do: "profile"

  defp store_tab_from_params(%{"store_tab" => tab}) when tab in @store_tabs, do: tab
  defp store_tab_from_params(_params), do: "products"

  defp blank_to_nil(nil), do: nil

  defp blank_to_nil(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp humanize_error(%Ash.Error.Invalid{errors: errors}) do
    errors
    |> Enum.map(fn
      %{message: message} when is_binary(message) -> message
      other -> Exception.message(other)
    end)
    |> Enum.uniq()
    |> Enum.join(". ")
  end

  defp humanize_error(error), do: Exception.message(error)

  defp tab_class(active?) do
    [
      "flex items-center justify-center gap-2 rounded-2xl px-3 py-3 text-sm font-semibold transition lg:justify-start",
      if(active?,
        do: "bg-primary text-primary-content shadow-sm",
        else: "text-base-content/70 hover:bg-base-200 hover:text-base-content"
      )
    ]
  end

  # Pílula horizontal — mesmo visual da sub-navegação da Wish Store
  # (`WishStoreLive.Components.sub_nav/1`), pra barra de sub-abas da Loja
  # aqui em Configurações.
  defp subtab_class(true), do: "bg-primary text-primary-content shadow-sm"
  defp subtab_class(false), do: "bg-base-200 opacity-70 hover:opacity-100"

  defp format_datetime(datetime) do
    Calendar.strftime(datetime, "%d/%m/%Y às %H:%M")
  end

  defp last_used_label(nil), do: "ainda não utilizado"
  defp last_used_label(datetime), do: "último uso em #{format_datetime(datetime)}"

  defp google_configured? do
    Application.get_env(:quiz_project, :google_client_id) not in [nil, ""]
  end

  defp google_connection(user) do
    case Accounts.get_google_calendar_connection(user) do
      {:ok, connection} -> connection
      {:error, :not_found} -> nil
    end
  end

  defp google_calendar_url(connection) do
    "https://calendar.google.com/calendar/u/0/r?cid=" <>
      URI.encode_www_form(connection.calendar_id)
  end

  defp sync_status_label(%{last_synced_at: nil}), do: "ainda sem sincronização registrada"

  defp sync_status_label(%{last_synced_at: datetime}),
    do: "última sincronização em #{format_datetime(datetime)}"

  defp notion_configured? do
    Application.get_env(:quiz_project, :notion_client_id) not in [nil, ""]
  end

  defp notion_connection(user) do
    case Accounts.get_notion_connection(user) do
      {:ok, connection} -> connection
      {:error, :not_found} -> nil
    end
  end

  defp notion_parent_page_form, do: to_form(%{"page_id" => ""}, as: :notion_parent_page)

  defp notion_parent_page_label(%{parent_page_id: nil}),
    do: "nenhuma página configurada ainda"

  defp notion_parent_page_label(%{parent_page_id: page_id}),
    do: "página-pai: #{page_id}"
end
