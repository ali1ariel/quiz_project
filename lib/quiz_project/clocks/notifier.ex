defmodule QuizProject.Clocks.Notifier do
  @moduledoc """
  PubSub do ciclo de vida de um contador. Qualquer LiveView (ou outro
  processo) inscrito em `clock:{id}` recebe o snapshot novo quando play,
  pause, reset ou o finish preguiçoso alteram o estado.

  Evento publicado: `{:clock_updated, snapshot}`.
  """

  alias Phoenix.PubSub

  @pubsub QuizProject.PubSub

  def subscribe(clock_id), do: PubSub.subscribe(@pubsub, topic(clock_id))

  def topic(clock_id), do: "clock:#{clock_id}"

  def broadcast_updated(%{id: clock_id} = snapshot) do
    PubSub.broadcast(@pubsub, topic(clock_id), {:clock_updated, snapshot})
  end
end
