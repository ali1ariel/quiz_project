defmodule QuizProjectWeb.McpBodyTest do
  use QuizProjectWeb.ConnCase, async: true

  alias QuizProject.Accounts
  alias QuizProject.BodyMetrics

  @csv """
  DATE,TIME,SOURCE,WEIGHT,BODY_FAT,WATER,PROTEIN,BONE,MUSCLE
  2026-01-05,08:00:00,x,80,30,48,13,3.2,62
  2026-01-06,08:00:00,x,79,29,49,13,3.2,63
  2026-02-10,08:00:00,x,76,27,51,14,3.2,64
  """

  setup do
    user = register("mcp-saude@teste.com")
    %{user: user, conn: authed(user), other: register("mcp-saude-outro@teste.com")}
  end

  test "importa em ensaio e de verdade, sem repetir", %{conn: conn, user: user} do
    assert %{"new" => 3, "imported" => 0} =
             ok!(conn, "import_body_measurements", %{"csv" => @csv, "dry_run" => true})

    assert BodyMetrics.list_measurements(user) == []

    assert %{"imported" => 3} = ok!(conn, "import_body_measurements", %{"csv" => @csv})

    assert %{"new" => 0, "already_registered" => 3} =
             ok!(conn, "import_body_measurements", %{"csv" => @csv})

    assert error!(conn, "import_body_measurements", %{"csv" => "a,b\n1,2"}) =~ "WEIGHT"
  end

  test "lista com ordem e limite, e detalha com a diferença para a anterior", %{conn: conn} do
    ok!(conn, "import_body_measurements", %{"csv" => @csv})

    assert %{"total" => 3, "measurements" => [latest]} =
             ok!(conn, "list_body_measurements", %{"order" => "desc", "limit" => 1})

    assert %{"date" => "2026-02-10", "fat_mass" => 20.52, "subcutaneous_estimated" => true} =
             latest

    assert %{"change_from_previous" => %{"weight" => -3.0}} =
             ok!(conn, "get_body_measurement", %{"measurement_id" => latest["id"]})

    assert error!(conn, "list_body_measurements", %{"limit" => 0}) =~ "limit"

    assert error!(conn, "list_body_measurements", %{"from" => "2026-02-01", "to" => "2026-01-01"}) =~
             "antes"
  end

  test "resume, traça a tendência e compara períodos", %{conn: conn} do
    ok!(conn, "import_body_measurements", %{"csv" => @csv})

    assert %{"count" => 3, "pauses" => [%{"days" => 35}], "metrics" => %{"weight" => weight}} =
             ok!(conn, "get_body_summary", %{"metrics" => ["weight"]})

    assert %{"first" => 80.0, "last" => 76.0, "change" => -4.0, "trend" => "better"} = weight
    assert %{"value" => 80.0, "date" => "2026-01-05"} = weight["max"]

    assert %{"points" => [january, february]} =
             ok!(conn, "get_body_trend", %{"group_by" => "month", "metrics" => ["weight"]})

    assert %{"period" => "2026-01-01", "count" => 2, "values" => %{"weight" => 79.5}} = january
    assert %{"values" => %{"weight" => 76.0}} = february

    assert %{"points" => [_, %{"values" => %{"weight" => 79.5}}, _]} =
             ok!(conn, "get_body_trend", %{
               "group_by" => "measurement",
               "average_7d" => true,
               "metrics" => ["weight"]
             })

    assert %{"metrics" => %{"water" => %{"change" => 2.5, "trend" => "better"}, "bmi" => bmi}} =
             ok!(conn, "compare_body_periods", %{
               "before_from" => "2026-01-01",
               "before_to" => "2026-01-31",
               "after_from" => "2026-02-01",
               "after_to" => "2026-02-28",
               "metrics" => ["water", "bmi"]
             })

    assert %{"before" => nil, "change" => nil, "trend" => nil} = bmi
    assert error!(conn, "get_body_summary", %{"metrics" => ["altura"]}) =~ "desconhecidas"
  end

  test "intervalo vazio não quebra o resumo", %{conn: conn} do
    assert %{"count" => 0, "metrics" => %{"weight" => %{"count" => 0}}} =
             ok!(conn, "get_body_summary", %{})

    assert %{"points" => []} = ok!(conn, "get_body_trend", %{})
  end

  test "cria, corrige e apaga, com as mesmas regras da importação", %{conn: conn} do
    created =
      ok!(conn, "create_body_measurement", %{
        "measured_at" => "2026-03-01T08:30",
        "weight" => 75,
        "body_fat" => 26
      })

    assert %{"source" => "MCP", "measured_at" => "2026-03-01T11:30:00Z", "id" => id} = created

    assert error!(conn, "create_body_measurement", %{
             "measured_at" => "2026-03-01T08:30:45-03:00",
             "weight" => 75,
             "body_fat" => 26
           }) =~ "neste minuto"

    assert error!(conn, "create_body_measurement", %{"weight" => 75}) =~ "composição"

    assert error!(conn, "update_body_measurement", %{"measurement_id" => id, "body_fat" => 120}) =~
             "Percentuais"

    assert error!(conn, "update_body_measurement", %{"measurement_id" => id, "body_fat" => nil}) =~
             "composição"

    assert %{"weight" => 74.5, "body_fat" => 26.0} =
             ok!(conn, "update_body_measurement", %{"measurement_id" => id, "weight" => 74.5})

    assert %{"deleted" => true} =
             ok!(conn, "delete_body_measurement", %{"measurement_id" => id})

    assert error!(conn, "get_body_measurement", %{"measurement_id" => id}) =~ "not_found"
  end

  test "não alcança medições de outra conta nem lê ou escreve sem escopo", %{
    conn: conn,
    user: user,
    other: other
  } do
    ok!(conn, "import_body_measurements", %{"csv" => @csv})
    [first | _] = BodyMetrics.list_measurements(user)
    stranger = authed(other)

    for tool <- ~w(get_body_measurement delete_body_measurement) do
      assert error!(stranger, tool, %{"measurement_id" => first.id}) =~ "not_found"
    end

    assert error!(stranger, "get_body_measurement", %{"measurement_id" => "abc"}) =~ "not_found"

    outsider = authed(user, ["quizzes:read"])
    assert error!(outsider, "list_body_measurements", %{}) =~ "body_metrics:read"
    assert error!(outsider, "get_body_summary", %{}) =~ "insufficient_scope"

    reader = authed(user, ["body_metrics:read"])
    assert %{"total" => 3} = ok!(reader, "list_body_measurements", %{})

    assert error!(reader, "delete_body_measurement", %{"measurement_id" => first.id}) =~
             "insufficient_scope"

    assert length(BodyMetrics.list_measurements(user)) == 3
  end

  defp register(email) do
    {:ok, user} =
      Accounts.register_user(%{email: email, password: "senha12345"}, authorize?: false)

    user
  end

  defp authed(user, scopes \\ Accounts.api_scopes()) do
    {:ok, token, _} = Accounts.issue_api_token(user, %{name: "MCP", scopes: scopes})

    build_conn()
    |> put_req_header("accept", "application/json")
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

  defp error!(conn, name, args) do
    assert %{"isError" => true, "content" => [%{"text" => text}]} = call(conn, name, args)
    text
  end
end
