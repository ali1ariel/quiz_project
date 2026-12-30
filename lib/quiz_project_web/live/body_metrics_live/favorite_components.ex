defmodule QuizProjectWeb.BodyMetricsLive.FavoriteComponents do
  @moduledoc "Lista de períodos favoritos e a folha que os mostra no celular."
  use QuizProjectWeb, :html

  alias QuizProject.Priorities.Clock
  alias QuizProjectWeb.BodyMetricsLive.Period

  import QuizProjectWeb.BodyMetricsLive.Components, only: [segmented: 1]

  attr :id, :string, required: true, doc: "prefixo dos ids, um por lugar em que a lista aparece"
  attr :favorites, :list, required: true
  attr :query, :list, required: true, doc: "período aberto, para marcar o favorito dele"
  attr :manage?, :boolean, required: true

  def favorite_list(assigns) do
    assigns = assign(assigns, today: Clock.today())

    ~H"""
    <ul id={"#{@id}-list"} class="divide-y divide-base-300">
      <li :for={favorite <- @favorites} class="flex items-center gap-1">
        <button
          type="button"
          id={"#{@id}-#{favorite.id}"}
          phx-click="favorite_apply"
          phx-value-id={favorite.id}
          aria-current={Period.favorite_query(favorite) == @query && "true"}
          class="flex min-h-14 min-w-0 flex-1 items-center gap-2.5 rounded-xl px-2 text-left transition hover:bg-base-300 aria-[current=true]:bg-primary/10"
        >
          <.icon name="hero-star-solid" class="size-4 flex-none text-primary" />
          <span class="min-w-0 flex-1">
            <span class="block truncate text-sm font-bold">{favorite.name}</span>
            <span class="block text-xs opacity-60">
              {Period.describe(favorite.starts_on, favorite.ends_on)}
            </span>
          </span>
          <span :if={!@manage?} class="whitespace-nowrap text-xs opacity-60">
            {Period.days_label(favorite.starts_on, favorite.ends_on || @today)}
          </span>
        </button>
        <%= if @manage? do %>
          <button
            type="button"
            id={"#{@id}-edit-#{favorite.id}"}
            phx-click="picker_edit"
            phx-value-id={favorite.id}
            aria-label={"Editar #{favorite.name}"}
            class="flex size-11 flex-none items-center justify-center rounded-full opacity-70 transition hover:bg-base-300 hover:opacity-100"
          >
            <.icon name="hero-pencil-square" class="size-5" />
          </button>
          <button
            type="button"
            id={"#{@id}-delete-#{favorite.id}"}
            phx-click="picker_delete"
            phx-value-id={favorite.id}
            data-confirm={"Excluir o período “#{favorite.name}”?"}
            aria-label={"Excluir #{favorite.name}"}
            class="flex size-11 flex-none items-center justify-center rounded-full text-error transition hover:bg-error/10"
          >
            <.icon name="hero-trash" class="size-5" />
          </button>
        <% end %>
      </li>
    </ul>
    """
  end

  def no_favorites(assigns) do
    ~H"""
    <div class="flex flex-col items-center gap-2 py-4 text-center">
      <.icon name="hero-star" class="size-7 text-primary" />
      <strong class="text-sm">Nenhum período favorito</strong>
      <span class="text-xs opacity-60">
        Salve um intervalo, como o começo de uma dieta, para voltar a ele com um toque.
      </span>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :mode, :atom, required: true

  def mode_toggle(assigns) do
    ~H"""
    <.segmented
      id={@id}
      label="Tipo de período"
      event="picker_mode"
      options={[%{id: "between", text: "Entre datas"}, %{id: "since", text: "Desde uma data"}]}
      active={to_string(@mode)}
      stretch
    />
    """
  end

  attr :picker, :map, required: true
  attr :favorites, :list, required: true
  attr :query, :list, required: true

  def sheet(assigns) do
    ~H"""
    <div id="body-metrics-sheet" class="fixed inset-0 z-[60] flex flex-col justify-end md:hidden">
      <button
        type="button"
        phx-click="picker_cancel"
        aria-label="Fechar"
        class="min-h-16 flex-1 bg-black/35"
      ></button>
      <div
        role="dialog"
        aria-label={title(@picker)}
        class="max-h-[85dvh] space-y-3 overflow-y-auto rounded-t-3xl bg-base-200 px-4 pb-6 pt-3 shadow-xl"
      >
        <div class="flex items-center justify-between">
          <h2 class="text-lg font-bold">{title(@picker)}</h2>
          <button
            type="button"
            phx-click="picker_cancel"
            aria-label="Fechar"
            class="flex size-11 items-center justify-center rounded-full transition hover:bg-base-300"
          >
            <.icon name="hero-x-mark" class="size-5" />
          </button>
        </div>

        <%= case @picker.step do %>
          <% :list -> %>
            <.no_favorites :if={@favorites == []} />
            <.favorite_list
              :if={@favorites != []}
              id="body-metrics-sheet-fav"
              favorites={@favorites}
              query={@query}
              manage?={false}
            />
            <button
              type="button"
              id="body-metrics-fav-new"
              phx-click="picker_step"
              phx-value-step="editor"
              class="flex min-h-12 w-full items-center justify-center gap-1.5 rounded-full border border-primary text-sm font-bold text-primary transition hover:bg-primary/10"
            >
              <.icon name="hero-plus" class="size-5" /> Novo período
            </button>
            <.step_link id="body-metrics-fav-dates" step="dates" icon="hero-calendar">
              Escolher datas sem salvar
            </.step_link>
            <.step_link :if={@favorites != []} id="body-metrics-fav-manage" step="manage">
              Gerenciar favoritos
            </.step_link>
          <% :manage -> %>
            <.no_favorites :if={@favorites == []} />
            <.favorite_list
              id="body-metrics-sheet-fav"
              favorites={@favorites}
              query={@query}
              manage?
            />
            <p class="text-xs opacity-60">Excluir um favorito não apaga nenhum registro.</p>
            <button
              type="button"
              id="body-metrics-fav-done"
              phx-click="picker_step"
              phx-value-step="list"
              class="min-h-12 w-full rounded-full bg-primary text-sm font-bold text-primary-content transition hover:brightness-110"
            >
              Concluir
            </button>
          <% _editing -> %>
            <.editor picker={@picker} />
        <% end %>
      </div>
    </div>
    """
  end

  attr :id, :string, required: true
  attr :step, :string, required: true
  attr :icon, :string, default: nil
  slot :inner_block, required: true

  defp step_link(assigns) do
    ~H"""
    <button
      type="button"
      id={@id}
      phx-click="picker_step"
      phx-value-step={@step}
      class="flex min-h-11 w-full items-center justify-center gap-1.5 text-sm font-semibold"
    >
      <.icon :if={@icon} name={@icon} class="size-4" />
      {render_slot(@inner_block)}
    </button>
    """
  end

  attr :picker, :map, required: true

  # O primeiro botão de envio é o que o Enter aciona.
  defp editor(assigns) do
    assigns = assign(assigns, save?: assigns.picker.step == :editor)

    ~H"""
    <.mode_toggle id="body-metrics-sheet-mode" mode={@picker.mode} />
    <form id="body-metrics-range" phx-change="picker_form" phx-submit="range" class="space-y-2">
      <div class="grid grid-cols-2 gap-2">
        <.input type="date" name="from" id="body-metrics-from" value={@picker.from} label="De" />
        <.input
          :if={@picker.mode == :between}
          type="date"
          name="to"
          id="body-metrics-to"
          value={@picker.to}
          label="Até"
        />
        <div :if={@picker.mode == :since} class="fieldset mb-2">
          <span class="label mb-1">Até</span>
          <span class="flex min-h-10 items-center rounded-lg border border-dashed border-base-300 px-3 text-sm">
            hoje, sempre
          </span>
        </div>
      </div>
      <p id="body-metrics-sheet-summary" class="text-xs opacity-60">{Period.summary(@picker)}</p>
      <.input
        :if={@save?}
        type="text"
        name="name"
        id="body-metrics-sheet-name"
        value={@picker.name}
        label="Nome (opcional)"
        maxlength="60"
      />
      <p :if={@picker.error} class="text-sm text-error">{@picker.error}</p>
      <button
        :if={@save?}
        type="submit"
        name="save"
        value="1"
        id="body-metrics-sheet-save"
        class="flex min-h-12 w-full items-center justify-center gap-1.5 rounded-full bg-primary text-sm font-bold text-primary-content transition hover:brightness-110"
      >
        <.icon name="hero-star-solid" class="size-4" /> Salvar e aplicar
      </button>
      <button
        type="submit"
        name="save"
        value="0"
        id="body-metrics-sheet-apply"
        class={[
          "min-h-11 w-full rounded-full text-sm font-semibold",
          !@save? && "bg-primary text-primary-content"
        ]}
      >
        {if @save?, do: "Aplicar sem salvar", else: "Aplicar"}
      </button>
    </form>
    """
  end

  defp title(%{step: :list}), do: "Períodos"
  defp title(%{step: :manage}), do: "Gerenciar favoritos"
  defp title(%{step: :dates}), do: "Escolher datas"
  defp title(%{editing: nil}), do: "Novo período"
  defp title(_picker), do: "Editar período"
end
