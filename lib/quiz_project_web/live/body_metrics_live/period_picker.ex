defmodule QuizProjectWeb.BodyMetricsLive.PeriodPicker do
  @moduledoc """
  Eventos do seletor de período e dos favoritos, os mesmos nas quatro abas de
  Saúde. Liga-se à tela por `setup/2`; os atalhos (1 d, 7 d…) ficam com ela.
  """
  import Phoenix.Component, only: [assign: 2]
  import Phoenix.LiveView

  alias QuizProject.BodyMetrics
  alias QuizProject.Priorities.Clock
  alias QuizProjectWeb.BodyMetricsLive.Period
  alias QuizProjectWeb.BodyMetricsLive.Tabs

  @doc "`view` é a aba para onde o intervalo escolhido leva; `nil` usa a `live_action`."
  def setup(socket, view \\ nil) do
    socket
    |> assign(picker: nil, picker_view: view)
    |> load_favorites()
    |> attach_hook(:period_picker, :handle_event, &handle/3)
  end

  defp handle("preset", %{"id" => "custom"}, socket),
    do: {:halt, assign(socket, picker: Period.new_picker(socket.assigns))}

  defp handle("picker_cancel", _params, socket), do: {:halt, assign(socket, picker: nil)}

  defp handle("favorite_apply", %{"id" => id}, socket) do
    case favorite(socket, id) do
      nil -> {:halt, socket}
      favorite -> {:halt, go(socket, Period.favorite_query(favorite))}
    end
  end

  defp handle(event, params, %{assigns: %{picker: %{} = picker}} = socket),
    do: handle_open(event, params, picker, socket)

  defp handle(_event, _params, socket), do: {:cont, socket}

  defp handle_open("picker_month", %{"step" => step}, picker, socket) when step in ~w(-1 1) do
    month = Date.shift(picker.month, month: String.to_integer(step))
    put(socket, %{picker | month: month})
  end

  defp handle_open("picker_day", %{"date" => date}, picker, socket) do
    case Date.from_iso8601(date) do
      {:ok, day} -> put(socket, Period.pick_day(picker, day))
      _ -> {:halt, socket}
    end
  end

  defp handle_open("picker_mode", %{"id" => mode}, picker, socket)
       when mode in ~w(between since) do
    mode = String.to_existing_atom(mode)
    put(socket, %{picker | mode: mode, to: nil, error: nil})
  end

  defp handle_open("picker_step", %{"step" => step}, picker, socket)
       when step in ~w(list dates editor manage) do
    blank = Period.blank_picker()
    picker = %{picker | step: String.to_existing_atom(step), error: nil}

    # "Novo período" e "Escolher datas" não herdam o favorito que estava em edição.
    picker =
      if step in ~w(dates editor) and picker.editing,
        do: %{blank | step: picker.step},
        else: picker

    put(socket, picker)
  end

  defp handle_open("picker_edit", %{"id" => id}, picker, socket) do
    case favorite(socket, id) do
      nil ->
        {:halt, socket}

      favorite ->
        put(socket, %{
          picker
          | step: :editor,
            editing: favorite.id,
            name: favorite.name,
            mode: if(favorite.ends_on, do: :between, else: :since),
            from: favorite.starts_on,
            to: favorite.ends_on,
            month: Date.beginning_of_month(favorite.ends_on || Clock.today()),
            error: nil
        })
    end
  end

  defp handle_open("picker_delete", %{"id" => id}, picker, socket) do
    BodyMetrics.delete_favorite_period(socket.assigns.current_user, id)
    picker = if picker.editing == id, do: %{Period.blank_picker() | step: :manage}, else: picker

    {:halt, socket |> assign(picker: picker) |> load_favorites()}
  end

  defp handle_open("picker_form", params, picker, socket), do: put(socket, fill(picker, params))

  defp handle_open("picker_apply", _params, picker, socket),
    do: {:halt, apply_period(socket, picker)}

  defp handle_open("picker_save", params, picker, socket),
    do: {:halt, save(socket, fill(picker, params))}

  # Formulário do celular: entre datas, os dois campos são obrigatórios.
  defp handle_open("range", params, picker, socket) do
    picker = fill(picker, params)

    cond do
      picker.mode == :between and is_nil(picker.to) -> put(socket, picker)
      params["save"] == "1" -> {:halt, save(socket, picker)}
      true -> {:halt, apply_period(socket, picker)}
    end
  end

  defp handle_open(_event, _params, _picker, socket), do: {:cont, socket}

  defp put(socket, picker), do: {:halt, assign(socket, picker: picker)}

  # Só mexe no que o formulário enviou.
  defp fill(picker, params) do
    Enum.reduce(params, picker, fn
      {"from", text}, picker -> %{picker | from: parse(text)}
      {"to", text}, picker -> %{picker | to: parse(text)}
      {"name", name}, picker -> %{picker | name: name}
      _, picker -> picker
    end)
  end

  defp parse(text) do
    case Date.from_iso8601(text) do
      {:ok, date} -> date
      _ -> nil
    end
  end

  defp apply_period(socket, picker) do
    case Period.bounds(picker) do
      nil -> assign(socket, picker: picker)
      {from, to} -> go(socket, Period.favorite_query(%{starts_on: from, ends_on: to}))
    end
  end

  defp save(socket, picker) do
    with {from, to} <- Period.bounds(picker),
         attrs = %{name: name(picker.name, from, to), starts_on: from, ends_on: to},
         {:ok, favorite} <-
           BodyMetrics.save_favorite_period(socket.assigns.current_user, attrs, picker.editing) do
      socket |> load_favorites() |> go(Period.favorite_query(favorite))
    else
      nil -> assign(socket, picker: picker)
      {:error, _} -> assign(socket, picker: %{picker | error: "Não foi possível salvar."})
    end
  end

  defp name(name, from, to) do
    case String.trim(name) do
      "" -> Period.describe(from, to)
      name -> name
    end
  end

  defp go(socket, query) do
    view = socket.assigns.picker_view || socket.assigns.live_action

    socket
    |> assign(picker: nil)
    |> push_patch(to: Tabs.period_path(view, query))
  end

  defp favorite(socket, id), do: Enum.find(socket.assigns.favorites, &(&1.id == id))

  defp load_favorites(socket),
    do: assign(socket, favorites: BodyMetrics.list_favorite_periods(socket.assigns.current_user))
end
