defmodule QuizProjectWeb.Api.BodyMetricsControllerTest do
  use QuizProjectWeb.ConnCase, async: true

  alias QuizProject.Accounts

  setup do
    user = register("api-saude@teste.com")
    %{user: user, conn: authed(user)}
  end

  @attrs %{"measured_at" => "2026-03-01T08:30", "weight" => 75, "body_fat" => 26}

  test "cria, lê, corrige e apaga uma medição", %{conn: conn} do
    created = conn |> post(~p"/api/v1/body-metrics", @attrs) |> json_response(201)
    assert %{"id" => id, "source" => "API", "measured_at" => at} = created["data"]
    assert at == "2026-03-01T11:30:00Z"

    # Os derivados vêm calculados, como no MCP.
    assert %{"fat_mass" => 19.5, "subcutaneous_estimated" => true, "subcutaneous_fat" => 18.54} =
             created["data"]

    assert %{"data" => %{"weight" => 75.0}} =
             conn |> get(~p"/api/v1/body-metrics/#{id}") |> json_response(200)

    assert %{"data" => %{"weight" => 74.5, "body_fat" => 26.0}} =
             conn
             |> patch(~p"/api/v1/body-metrics/#{id}", %{"weight" => 74.5})
             |> json_response(200)

    assert conn |> delete(~p"/api/v1/body-metrics/#{id}") |> response(204)
    assert conn |> get(~p"/api/v1/body-metrics/#{id}") |> json_response(404)
  end

  test "recusa dados que a medição não aceita", %{conn: conn} do
    for attrs <- [
          %{"weight" => 75},
          %{@attrs | "body_fat" => 120},
          %{@attrs | "weight" => "75"},
          %{@attrs | "measured_at" => "ontem"}
        ] do
      assert %{"error" => %{"code" => "validation_error"}} =
               conn |> post(~p"/api/v1/body-metrics", attrs) |> json_response(422)
    end

    conn |> post(~p"/api/v1/body-metrics", @attrs) |> json_response(201)
    assert conn |> post(~p"/api/v1/body-metrics", @attrs) |> json_response(422)
  end

  test "não alcança a medição de outra conta nem lê ou escreve sem o escopo", %{
    conn: conn,
    user: user
  } do
    id = json_response(post(conn, ~p"/api/v1/body-metrics", @attrs), 201)["data"]["id"]
    stranger = authed(register("api-saude-outro@teste.com"))

    assert stranger |> get(~p"/api/v1/body-metrics/#{id}") |> json_response(404)
    assert stranger |> delete(~p"/api/v1/body-metrics/#{id}") |> json_response(404)
    assert stranger |> get(~p"/api/v1/body-metrics/abc") |> json_response(404)

    reader = authed(user, ["quizzes:read"])
    assert reader |> get(~p"/api/v1/body-metrics/#{id}") |> json_response(403)
    assert reader |> get(~p"/api/v1/body-metrics") |> json_response(403)

    reader = authed(user, ["body_metrics:read"])
    assert reader |> get(~p"/api/v1/body-metrics/#{id}") |> json_response(200)
    assert reader |> delete(~p"/api/v1/body-metrics/#{id}") |> json_response(403)
  end

  defp register(email) do
    {:ok, user} =
      Accounts.register_user(%{email: email, password: "senha12345"}, authorize?: false)

    user
  end

  defp authed(user, scopes \\ Accounts.api_scopes()) do
    {:ok, token, _} = Accounts.issue_api_token(user, %{name: "API", scopes: scopes})

    build_conn()
    |> put_req_header("accept", "application/json")
    |> put_req_header("authorization", "Bearer #{token}")
  end
end
