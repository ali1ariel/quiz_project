defmodule QuizProject.Clocks.Notifier do
  @moduledoc """
  PubSub do ciclo de vida de um contador. Qualquer LiveView (ou outro
  processo) inscrito em `clock:{id}` recebe o snapshot novo quando play,
  pause, reset ou o finish preguiçoso alteram o estado.

  Evento publicado: `{:clock_updated, snapshot}`.
  """

  alias Phoenix.PubSub
  alias QuizProject.Plans

  @pubsub QuizProject.PubSub

  def subscribe(clock_id), do: PubSub.subscribe(@pubsub, topic(clock_id))

  def topic(clock_id), do: "clock:#{clock_id}"

  def broadcast_updated(%{id: clock_id} = snapshot) do
    PubSub.broadcast(@pubsub, topic(clock_id), {:clock_updated, snapshot})
    broadcast_to_plan_owner(snapshot)
  end

  @doc """
  Tópico das execuções de plano de um usuário: avisa qualquer tela dele (a
  barra de navegação, por exemplo) sem precisar assinar cada contador.
  Evento publicado: `{:plan_run_updated, snapshot}`.
  """
  def subscribe_plan_runs(user_id), do: PubSub.subscribe(@pubsub, plan_runs_topic(user_id))

  def plan_runs_topic(user_id), do: "plan_runs:user:#{user_id}"

  defp broadcast_to_plan_owner(%{owner_key: "plan_run:" <> plan_id} = snapshot) do
    case Plans.get_plan(plan_id) do
      {:ok, %{owner_key: "user:" <> user_id}} ->
        PubSub.broadcast(@pubsub, plan_runs_topic(user_id), {:plan_run_updated, snapshot})

      _ ->
        :ok
    end
  end

  defp broadcast_to_plan_owner(_snapshot), do: :ok
end
