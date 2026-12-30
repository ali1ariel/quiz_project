# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

# These enable behaviors that will become the default in the next major
# version of Ash. Setting them now opts your application into the new
# behavior and ensures a seamless upgrade. See the backwards compatibility
# guide for an explanation of each setting:
# https://hexdocs.pm/ash/backwards-compatibility-config.html
config :ash,
  allow_forbidden_field_for_relationships_by_default?: true,
  include_embedded_source_by_default?: false,
  show_keysets_for_all_actions?: false,
  default_page_type: :keyset,
  policies: [no_filter_static_forbidden_reads?: false],
  keep_read_action_loads_when_loading?: false,
  default_actions_require_atomic?: true,
  read_action_after_action_hooks_in_order?: true,
  bulk_actions_default_to_errors?: true,
  transaction_rollback_on_error?: true,
  redact_sensitive_values_in_errors?: true,
  known_types: [AshPostgres.Timestamptz, AshPostgres.TimestamptzUsec]

config :spark,
  formatter: [
    remove_parens?: true,
    "Ash.Resource": [
      section_order: [
        :postgres,
        :resource,
        :code_interface,
        :actions,
        :policies,
        :pub_sub,
        :preparations,
        :changes,
        :validations,
        :multitenancy,
        :attributes,
        :relationships,
        :calculations,
        :aggregates,
        :identities
      ]
    ],
    "Ash.Domain": [section_order: [:resources, :policies, :authorization, :domain, :execution]]
  ]

config :quiz_project,
  ecto_repos: [QuizProject.Repo],
  ash_domains: [
    QuizProject.Accounts,
    QuizProject.Quizzes,
    QuizProject.Attempts,
    QuizProject.Notifications,
    QuizProject.AdaptiveStudy,
    QuizProject.Priorities,
    QuizProject.Store,
    QuizProject.Clocks,
    QuizProject.Plans,
    QuizProject.Routines,
    QuizProject.BodyMetrics
  ],
  generators: [timestamp_type: :utc_datetime]

# Modelo padrão de cada provedor de IA. Esta é a única fonte: `runtime.exs` só
# sobrescreve quando a variável de ambiente existe, e `QuizProject.AI` lê daqui
# sem fallback próprio — assim não há um segundo lugar para envelhecer.
#
# Trocar de modelo é editar estas três linhas e a tabela `@models` em
# `lib/quiz_project/ai.ex`. O procedimento está em `priv/docs/modelos_de_ia.md`.
config :quiz_project,
  openai_model: "gpt-5.6-sol",
  gemini_model: "gemini-3.6-flash",
  anthropic_model: "claude-opus-5"

# Configure the endpoint
config :quiz_project, QuizProjectWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: QuizProjectWeb.ErrorHTML, json: QuizProjectWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: QuizProject.PubSub,
  live_view: [signing_salt: "dnbWL75o"]

# Configure LiveView
config :phoenix_live_view,
  # the attribute set on all root tags. Used for Phoenix.LiveView.ColocatedCSS.
  root_tag_attribute: "phx-r"

# Configure the mailer
#
# By default it uses the "Local" adapter which stores the emails
# locally. You can see the emails in your browser, at "/dev/mailbox".
#
# For production it's recommended to configure a different adapter
# at the `config/runtime.exs`.
config :quiz_project, QuizProject.Mailer, adapter: Swoosh.Adapters.Local

# Imagens dos livros ficam em disco, não no banco: são bytes estáticos, e servi-los
# pelo Postgres gastaria uma conexão do pool por arquivo. Em produção o caminho
# precisa apontar para um volume que sobreviva ao deploy (veja runtime.exs).
config :quiz_project, :book_images_dir, Path.expand("priv/book_images")

# Mesmo racional das imagens de livro: bytes de imagem de produto da Wish
# Store ficam em disco, não no banco (veja `QuizProject.Store.ImageStore`).
config :quiz_project, :store_images_dir, Path.expand("priv/store_images")

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  quiz_project: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.3.0",
  quiz_project: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# ChromicPDF (Chrome headless) para gerar os cards de preview de link.
# session_pool size 1 + on_demand + --disable-dev-shm-usage são calibrados
# para uma instância com pouca RAM: nunca sobe dois Chromes ao mesmo tempo e
# não mantém o navegador residente ocioso.
config :quiz_project, :chromic_pdf,
  chrome_executable: "/usr/bin/google-chrome-stable",
  on_demand: true,
  session_pool: [size: 1, timeout: 20_000],
  chrome_args: ["--no-sandbox", "--disable-dev-shm-usage"]

# Cliente HTTP e codec do ex_aws (usado só pela lista de autorização de IA,
# que lê o SSM Parameter Store). Sem segredo aqui — credencial e região
# entram por variável de ambiente no runtime.exs, porque mudam por ambiente
# e config.exs é compilado junto com o release.
config :ex_aws,
  json_codec: Jason,
  http_client: QuizProject.Aws.ReqHttpClient

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
