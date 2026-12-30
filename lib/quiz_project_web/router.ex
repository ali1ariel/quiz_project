defmodule QuizProjectWeb.Router do
  use QuizProjectWeb, :router

  import QuizProjectWeb.UserAuth

  get "/health", QuizProjectWeb.HealthController, :index

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {QuizProjectWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :fetch_current_user
    plug :ensure_participant_token
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  pipeline :api_authenticated do
    plug QuizProjectWeb.ApiAuth, :fetch_api_user
  end

  scope "/", QuizProjectWeb do
    pipe_through :browser

    get "/", PageController, :home
    get "/api/docs", PageController, :api_docs
    get "/privacy", PageController, :privacy
    get "/terms", PageController, :terms
    get "/attempt/:id/og.png", OgController, :result
    delete "/logout", AuthController, :logout

    live_session :public,
      on_mount: [{QuizProjectWeb.UserAuth, :mount_current_user}] do
      live "/q/:slug", QuizPublicLive
      live "/attempt/:id", AttemptLive
      live "/attempt/:id/result", ResultLive
    end
  end

  # Descoberta OAuth (RFC 9728 e RFC 8414). Sem pipeline: respondem JSON para
  # qualquer `Accept`, porque quem consulta é um cliente MCP, não um navegador.
  scope "/", QuizProjectWeb do
    get "/.well-known/oauth-protected-resource", OAuthMetadataController, :protected_resource

    get "/.well-known/oauth-protected-resource/api/mcp",
        OAuthMetadataController,
        :protected_resource

    get "/.well-known/oauth-authorization-server", OAuthMetadataController, :authorization_server
  end

  # Servidor de autorização OAuth 2.1 para clientes MCP (ex.: claude.ai).
  # Sem CSRF/sessão: são chamadas máquina-a-máquina, protegidas por PKCE.
  scope "/oauth", QuizProjectWeb do
    post "/register", OAuthController, :register
    post "/token", OAuthController, :token
    post "/revoke", OAuthController, :revoke
  end

  scope "/oauth", QuizProjectWeb do
    pipe_through [:browser, :require_authenticated_user]

    get "/authorize", OAuthController, :authorize
    post "/authorize", OAuthController, :decide
  end

  scope "/api", QuizProjectWeb.Api do
    pipe_through :api

    get "/openapi.json", OpenApiController, :show

    # Sem sessão/CSRF de propósito: o Google não carrega cookie nenhum.
    # Verificação é o `X-Goog-Channel-Token` contra o hash salvo na conexão
    # (ver `GoogleCalendarWebhookController`).
    post "/google/calendar/webhook", GoogleCalendarWebhookController, :notify
  end

  scope "/api/v1", QuizProjectWeb.Api do
    pipe_through :api

    post "/auth/tokens", AuthController, :create
  end

  scope "/api/v1", QuizProjectWeb.Api do
    pipe_through [:api, :api_authenticated]

    delete "/auth/token", AuthController, :delete

    get "/quizzes", QuizController, :index
    post "/quizzes", QuizController, :create
    post "/quizzes/import", QuizController, :import
    get "/quizzes/:id", QuizController, :show
    patch "/quizzes/:id", QuizController, :update
    post "/quizzes/:id/drafts", QuizController, :create_draft

    get "/quiz-versions/:id", VersionController, :show
    patch "/quiz-versions/:id", VersionController, :update
    post "/quiz-versions/:id/questions", QuestionController, :create
    post "/quiz-versions/:id/validate", VersionController, :validate
    post "/quiz-versions/:id/publish", VersionController, :publish

    patch "/questions/:id", QuestionController, :update
    delete "/questions/:id", QuestionController, :delete

    post "/study/import", StudyController, :import

    get "/metrics", MetricsController, :index

    get "/body-metrics", BodyMetricsController, :index
    post "/body-metrics", BodyMetricsController, :create
    get "/body-metrics/:id", BodyMetricsController, :show
    patch "/body-metrics/:id", BodyMetricsController, :update
    delete "/body-metrics/:id", BodyMetricsController, :delete
    post "/body-metrics/openscale", OpenScaleController, :webhook

    get "/health/records", HealthRecordController, :index

    post "/products", ProductController, :create

    get "/plans", PlanController, :index
    post "/plans/import", PlanController, :import
    get "/plans/:id/export", PlanController, :export
  end

  # Fora de `/api/v1`: é o caminho fixo no app Quizzes Health.
  scope "/api", QuizProjectWeb.Api do
    pipe_through [:api, :api_authenticated]

    post "/health/ingest", HealthIngestController, :create
  end

  scope "/api", QuizProjectWeb do
    pipe_through [:api, :api_authenticated]

    post "/mcp", McpController, :handle
    get "/mcp", McpController, :method_not_allowed
    delete "/mcp", McpController, :method_not_allowed
  end

  scope "/", QuizProjectWeb do
    pipe_through [:browser, :redirect_if_authenticated]

    get "/login", AuthController, :login_form
    post "/login", AuthController, :login
    get "/register", AuthController, :register_form
    post "/register", AuthController, :register
  end

  scope "/", QuizProjectWeb do
    pipe_through [:browser, :require_authenticated_user]

    get "/contents/:id/book.css", BookStyleController, :show
    get "/contents/:id/images/*path", BookImageController, :show
    get "/wish-store/products/:product_id/images/:id", ProductImageController, :show
    get "/plans/:id/export", PlanExportController, :show

    # Antigas telas do contador: seguem funcionando como atalho para a aba nova.
    get "/clocks", ClockRedirectController, :index
    get "/clocks/:id", ClockRedirectController, :index

    # Vínculo de conta (não login): fica junto de /settings, sob o pipeline
    # autenticado, não sob o pipeline de /login e /register.
    get "/settings/google/connect", GoogleAuthController, :connect
    get "/settings/google/callback", GoogleAuthController, :callback

    live_session :authenticated,
      on_mount: [
        {QuizProjectWeb.UserAuth, :ensure_authenticated},
        {QuizProjectWeb.UserAuth, :notify_attempts},
        {QuizProjectWeb.UserAuth, :notify_loose_captures},
        {QuizProjectWeb.UserAuth, :notify_running_plan}
      ] do
      live "/dashboard", DashboardLive
      live "/today", KanbanLive
      live "/today/upcoming", KanbanLive.Upcoming
      live "/today/calendar", KanbanLive.Calendar
      live "/settings", SettingsLive

      # Única tela de cadastro/edição de produto do app — vinculada à lista
      # de produtos de Configurações, não à Wish Store (ver
      # `SettingsLive.ProductForm`). `/new` antes de `/:id/edit` pelo mesmo
      # motivo dos grupos abaixo: o roteador casa na ordem declarada.
      live "/settings/products/new", SettingsLive.ProductForm, :new
      live "/settings/products/:id/edit", SettingsLive.ProductForm, :edit

      # Rotinas ficam em Configurações, fora do Kanban/Prioridades, de propósito.
      live "/settings/routines/new", SettingsLive.RoutineForm, :new
      live "/settings/routines/:id/edit", SettingsLive.RoutineForm, :edit
      live "/quiz/:version_id/edit", QuizEditorLive
      live "/quiz/:quiz_id/manage", QuizManageLive
      live "/quiz/:quiz_id/evolution", QuizEvolutionLive

      live "/study", AdaptiveStudyLive.Index
      live "/study/new", AdaptiveStudyLive.Upload
      live "/study/:id/curate", AdaptiveStudyLive.Curate, :curate
      live "/study/:id/curate/map", AdaptiveStudyLive.Curate, :map

      # Leitura é seção própria: ciclo de vida, volume e estado não têm
      # interseção com a curadoria. `/new` vem antes de `/:id` porque o
      # roteador casa na ordem em que as rotas são declaradas.
      live "/contents", ContentsLive.Index
      live "/contents/new", ContentsLive.Upload
      live "/contents/:id", ContentsLive.Read
      live "/contents/:id/:chapter", ContentsLive.Read, :chapter

      # Gerenciamento pessoal por categorias e itens. `/ranking` e `/items` vêm
      # antes de `/:id` pelo mesmo motivo do grupo acima: o roteador casa na
      # ordem em que as rotas são declaradas.
      live "/priorities", PrioritiesLive.Index
      live "/priorities/ranking", PrioritiesLive.Ranking
      live "/priorities/items", PrioritiesLive.Browse
      live "/priorities/archived", PrioritiesLive.Browse, :archived
      live "/priorities/history", PrioritiesLive.History
      live "/priorities/:id", PrioritiesLive.Show

      # A loja é a tela padrão (`/wish-store`); a carteira é a aba secundária.
      # `/wallet` vem antes de `/:id` pelo mesmo motivo dos grupos acima: o
      # roteador casa na ordem em que as rotas são declaradas.
      live "/wish-store", WishStoreLive.Store
      live "/wish-store/wallet", WishStoreLive.Wallet
      live "/wish-store/:id", WishStoreLive.Show

      # Planos de cronômetros. `/new` antes de `/:id`.
      live "/plans", PlansLive.Index
      live "/plans/new", PlansLive.Form
      live "/plans/:id", PlansLive.Show
      live "/plans/:id/edit", PlansLive.Form
      live "/plans/:id/run", PlansLive.Run
      live "/plans/:id/history", PlansLive.ExecutionIndex
      live "/plans/:id/history/:session_id", PlansLive.ExecutionShow

      live "/body-metrics", BodyMetricsLive.Index
      live "/body-metrics/day", BodyMetricsLive.Day, :summary
      live "/body-metrics/sleep", BodyMetricsLive.Day, :sleep
      live "/body-metrics/activity", BodyMetricsLive.Day, :activity
    end
  end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:quiz_project, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: QuizProjectWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end
end
