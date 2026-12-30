defmodule QuizProjectWeb.Api.HealthIngestControllerTest do
  use QuizProjectWeb.ConnCase, async: true

  alias QuizProject.Accounts
  alias QuizProject.BodyMetrics.HealthRecord

  setup do
    user = register("ingest@teste.com")
    %{user: user, conn: authed(user)}
  end

  @night %{
    "type" => "sleep",
    "uid" => "noite-2807",
    "start" => "2026-12-29T02:48:00Z",
    "end" => "2026-12-29T10:20:00Z",
    "offset" => "-03:00",
    "data" => %{"sleep_score" => 81, "duration_minutes" => 432, "sessions" => []}
  }

  @energy %{
    "type" => "energy_score",
    "uid" => "energia-2807",
    "start" => "2026-12-29T00:00:00Z",
    "end" => nil,
    "offset" => nil,
    "data" => %{"score" => 74.0, "date" => "2026-12-29"}
  }

  # Como o app envia: JSON gzipado.
  defp ingest(conn, body) when is_binary(body) do
    conn
    |> put_req_header("content-type", "application/json")
    |> put_req_header("content-encoding", "gzip")
    |> post(~p"/api/health/ingest", body)
  end

  defp ingest(conn, payload), do: ingest(conn, payload |> Jason.encode!() |> :zlib.gzip())

  defp stored, do: HealthRecord |> Ash.read!(authorize?: false) |> Enum.sort_by(& &1.uid)

  test "grava o lote e responde com as contagens na raiz", %{conn: conn, user: user} do
    assert %{"accepted" => 2, "removed" => 0} =
             conn |> ingest(%{"records" => [@night, @energy]}) |> json_response(200)

    assert [energy, night] = stored()
    assert night.user_id == user.id
    assert night.start_at == ~U[2026-12-29 02:48:00.000000Z]
    assert night.offset == "-03:00"
    assert night.data["sleep_score"] == 81
    assert energy.end_at == nil
  end

  test "reenviar atualiza o mesmo registro, inclusive repetido no lote", %{conn: conn} do
    ingest(conn, %{"records" => [@night]})

    revised = put_in(@night["data"]["sleep_score"], 85)

    assert %{"accepted" => 1} =
             conn |> ingest(%{"records" => [@night, revised]}) |> json_response(200)

    assert [%{data: %{"sleep_score" => 85}}] = stored()
  end

  test "apaga só o que é da conta", %{conn: conn} do
    other = authed(register("outra@teste.com"))
    ingest(conn, %{"records" => [@night]})
    ingest(other, %{"records" => [@night]})

    removed = [%{"type" => "sleep", "uid" => "noite-2807"}]

    assert %{"accepted" => 0, "removed" => 1} =
             conn |> ingest(%{"records" => [], "removed" => removed}) |> json_response(200)

    assert [_other_night] = stored()
  end

  test "um item inválido recusa o lote inteiro", %{conn: conn} do
    for bad <- [
          %{@energy | "type" => "steps"},
          %{@energy | "uid" => ""},
          %{@energy | "start" => "ontem"},
          %{@energy | "end" => 10},
          %{@energy | "offset" => -3},
          %{@energy | "data" => nil}
        ] do
      assert conn |> ingest(%{"records" => [@night, bad]}) |> json_response(422)
    end

    assert conn |> ingest(%{"removed" => []}) |> json_response(422)
    assert conn |> ingest(%{"records" => [], "removed" => "tudo"}) |> json_response(422)
    assert stored() == []
  end

  test "exige token com body_metrics:write", %{user: user} do
    {:ok, token, _record} = Accounts.issue_api_token(user, %{scopes: ["body_metrics:read"]})
    read_only = put_req_header(build_conn(), "authorization", "Bearer " <> token)

    assert read_only |> ingest(%{"records" => []}) |> json_response(403)
    assert build_conn() |> ingest(%{"records" => []}) |> json_response(401)
  end

  test "recusa corpo que não é gzip, truncado ou grande demais", %{conn: conn} do
    truncated = %{"records" => [@night]} |> Jason.encode!() |> :zlib.gzip() |> binary_part(0, 40)

    for body <- ["não é gzip", truncated] do
      assert_error_sent 400, fn -> ingest(conn, body) end
    end

    bomb = :zlib.gzip(:binary.copy(" ", 21_000_000))
    assert_error_sent 413, fn -> ingest(conn, bomb) end
  end

  defp register(email) do
    {:ok, user} =
      Accounts.register_user(%{email: email, password: "senha12345"}, authorize?: false)

    user
  end

  defp authed(user) do
    {:ok, token, _record} = Accounts.issue_api_token(user, %{name: "Quizzes Health"})
    put_req_header(build_conn(), "authorization", "Bearer #{token}")
  end
end
