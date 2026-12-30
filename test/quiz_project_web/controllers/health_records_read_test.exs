defmodule QuizProjectWeb.HealthRecordsReadTest do
  use QuizProjectWeb.ConnCase, async: true

  alias QuizProject.Accounts
  alias QuizProject.BodyMetrics.Ingest

  @records [
    %{
      "type" => "sleep",
      "uid" => "noite",
      "start" => "2026-12-29T02:48:00Z",
      "end" => "2026-12-29T10:20:00Z",
      "offset" => "-03:00",
      "data" => %{"sleep_score" => 81, "sessions" => [%{"stages" => [%{"stage" => "rem"}]}]}
    },
    %{
      "type" => "heart_rate",
      "uid" => "batimentos",
      "start" => "2026-12-29T13:00:00Z",
      "end" => "2026-12-29T14:00:00Z",
      "offset" => "-03:00",
      "data" => %{"bpm" => 80, "series" => [%{"bpm" => 79}, %{"bpm" => 81}]}
    },
    %{
      "type" => "energy_score",
      "uid" => "energia",
      "start" => "2026-12-29T00:00:00Z",
      "end" => nil,
      "offset" => nil,
      "data" => %{"score" => 74}
    }
  ]

  setup do
    user = register("leitura@teste.com")
    {:ok, _counts} = Ingest.run(user, %{"records" => @records})
    %{user: user, conn: authed(user), other: authed(register("leitura-outro@teste.com"))}
  end

  test "a API pagina com as séries completas", %{conn: conn} do
    assert %{"total" => 3, "next_offset" => 2, "data" => [%{"uid" => "energia"}, night]} =
             conn |> get(~p"/api/v1/health/records?limit=2") |> json_response(200)

    assert [%{"stages" => [_stage]}] = night["data"]["sessions"]

    assert %{"next_offset" => nil, "data" => [%{"uid" => "batimentos", "data" => data}]} =
             conn |> get(~p"/api/v1/health/records?limit=2&offset=2") |> json_response(200)

    assert [_, _] = data["series"]
  end

  test "o filtro por dia usa Brasília, e o dia UTC no Energy Score", %{conn: conn} do
    # A noite começou às 23:48 do dia 28; o Energy Score do dia 29 é de 00:00 UTC.
    uids = fn query ->
      %{"data" => data} =
        conn |> get("/api/v1/health/records?" <> query) |> json_response(200)

      Enum.map(data, & &1["uid"])
    end

    assert uids.("from=2026-12-29&to=2026-12-29") == ["energia", "batimentos"]
    assert uids.("to=2026-12-28") == ["noite"]
    assert uids.("type=sleep") == ["noite"]
  end

  test "a API recusa parâmetros inválidos e token sem leitura", %{conn: conn, user: user} do
    for query <- ["type=steps", "from=ontem", "limit=0", "limit=1001", "offset=-1"] do
      assert conn |> get("/api/v1/health/records?" <> query) |> json_response(422)
    end

    assert user
           |> authed(["body_metrics:write"])
           |> get(~p"/api/v1/health/records")
           |> json_response(403)
  end

  test "o MCP resume na lista e detalha por id", %{conn: conn, other: other} do
    assert %{"total" => 3, "records" => [heart, night, _energy]} =
             ok!(conn, "list_health_records", %{})

    assert heart["data"] == %{"bpm" => 80, "series_count" => 2}
    assert night["data"]["sessions"] == [%{"stages_count" => 1}]

    assert %{"data" => %{"series" => [_, _]}} =
             ok!(conn, "get_health_record", %{"record_id" => heart["id"]})

    assert %{"total" => 0} = ok!(other, "list_health_records", %{})

    assert %{"isError" => true} =
             call(other, "get_health_record", %{"record_id" => heart["id"]})

    for args <- [%{"type" => "steps"}, %{"limit" => 0}, %{"offset" => -1}, %{"from" => "x"}] do
      assert %{"isError" => true} = call(conn, "list_health_records", args)
    end
  end

  defp register(email) do
    {:ok, user} =
      Accounts.register_user(%{email: email, password: "senha12345"}, authorize?: false)

    user
  end

  defp authed(user, scopes \\ Accounts.api_scopes()) do
    {:ok, token, _record} = Accounts.issue_api_token(user, %{name: "Leitura", scopes: scopes})

    build_conn()
    |> put_req_header("content-type", "application/json")
    |> put_req_header("authorization", "Bearer #{token}")
  end

  defp call(conn, name, args) do
    conn
    |> post(~p"/api/mcp", %{
      "jsonrpc" => "2.0",
      "id" => 1,
      "method" => "tools/call",
      "params" => %{"name" => name, "arguments" => args}
    })
    |> json_response(200)
    |> Map.fetch!("result")
  end

  defp ok!(conn, name, args) do
    assert %{"isError" => false, "structuredContent" => content} = call(conn, name, args)
    content
  end
end
