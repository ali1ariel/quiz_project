defmodule QuizProject.Plans.Notifier do
  @moduledoc """
  PubSub da lista de planos (e templates) de um dono. Quem assina
  `plans:{owner_key}` recebe `{:plan_saved, plan}` quando um plano é criado,
  desarquivado ou tem nome, descrição ou árvore alterados, e
  `{:plan_archived, plan}` quando é arquivado.
  """

  alias Phoenix.PubSub

  @pubsub QuizProject.PubSub

  def subscribe(owner_key), do: PubSub.subscribe(@pubsub, topic(owner_key))

  def topic(owner_key), do: "plans:#{owner_key}"

  def broadcast_saved(%{owner_key: owner_key} = plan) do
    PubSub.broadcast(@pubsub, topic(owner_key), {:plan_saved, plan})
  end

  def broadcast_archived(%{owner_key: owner_key} = plan) do
    PubSub.broadcast(@pubsub, topic(owner_key), {:plan_archived, plan})
  end
end
