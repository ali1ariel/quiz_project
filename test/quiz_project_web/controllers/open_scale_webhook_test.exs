defmodule QuizProjectWeb.OpenScaleWebhookTest do
  use QuizProjectWeb.ConnCase, async: true

  alias QuizProject.Accounts
  alias QuizProject.BodyMetrics

  setup %{conn: conn} do
    {:ok, user} =
      Accounts.register_user(
        %{email: "scale#{System.unique_integer([:positive])}@teste.com", password: "senha12345"},
        authorize?: false
      )

    {:ok, token, _} = Accounts.issue_api_token(user)

    conn =
      conn
      |> put_req_header("authorization", "Bearer " <> token)
      |> put_req_header("content-type", "application/json")

    %{conn: conn, user: user}
  end

  defp send_event(conn, payload, query \\ "") do
    post(conn, "/api/v1/body-metrics/openscale" <> query, Jason.encode!(payload))
  end

  defp measurement(extra \\ %{}) do
    Map.merge(
      %{
        event: "insert",
        id: 1,
        userId: 1,
        username: "a",
        date: "2026-12-27T13:05:42.000Z",
        weight: 72.5,
        body_fat: 31.5,
        values: [%{key: "protein", value: 13.8}, %{key: "lbm", value: 49.0}]
      },
      extra
    )
  end

  test "cria, atualiza substituindo e apaga pelo horário", %{conn: conn, user: user} do
    assert send_event(conn, measurement()).status == 200

    assert [%{weight: 72.5, protein: 13.8, source: "openScale", measured_at: at}] =
             BodyMetrics.list_measurements(user)

    assert at == ~U[2026-12-27 13:05:00Z]

    send_event(conn, measurement(%{event: "update", weight: 73, values: []}))
    assert [%{weight: 73.0, protein: nil}] = BodyMetrics.list_measurements(user)

    send_event(conn, %{event: "delete", userId: 1, date: "2026-12-27T13:05:42.000Z"})
    assert BodyMetrics.list_measurements(user) == []
  end

  test "histórico importado é completado, nunca esvaziado nem apagado", %{conn: conn, user: user} do
    csv = "DATE,TIME,SOURCE,WEIGHT,PROTEIN\n2026-12-27,10:05:00,RelaxFit,72.0,14\n"
    {:ok, preview} = BodyMetrics.preview_import(user, csv)
    {:ok, 1} = BodyMetrics.import_measurements(user, preview)

    send_event(conn, measurement(%{values: []}))
    send_event(conn, %{event: "delete", userId: 1, date: "2026-12-27T13:05:00.000Z"})
    send_event(conn, %{event: "clear", userId: 1})

    assert [%{weight: 72.5, protein: 14.0, source: "RelaxFit"}] =
             BodyMetrics.list_measurements(user)
  end

  test "lote é tudo ou nada", %{conn: conn, user: user} do
    good = measurement() |> Map.delete(:event)
    bad = %{good | date: "ontem"}

    assert send_event(conn, %{event: "insert", measurements: [good, bad]}).status == 422
    assert BodyMetrics.list_measurements(user) == []

    other = %{good | date: "2026-12-28T13:05:00.000Z"}
    conn = send_event(conn, %{event: "insert", measurements: [good, other]})
    assert json_response(conn, 200)["data"]["processed"] == 2
  end

  test "pesagem só com peso é ignorada sem erro", %{conn: conn, user: user} do
    only_weight = measurement(%{body_fat: nil, values: [%{key: "bmi", value: 30}]})

    conn = send_event(conn, only_weight)
    assert json_response(conn, 200)["data"]["processed"] == 0
    assert BodyMetrics.list_measurements(user) == []
  end

  test "openscale_user ignora os outros perfis", %{conn: conn, user: user} do
    assert send_event(conn, measurement(%{userId: 2}), "?openscale_user=1").status == 200
    assert BodyMetrics.list_measurements(user) == []
  end

  test "test responde ok; evento estranho e medição sem peso são recusados", %{conn: conn} do
    assert send_event(conn, %{event: "test"}).status == 200
    assert send_event(conn, %{event: "explode"}).status == 422
    assert send_event(conn, measurement(%{weight: 0})).status == 422
  end

  test "a API lista as medições, filtrando por dia de Brasília", %{conn: conn} do
    # 02:00 UTC do dia 28 ainda é dia 27 em Brasília.
    send_event(conn, measurement(%{date: "2026-12-28T02:00:00.000Z"}))

    url = "/api/v1/body-metrics?from=2026-12-27&to=2026-12-27"
    assert [%{"weight" => 72.5}] = json_response(get(conn, url), 200)["data"]
    assert json_response(get(conn, "/api/v1/body-metrics?from=2026-12-28"), 200)["data"] == []
    assert get(conn, "/api/v1/body-metrics?from=ontem").status == 422
  end

  test "o MCP lista as mesmas medições", %{conn: conn} do
    send_event(conn, measurement())

    call = fn args ->
      body = %{
        jsonrpc: "2.0",
        id: 1,
        method: "tools/call",
        params: %{name: "list_body_measurements", arguments: args}
      }

      json_response(post(conn, "/api/mcp", Jason.encode!(body)), 200)["result"]
    end

    assert %{"structuredContent" => %{"measurements" => [%{"protein" => 13.8}]}} = call.(%{})
    assert %{"isError" => true} = call.(%{from: "x"})
  end

  test "exige token com body_metrics:write", %{conn: conn, user: user} do
    assert conn
           |> delete_req_header("authorization")
           |> send_event(%{event: "test"})
           |> Map.fetch!(:status) == 401

    {:ok, raw, token} = Accounts.issue_api_token(user)
    token |> Ecto.Changeset.change(scopes: ["quizzes:read"]) |> QuizProject.Repo.update!()

    conn = put_req_header(conn, "authorization", "Bearer " <> raw)
    assert send_event(conn, %{event: "test"}).status == 403
  end
end
