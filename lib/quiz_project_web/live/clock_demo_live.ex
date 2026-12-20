defmodule QuizProjectWeb.ClockDemoLive do
  @moduledoc """
  Página mínima para criar contadores e abrir o mesmo `id` em outro
  dispositivo. Não entra na navbar de produto — o uso (pomodoro/timer)
  vem depois.
  """
  use QuizProjectWeb, :live_view

  alias QuizProject.Clocks

  @impl true
  def mount(_params, _session, socket) do
    owner_key = owner_key(socket.assigns.current_user)
    snapshots = Enum.map(Clocks.list_clocks(owner_key), &snapshot_for/1)

    {:ok,
     socket
     |> assign(
       page_title: "Contadores",
       owner_key: owner_key,
       form: create_form()
     )
     |> stream(:clocks, snapshots)}
  end

  @impl true
  def handle_event("validate", %{"clock" => params}, socket) do
    {:noreply, assign(socket, form: create_form(params))}
  end

  def handle_event("create", %{"clock" => params}, socket) do
    attrs = create_attrs(params)

    case Clocks.create_clock(socket.assigns.owner_key, attrs) do
      {:ok, clock} ->
        {:noreply, push_navigate(socket, to: ~p"/clocks/#{clock.id}")}

      {:error, _reason} ->
        {:noreply,
         socket
         |> assign(form: create_form(params))
         |> put_flash(:error, "Não foi possível criar o contador. Confira o modo e a duração.")}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_user={@current_user}
      notifications={@notifications}
      loose_captures_count={@loose_captures_count}
    >
      <div id="clocks-page" class="mx-auto max-w-3xl space-y-8">
        <div>
          <p class="text-xs font-semibold uppercase tracking-[0.18em] text-primary">Demo</p>
          <h1 class="mt-2 text-3xl font-bold tracking-tight">Contadores</h1>
          <p class="mt-2 text-sm leading-6 opacity-70">
            Cada contador é ancorado no relógio do servidor. Abra o mesmo link em outro
            aparelho da mesma conta para ver play, pause e o tempo sincronizados.
          </p>
        </div>

        <.form
          for={@form}
          id="clock-create-form"
          phx-change="validate"
          phx-submit="create"
          class="rounded-3xl border border-base-300 bg-base-100 p-5 shadow-sm sm:p-6"
        >
          <div class="grid gap-4 sm:grid-cols-2">
            <.input
              field={@form[:mode]}
              type="select"
              label="Modo"
              options={[{"Countdown", "countdown"}, {"Count-up", "countup"}]}
            />
            <.input
              field={@form[:duration_seconds]}
              type="number"
              label="Duração (segundos)"
              min="1"
              placeholder="60"
            />
          </div>
          <p class="mt-1 text-xs opacity-60">
            Countdown exige duração. Count-up pode ficar sem limite.
          </p>
          <button
            id="clock-create"
            type="submit"
            class="mt-5 inline-flex h-11 items-center gap-2 rounded-full bg-primary px-5 text-sm font-semibold text-primary-content shadow-sm transition hover:opacity-90"
          >
            <.icon name="hero-plus" class="size-4" /> Criar contador
          </button>
        </.form>

        <div id="clocks" phx-update="stream" class="space-y-3">
          <div
            id="clocks-empty"
            class="hidden only:block rounded-3xl border border-dashed border-base-300 p-10 text-center text-sm opacity-50"
          >
            Nenhum contador ainda.
          </div>
          <.link
            :for={{dom_id, clock} <- @streams.clocks}
            id={dom_id}
            navigate={~p"/clocks/#{clock.id}"}
            class="flex items-center justify-between gap-4 rounded-2xl border border-base-300 bg-base-100 px-4 py-4 transition hover:border-primary/40 hover:shadow-sm"
          >
            <div>
              <p class="font-semibold">{mode_label(clock.mode)}</p>
              <p class="mt-1 font-mono text-xs opacity-60">{clock.id}</p>
            </div>
            <div class="text-right">
              <p class="text-sm font-medium">{status_label(clock.status)}</p>
              <p class="mt-1 font-mono text-sm tabular-nums opacity-70">
                {display_ms(clock)}
              </p>
            </div>
          </.link>
        </div>
      </div>
    </Layouts.app>
    """
  end

  defp owner_key(%{id: id}), do: "user:#{id}"

  defp snapshot_for(clock) do
    {:ok, snapshot} = Clocks.snapshot(clock.id)
    snapshot
  end

  defp create_form(params \\ %{"mode" => "countdown", "duration_seconds" => "60"}) do
    to_form(params, as: :clock)
  end

  defp create_attrs(%{"mode" => mode} = params) do
    duration_ms =
      case Integer.parse(to_string(params["duration_seconds"] || "")) do
        {seconds, ""} when seconds > 0 -> seconds * 1000
        _ -> nil
      end

    %{mode: mode, duration_ms: duration_ms}
  end

  defp mode_label(:countdown), do: "Countdown"
  defp mode_label(:countup), do: "Count-up"
  defp mode_label(_), do: "Contador"

  defp status_label(:idle), do: "Parado"
  defp status_label(:running), do: "Rodando"
  defp status_label(:paused), do: "Pausado"
  defp status_label(:finished), do: "Finalizado"
  defp status_label(_), do: ""

  defp display_ms(%{mode: :countdown, remaining_ms: remaining}) when is_integer(remaining) do
    format_ms(remaining)
  end

  defp display_ms(%{elapsed_ms: elapsed}), do: format_ms(elapsed)

  defp format_ms(ms) when is_integer(ms) do
    total = div(max(ms, 0), 1000)
    hours = div(total, 3600)
    minutes = div(rem(total, 3600), 60)
    seconds = rem(total, 60)

    if hours > 0 do
      "#{hours}:#{pad(minutes)}:#{pad(seconds)}"
    else
      "#{pad(minutes)}:#{pad(seconds)}"
    end
  end

  defp pad(n), do: n |> Integer.to_string() |> String.pad_leading(2, "0")
end
