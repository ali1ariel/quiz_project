defmodule QuizProjectWeb.ClockRedirectController do
  @moduledoc "As antigas telas de contador (`/clocks`, `/clocks/:id`) viraram a aba de cronômetro simples."
  use QuizProjectWeb, :controller

  def index(conn, _params), do: redirect(conn, to: ~p"/plans?tab=clocks")
end
