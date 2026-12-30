defmodule QuizProjectWeb.BodyMetricsLive.ImportModal do
  @moduledoc """
  Importação de CSV: o modal (escolher o arquivo, conferir a prévia, gravar) e
  os eventos dele, ligados à tela que o usa por `setup/1`.
  """
  use QuizProjectWeb, :html

  alias QuizProject.BodyMetrics

  import Phoenix.LiveView

  @doc "Prepara o upload e os eventos do modal no `mount` da tela."
  def setup(socket) do
    socket
    |> reset_import(false)
    |> allow_upload(:csv,
      accept: ~w(.csv),
      max_entries: 1,
      max_file_size: 2_000_000,
      auto_upload: true,
      progress: &handle_progress/3
    )
    |> attach_hook(:csv_import, :handle_event, &handle_import_event/3)
  end

  defp handle_import_event("open_import", _params, socket),
    do: {:halt, reset_import(socket, true)}

  defp handle_import_event("close_import", _params, socket) do
    socket =
      Enum.reduce(socket.assigns.uploads.csv.entries, socket, &cancel_upload(&2, :csv, &1.ref))

    {:halt, reset_import(socket, false)}
  end

  defp handle_import_event("validate_import", _params, socket), do: {:halt, socket}

  defp handle_import_event("import", _params, %{assigns: %{preview: %{} = preview}} = socket) do
    case BodyMetrics.import_measurements(socket.assigns.current_user, preview) do
      {:ok, count} ->
        {:halt, socket |> reset_import(false) |> put_flash(:info, imported_message(count))}

      {:error, _} ->
        {:halt, assign(socket, import_error: "Não foi possível gravar as medições.")}
    end
  end

  defp handle_import_event("import", _params, socket), do: {:halt, socket}
  defp handle_import_event(_event, _params, socket), do: {:cont, socket}

  defp handle_progress(:csv, %{done?: true} = entry, socket) do
    content =
      consume_uploaded_entry(socket, entry, fn %{path: path} -> {:ok, File.read!(path)} end)

    socket = assign(socket, file_name: entry.client_name)

    case BodyMetrics.preview_import(socket.assigns.current_user, content) do
      {:ok, preview} -> {:noreply, assign(socket, preview: preview, import_error: nil)}
      {:error, message} -> {:noreply, assign(socket, preview: nil, import_error: message)}
    end
  end

  defp handle_progress(:csv, _entry, socket), do: {:noreply, socket}

  defp reset_import(socket, open?) do
    assign(socket, import_open?: open?, file_name: nil, preview: nil, import_error: nil)
  end

  defp imported_message(1), do: "1 medição importada."
  defp imported_message(count), do: "#{count} medições importadas."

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
