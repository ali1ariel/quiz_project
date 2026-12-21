defmodule QuizProjectWeb.PlanTransferWebTest do
  use QuizProjectWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import QuizProject.PlanFixtures

  alias QuizProject.Accounts
  alias QuizProject.Accounts.ApiToken
  alias QuizProject.Plans
  alias QuizProject.Plans.Transfer

  defp create_plan(user, attrs \\ %{}) do
    {:ok, plan} =
      Plans.create_plan("user:#{user.id}", Map.merge(%{name: "HIIT", tree: hiit_tree()}, attrs))

    plan
  end

  defp doc_json(name) do
    Jason.encode!(%{
      "format" => "quiz_project.plan",
      "version" => 1,
      "name" => name,
      "tree" => [
        %{"kind" => "timer", "name" => "Foco", "color" => "blue", "duration_ms" => 25_000}
      ]
    })
  end

  describe "download pela interface" do
    setup :register_and_log_in_user

    test "baixa o JSON do plano do dono", %{conn: conn, user: user} do
      plan = create_plan(user, %{name: "Série Ágil"})
      conn = get(conn, ~p"/plans/#{plan.id}/export")

      assert response_content_type(conn, :json)
      assert [disposition] = get_resp_header(conn, "content-disposition")
      assert disposition =~ ~s(attachment; filename="serie-agil.json")
      assert %{"format" => "quiz_project.plan", "name" => "Série Ágil"} = json_response(conn, 200)
    end

    test "plano de outra conta ou id inválido dá 404", %{conn: conn} do
      {:ok, other} =
        Accounts.register_user(%{email: "outro-export@teste.com", password: "senha12345"},
          authorize?: false
        )

      plan = create_plan(other)

      assert conn |> get(~p"/plans/#{plan.id}/export") |> response(404)
      assert conn |> get(~p"/plans/nao-e-uuid/export") |> response(404)
    end

    test "a tela do plano tem o botão Exportar", %{conn: conn, user: user} do
      plan = create_plan(user)
      {:ok, view, _html} = live(conn, ~p"/plans/#{plan.id}")

      assert has_element?(view, ~s(#plan-export[href="/plans/#{plan.id}/export"]))
    end
  end

  describe "importação pela interface" do
    setup :register_and_log_in_user

    test "importa o arquivo e abre o plano criado", %{conn: conn, user: user} do
      {:ok, view, _html} = live(conn, ~p"/plans")
      refute has_element?(view, "#plan-import-form")

      view |> element("#plan-import-open") |> render_click()
      assert has_element?(view, "#plan-import-form")

      upload =
        file_input(view, "#plan-import-form", :plan_file, [
          %{name: "plano.json", content: doc_json("Importado"), type: "application/json"}
        ])

      render_upload(upload, "plano.json")

      assert {:error, {:live_redirect, %{to: to}}} =
               view |> form("#plan-import-form") |> render_submit()

      assert [%{name: "Importado", id: id}] = Plans.list_plans("user:#{user.id}")
      assert to == "/plans/#{id}"
    end

    test "importa o JSON colado", %{conn: conn, user: user} do
      {:ok, view, _html} = live(conn, ~p"/plans")
      view |> element("#plan-import-open") |> render_click()

      assert {:error, {:live_redirect, %{to: to}}} =
               view
               |> form("#plan-import-form", %{"json" => doc_json("Colado")})
               |> render_submit()

      assert [%{name: "Colado", id: id}] = Plans.list_plans("user:#{user.id}")
      assert to == "/plans/#{id}"
    end

    test "JSON colado inválido mostra o erro e mantém o texto", %{conn: conn, user: user} do
      {:ok, view, _html} = live(conn, ~p"/plans")
      view |> element("#plan-import-open") |> render_click()

      view |> form("#plan-import-form", %{"json" => "{quebrado"}) |> render_submit()

      assert has_element?(view, "#plan-import-errors")
      assert has_element?(view, "#plan-import-json", "{quebrado")
      assert Plans.list_plans("user:#{user.id}") == []
    end

    test "arquivo escolhido vira chip e pode ser removido", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/plans")
      view |> element("#plan-import-open") |> render_click()
      assert has_element?(view, "#plan-import-drop:not(.hidden)")

      upload =
        file_input(view, "#plan-import-form", :plan_file, [
          %{name: "plano.json", content: doc_json("Chip"), type: "application/json"}
        ])

      render_upload(upload, "plano.json")

      assert has_element?(view, "#plan-import-file", "plano.json")
      assert has_element?(view, "#plan-import-drop.hidden")

      view |> element("#plan-import-file-remove") |> render_click()

      refute has_element?(view, "#plan-import-file")
      assert has_element?(view, "#plan-import-drop:not(.hidden)")
    end

    test "mostra a prévia do arquivo e do texto colado", %{conn: conn, user: user} do
      {:ok, view, _html} = live(conn, ~p"/plans")
      view |> element("#plan-import-open") |> render_click()
      assert has_element?(view, "#plan-import-preview")
      refute has_element?(view, "#plan-import-preview-name")

      view |> form("#plan-import-form", %{"json" => doc_json("Prévia colada")}) |> render_change()
      assert has_element?(view, "#plan-import-preview-name", "Prévia colada")
      refute has_element?(view, "#plan-import-preview-renamed")

      upload =
        file_input(view, "#plan-import-form", :plan_file, [
          %{name: "a.json", content: doc_json("Prévia do arquivo"), type: "application/json"}
        ])

      render_upload(upload, "a.json")
      assert has_element?(view, "#plan-import-preview-name", "Prévia do arquivo")

      # Prévia não cria nada.
      assert Plans.list_plans("user:#{user.id}") == []
    end

    test "prévia avisa quando o nome já existe e quando o JSON é inválido", %{
      conn: conn,
      user: user
    } do
      create_plan(user, %{name: "Repetido"})
      {:ok, view, _html} = live(conn, ~p"/plans")
      view |> element("#plan-import-open") |> render_click()

      view |> form("#plan-import-form", %{"json" => doc_json("Repetido")}) |> render_change()
      assert has_element?(view, "#plan-import-preview-name", "Repetido - Copia 1")
      assert has_element?(view, "#plan-import-preview-renamed")

      view |> form("#plan-import-form", %{"json" => "{quebrado"}) |> render_change()
      assert has_element?(view, "#plan-import-preview #plan-import-errors")
      refute has_element?(view, "#plan-import-preview-name")
    end

    test "arquivo tem prioridade sobre o texto colado", %{conn: conn, user: user} do
      {:ok, view, _html} = live(conn, ~p"/plans")
      view |> element("#plan-import-open") |> render_click()

      upload =
        file_input(view, "#plan-import-form", :plan_file, [
          %{name: "a.json", content: doc_json("Do arquivo"), type: "application/json"}
        ])

      render_upload(upload, "a.json")

      view
      |> form("#plan-import-form", %{"json" => doc_json("Do texto")})
      |> render_submit()

      assert [%{name: "Do arquivo"}] = Plans.list_plans("user:#{user.id}")
    end

    test "arquivo inválido mostra os erros e não cria plano", %{conn: conn, user: user} do
      {:ok, view, _html} = live(conn, ~p"/plans")
      view |> element("#plan-import-open") |> render_click()

      upload =
        file_input(view, "#plan-import-form", :plan_file, [
          %{name: "ruim.json", content: "{nada", type: "application/json"}
        ])

      render_upload(upload, "ruim.json")
      view |> form("#plan-import-form") |> render_submit()

      assert has_element?(view, "#plan-import-errors")
      assert Plans.list_plans("user:#{user.id}") == []
    end

    test "enviar sem escolher arquivo avisa", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/plans")
      view |> element("#plan-import-open") |> render_click()
      view |> form("#plan-import-form") |> render_submit()

      assert has_element?(view, "#plan-import-errors")
    end

    test "cancelar fecha o painel", %{conn: conn} do
      {:ok, view, _html} = live(conn, ~p"/plans")
      view |> element("#plan-import-open") |> render_click()
      view |> element("#plan-import-cancel") |> render_click()

      refute has_element?(view, "#plan-import-form")
    end
  end

  describe "API REST" do
    setup %{conn: conn} do
      {:ok, user} =
        Accounts.register_user(%{email: "plans-api@teste.com", password: "senha12345"},
          authorize?: false
        )

      {:ok, other} =
        Accounts.register_user(%{email: "plans-api-outro@teste.com", password: "senha12345"},
          authorize?: false
        )

      {:ok, token, _} = Accounts.issue_api_token(user, %{name: "Planos"})

      %{conn: api_conn(conn, token), user: user, other: other}
    end

    test "lista só os planos da conta", %{conn: conn, user: user, other: other} do
      mine = create_plan(user)
      create_plan(other, %{name: "Alheio"})

      assert %{"data" => [%{"id" => id, "name" => "HIIT", "step_count" => steps}]} =
               conn |> get(~p"/api/v1/plans") |> json_response(200)

      assert id == mine.id
      assert steps == 11
    end

    test "exporta e reimporta como cópia", %{conn: conn, user: user} do
      plan = create_plan(user)

      %{"data" => doc} = conn |> get(~p"/api/v1/plans/#{plan.id}/export") |> json_response(200)
      assert doc["format"] == Transfer.format()

      %{"data" => created} =
        conn |> recycle() |> post(~p"/api/v1/plans/import", doc) |> json_response(201)

      assert created["name"] == "HIIT - Copia 1"
      assert created["template"] == false
      assert created["duration_ms"] == plan.tree |> QuizProject.Plans.Tree.duration_ms()
    end

    test "export de plano alheio ou inexistente é 404", %{conn: conn, other: other} do
      plan = create_plan(other)

      assert %{"error" => %{"code" => "not_found"}} =
               conn |> get(~p"/api/v1/plans/#{plan.id}/export") |> json_response(404)

      assert conn
             |> recycle()
             |> get(~p"/api/v1/plans/#{Ecto.UUID.generate()}/export")
             |> json_response(404)
    end

    test "import inválido responde 422 com detalhes", %{conn: conn} do
      body = %{"format" => "quiz_project.plan", "version" => 1, "name" => "X", "tree" => []}

      assert %{"error" => %{"code" => "validation_error", "details" => [_]}} =
               conn |> post(~p"/api/v1/plans/import", body) |> json_response(422)
    end

    test "import exige o escopo plans:write", %{user: user} do
      raw = "quiz_" <> Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
      hash = :crypto.hash(:sha256, raw) |> Base.encode16(case: :lower)

      ApiToken
      |> Ash.Changeset.for_create(
        :create,
        %{user_id: user.id, name: "Leitura", token_hash: hash, scopes: ["quizzes:read"]},
        authorize?: false
      )
      |> Ash.create!()

      conn = api_conn(build_conn(), raw)

      assert %{"error" => %{"code" => "insufficient_scope", "required_scope" => "plans:write"}} =
               conn
               |> post(~p"/api/v1/plans/import", Jason.decode!(doc_json("Sem escopo")))
               |> json_response(403)

      # Leitura continua liberada para qualquer token válido.
      assert conn |> recycle() |> get(~p"/api/v1/plans") |> json_response(200)
    end
  end

  describe "MCP" do
    setup %{conn: conn} do
      {:ok, user} =
        Accounts.register_user(%{email: "plans-mcp@teste.com", password: "senha12345"},
          authorize?: false
        )

      {:ok, other} =
        Accounts.register_user(%{email: "plans-mcp-outro@teste.com", password: "senha12345"},
          authorize?: false
        )

      {:ok, token, _} = Accounts.issue_api_token(user, %{name: "MCP planos"})
      %{conn: api_conn(conn, token), user: user, other: other}
    end

    defp call_tool(conn, name, args) do
      body = %{
        "jsonrpc" => "2.0",
        "id" => 1,
        "method" => "tools/call",
        "params" => %{"name" => name, "arguments" => args}
      }

      conn |> recycle() |> post(~p"/api/mcp", body) |> json_response(200) |> Map.fetch!("result")
    end

    test "lista, exporta e importa", %{conn: conn, user: user} do
      plan = create_plan(user)

      listed = call_tool(conn, "list_plans", %{})
      assert [%{"id" => id}] = listed["structuredContent"]["plans"]
      assert id == plan.id

      exported = call_tool(conn, "export_plan", %{"plan_id" => plan.id})
      refute exported["isError"]
      doc = exported["structuredContent"]
      assert doc["format"] == "quiz_project.plan"

      imported = call_tool(conn, "import_plan", %{"data" => doc})
      refute imported["isError"]
      assert imported["structuredContent"]["name"] == "HIIT - Copia 1"
    end

    test "export de plano alheio é not_found", %{conn: conn, other: other} do
      plan = create_plan(other)
      result = call_tool(conn, "export_plan", %{"plan_id" => plan.id})

      assert result["isError"]
      assert result["structuredContent"]["error"]["code"] == "not_found"
    end

    test "import inválido devolve validation_error", %{conn: conn} do
      result = call_tool(conn, "import_plan", %{"data" => %{"format" => "outro"}})

      assert result["isError"]
      assert result["structuredContent"]["error"]["code"] == "validation_error"
    end
  end

  defp api_conn(conn, token) do
    conn
    |> put_req_header("accept", "application/json")
    |> put_req_header("content-type", "application/json")
    |> put_req_header("authorization", "Bearer #{token}")
  end
end
