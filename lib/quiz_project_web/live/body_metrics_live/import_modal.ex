defmodule QuizProjectWeb.BodyMetricsLive.ImportModal do
  @moduledoc "Modal de importação de CSV: escolher o arquivo, conferir a prévia e gravar."
  use QuizProjectWeb, :html

  attr :upload, :any, required: true
  attr :file_name, :string, default: nil
  attr :preview, :map, default: nil
  attr :error, :string, default: nil

  def import_modal(assigns) do
    ~H"""
    <div
      class="fixed inset-0 z-[60] flex items-start justify-center overflow-y-auto bg-black/55 p-4 pt-24"
      phx-window-keydown="close_import"
      phx-key="escape"
    >
      <div
        id="body-metrics-import"
        role="dialog"
        aria-modal="true"
        aria-labelledby="body-metrics-import-title"
        class="w-full max-w-md space-y-4 rounded-2xl bg-base-100 p-5 shadow-xl"
      >
        <h2 id="body-metrics-import-title" class="text-lg font-semibold">Importar medições</h2>

        <form id="body-metrics-import-form" phx-change="validate_import" phx-submit="import">
          <label
            phx-drop-target={@upload.ref}
            class="flex cursor-pointer flex-col items-center gap-2 rounded-xl border-2 border-dashed border-base-300 p-5 text-center transition hover:border-primary/60 focus-within:border-primary"
          >
            <.icon name="hero-arrow-up-tray" class="size-5" />
            <span class="break-all text-sm font-semibold">
              {@file_name || "Arraste um CSV ou escolha do computador"}
            </span>
            <span class="text-xs opacity-60">Formato do openScale, peso em kg, até 2 MB</span>
            <.live_file_input upload={@upload} class="sr-only" />
          </label>

          <p :if={@error} id="body-metrics-import-error" class="mt-3 text-sm text-error">{@error}</p>
          <p :for={err <- upload_errors(@upload)} class="mt-3 text-sm text-error">
            {upload_message(err)}
          </p>
          <%= for entry <- @upload.entries, err <- upload_errors(@upload, entry) do %>
            <p class="mt-3 text-sm text-error">{upload_message(err)}</p>
          <% end %>

          <dl :if={@preview} id="body-metrics-import-preview" class="mt-4 space-y-1.5 text-sm">
            <div
              :for={
                {label, count} <- [
                  {"Medições novas", length(@preview.new)},
                  {"Já existentes", @preview.existing},
                  {"Linhas mescladas (mesmo minuto)", @preview.merged},
                  {"Ignoradas (só peso)", @preview.weight_only}
                ]
              }
              class="flex justify-between gap-4"
            >
              <dt>{label}</dt>
              <dd class="font-semibold tabular-nums">{count}</dd>
            </div>
          </dl>

          <div class="mt-4 flex gap-2">
            <button
              type="button"
              phx-click="close_import"
              class="h-11 flex-1 rounded-full border border-base-300 font-semibold transition hover:border-primary"
            >
              Cancelar
            </button>
            <button
              type="submit"
              id="body-metrics-import-confirm"
              disabled={is_nil(@preview) or @preview.new == []}
              phx-disable-with="Importando..."
              class="h-11 flex-1 rounded-full bg-primary font-semibold text-primary-content transition hover:brightness-110 disabled:opacity-40"
            >
              Importar {@preview && length(@preview.new)}
            </button>
          </div>
        </form>
      </div>
    </div>
    """
  end

  defp upload_message(:too_large), do: "Arquivo maior que 2 MB."
  defp upload_message(:not_accepted), do: "Escolha um arquivo .csv."
  defp upload_message(:too_many_files), do: "Envie um arquivo por vez."
  defp upload_message(_), do: "Não foi possível enviar o arquivo."
end
