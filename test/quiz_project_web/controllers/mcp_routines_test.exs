defmodule QuizProjectWeb.McpRoutinesTest do
  use QuizProjectWeb.ConnCase, async: true

  import QuizProject.PlanFixtures

  alias QuizProject.Accounts
  alias QuizProject.Accounts.ApiToken
  alias QuizProject.AdaptiveStudy
  alias QuizProject.Plans
  alias QuizProject.Priorities
  alias QuizProject.Routines

  setup %{conn: conn} do
    user = register("dono")
    other = register("outro")
    {:ok, token, _record} = Accounts.issue_api_token(user, %{name: "MCP"})
    {:ok, other_token, _record} = Accounts.issue_api_token(other, %{name: "Outro"})

    %{
      conn: api_conn(conn, token),
      other_conn: api_conn(build_conn(), other_token),
      user: user,
      other: other
    }
  end

  describe "rotinas" do
    test "cria com associações já detalhadas e espaços abertos explicados", %{
      conn: conn,
      user: user
    } do
      {:ok, plan} = Plans.create_plan("user:#{user.id}", %{name: "Pomodoro", tree: hiit_tree()})
      {:ok, category} = Priorities.create_category(user, %{name: "Trabalho"})

      result =
        call_tool(conn, "create_routine", %{
          "name" => "Dia de trabalho",
          "instructions" => "Planejar e focar",
          "associations" => [
            %{"type" => "plan", "target_id" => plan.id, "description" => "criar pomodoros"},
            %{"type" => "category", "target_id" => category.id, "description" => "onde criar"},
            %{"type" => "book", "description" => "livro a ser lido"}
          ]
        })

      refute result["isError"]
      routine = result["structuredContent"]
      assert routine["name"] == "Dia de trabalho"
      assert [plano, categoria, livro] = routine["associations"]

      assert plano["type"] == "plan"
      assert plano["open_slot"] == false
      assert %{"name" => "Pomodoro", "timer_count" => _, "duration_ms" => _} = plano["target"]
      assert %{"name" => "Trabalho"} = categoria["target"]

      assert livro["open_slot"] == true
      assert livro["target"] == nil
      assert livro["how_to_fill"] =~ "list_books"
    end

    test "é tudo ou nada: associação inválida não deixa rotina pela metade", %{
      conn: conn,
      other: other
    } do
      {:ok, alheio} = Plans.create_plan("user:#{other.id}", %{name: "Alheio", tree: hiit_tree()})

      result =
        call_tool(conn, "create_routine", %{
          "name" => "Não deve existir",
          "associations" => [
            %{"type" => "plan", "target_id" => alheio.id, "description" => "x"}
          ]
        })

      assert result["isError"]
      assert call_tool(conn, "list_routines")["structuredContent"]["routines"] == []
    end

    test "id de alvo que não é um UUID é recusado, sem derrubar nada", %{conn: conn} do
      for type <- ["plan", "priority", "category", "book", "quiz"] do
        result =
          call_tool(conn, "create_routine", %{
            "name" => "X #{type}",
            "associations" => [
              %{"type" => type, "target_id" => "nao-e-uuid", "description" => "x"}
            ]
          })

        assert result["isError"], "#{type} deveria ser recusado"
      end

      assert call_tool(conn, "list_routines")["structuredContent"]["routines"] == []
    end

    test "tipo inválido é recusado com mensagem", %{conn: conn} do
      result =
        call_tool(conn, "create_routine", %{
          "name" => "X",
          "associations" => [%{"type" => "foguete", "description" => "x"}]
        })

      assert result["isError"]

      assert %{"code" => "validation_error", "details" => [detail]} =
               result["structuredContent"]["error"]

      assert detail =~ "tipo de associação inválido"
    end

    test "lista, busca, edita, adiciona e remove associação, apaga", %{conn: conn} do
      created =
        call_tool(conn, "create_routine", %{"name" => "Estudo", "instructions" => "Ler"})[
          "structuredContent"
        ]

      id = created["id"]

      assert [%{"id" => ^id}] = call_tool(conn, "list_routines")["structuredContent"]["routines"]

      updated =
        call_tool(conn, "update_routine", %{"routine_id" => id, "name" => "Estudo 2"})[
          "structuredContent"
        ]

      assert updated["name"] == "Estudo 2"
      assert updated["instructions"] == "Ler"

      with_association =
        call_tool(conn, "add_routine_association", %{
          "routine_id" => id,
          "type" => "quiz",
          "description" => "quiz da prova"
        })["structuredContent"]

      assert [%{"id" => association_id, "open_slot" => true}] = with_association["associations"]

      removed =
        call_tool(conn, "remove_routine_association", %{"association_id" => association_id})

      assert removed["structuredContent"]["deleted"]

      assert call_tool(conn, "get_routine", %{"routine_id" => id})["structuredContent"][
               "associations"
             ] == []

      assert call_tool(conn, "delete_routine", %{"routine_id" => id})["structuredContent"][
               "deleted"
             ]

      assert call_tool(conn, "get_routine", %{"routine_id" => id})["isError"]
    end

    test "rotina de outro usuário é como se não existisse", %{
      conn: conn,
      other_conn: other_conn
    } do
      id = call_tool(conn, "create_routine", %{"name" => "Minha"})["structuredContent"]["id"]

      for {tool, args} <- [
            {"get_routine", %{"routine_id" => id}},
            {"update_routine", %{"routine_id" => id, "name" => "Roubada"}},
            {"delete_routine", %{"routine_id" => id}},
            {"add_routine_association",
             %{"routine_id" => id, "type" => "book", "description" => "x"}}
          ] do
        result = call_tool(other_conn, tool, args)
        assert result["isError"], "#{tool} deveria falhar"
        assert result["structuredContent"]["error"]["code"] == "not_found"
      end

      assert call_tool(other_conn, "list_routines")["structuredContent"]["routines"] == []
    end

    test "escrita pede routines:write, leitura não", %{user: user} do
      read_only = read_only_conn(user)

      assert call_tool(read_only, "list_routines")["isError"] == false

      denied = call_tool(read_only, "create_routine", %{"name" => "X"})

      assert %{"code" => "insufficient_scope", "required_scope" => "routines:write"} =
               denied["structuredContent"]["error"]
    end
  end

  describe "prioridades" do
    test "list_categories traz categorias com suas prioridades e a Geral", %{
      conn: conn,
      user: user
    } do
      {:ok, category} = Priorities.create_category(user, %{name: "Trabalho"})

      {:ok, _item} =
        Priorities.create_item(user, category, %{item_type: :manual, title: "Rotina de trabalho"})

      [%{"id" => id, "name" => "Trabalho", "items" => items}] =
        call_tool(conn, "list_categories")["structuredContent"]["categories"]

      assert id == category.id
      assert Enum.any?(items, &(&1["title"] == "Rotina de trabalho" and &1["general"] == false))
      assert Enum.any?(items, &(&1["general"] == true))
    end

    test "create_activity monta o dia e list_activities devolve com categoria", %{
      conn: conn,
      user: user
    } do
      {:ok, category} = Priorities.create_category(user, %{name: "Trabalho"})
      {:ok, item} = Priorities.create_item(user, category, %{item_type: :manual, title: "Rotina"})
      date = Date.to_iso8601(Priorities.Clock.today())

      created =
        call_tool(conn, "create_activity", %{
          "title" => "Revisar PR",
          "item_id" => item.id,
          "date" => date,
          "notes" => "/plans/abc/run"
        })

      refute created["isError"]
      assert %{"title" => "Revisar PR", "status" => "pendente"} = created["structuredContent"]
      assert created["structuredContent"]["category"]["name"] == "Trabalho"

      listed = call_tool(conn, "list_activities", %{"date" => date, "category_id" => category.id})

      assert [%{"title" => "Revisar PR", "notes" => "/plans/abc/run"}] =
               listed["structuredContent"]["activities"]

      other_category =
        call_tool(conn, "list_activities", %{
          "date" => date,
          "category_id" => Ecto.UUID.generate()
        })

      assert other_category["structuredContent"]["activities"] == []
    end

    test "create_activity liga planos à atividade e list_activities os devolve", %{
      conn: conn,
      user: user,
      other: other
    } do
      {:ok, category} = Priorities.create_category(user, %{name: "Trabalho"})
      {:ok, item} = Priorities.create_item(user, category, %{item_type: :manual, title: "Rotina"})
      {:ok, plan} = Plans.create_plan("user:#{user.id}", %{name: "Pomodoro", tree: hiit_tree()})
      {:ok, alheio} = Plans.create_plan("user:#{other.id}", %{name: "Alheio", tree: hiit_tree()})
      date = Date.to_iso8601(Priorities.Clock.today())

      created =
        call_tool(conn, "create_activity", %{
          "title" => "Foco",
          "item_id" => item.id,
          "date" => date,
          "plan_ids" => [plan.id]
        })

      refute created["isError"]
      assert [%{"id" => plan_id, "name" => "Pomodoro"}] = created["structuredContent"]["plans"]
      assert plan_id == plan.id

      listed = call_tool(conn, "list_activities", %{"date" => date})
      assert [%{"plans" => [%{"name" => "Pomodoro"}]}] = listed["structuredContent"]["activities"]

      denied =
        call_tool(conn, "create_activity", %{
          "title" => "Com plano alheio",
          "item_id" => item.id,
          "plan_ids" => [alheio.id]
        })

      assert denied["isError"]

      assert [%{"title" => "Foco"}] =
               call_tool(conn, "list_activities", %{"date" => date})["structuredContent"][
                 "activities"
               ]
    end

    test "create_activity recusa prioridade de outro usuário e data inválida", %{
      conn: conn,
      other: other
    } do
      {:ok, category} = Priorities.create_category(other, %{name: "Alheia"})

      {:ok, item} =
        Priorities.create_item(other, category, %{item_type: :manual, title: "Alheio"})

      denied = call_tool(conn, "create_activity", %{"title" => "X", "item_id" => item.id})
      assert denied["isError"]

      bad_date = call_tool(conn, "create_activity", %{"title" => "X", "date" => "ontem"})
      assert bad_date["isError"]
      assert bad_date["structuredContent"]["error"]["code"] == "validation_error"
    end

    test "cria categoria e prioridade e recusa categoria alheia", %{
      conn: conn,
      other_conn: other_conn
    } do
      created = call_tool(conn, "create_category", %{"name" => "Estudos"})
      refute created["isError"]
      category_id = created["structuredContent"]["id"]

      priority =
        call_tool(conn, "create_priority", %{"category_id" => category_id, "title" => "ENEM"})

      refute priority["isError"]

      assert %{"title" => "ENEM", "category" => %{"id" => ^category_id}} =
               priority["structuredContent"]

      denied =
        call_tool(other_conn, "create_priority", %{"category_id" => category_id, "title" => "X"})

      assert denied["structuredContent"]["error"]["code"] == "not_found"
    end

    test "edita, move, liga plano e descarta uma atividade", %{conn: conn, user: user} do
      {:ok, category} = Priorities.create_category(user, %{name: "Trabalho"})
      {:ok, item} = Priorities.create_item(user, category, %{item_type: :manual, title: "Rotina"})
      {:ok, plan} = Plans.create_plan("user:#{user.id}", %{name: "Pomodoro", tree: hiit_tree()})

      %{"structuredContent" => %{"id" => id}} =
        call_tool(conn, "create_activity", %{"title" => "Rascunho", "item_id" => item.id})

      edited =
        call_tool(conn, "update_activity", %{
          "activity_id" => id,
          "title" => "Relatório",
          "max_deadline" => "2027-01-10"
        })

      assert %{"title" => "Relatório", "max_deadline" => "2027-01-10"} =
               edited["structuredContent"]

      cleared = call_tool(conn, "update_activity", %{"activity_id" => id, "max_deadline" => ""})
      assert %{"title" => "Relatório", "max_deadline" => nil} = cleared["structuredContent"]

      linked = call_tool(conn, "link_activity_plan", %{"activity_id" => id, "plan_id" => plan.id})
      assert [%{"name" => "Pomodoro"}] = linked["structuredContent"]["plans"]

      unlinked =
        call_tool(conn, "unlink_activity_plan", %{"activity_id" => id, "plan_id" => plan.id})

      assert [] = unlinked["structuredContent"]["plans"]

      done =
        call_tool(conn, "set_activity_status", %{"activity_id" => id, "action" => "complete"})

      assert %{"status" => "concluida"} = done["structuredContent"]

      reopened =
        call_tool(conn, "set_activity_status", %{"activity_id" => id, "action" => "reopen"})

      assert %{"status" => "pendente"} = reopened["structuredContent"]

      discarded =
        call_tool(conn, "set_activity_status", %{"activity_id" => id, "action" => "discard"})

      assert %{"status" => "descartada"} = discarded["structuredContent"]
    end

    test "atividade alheia, ação desconhecida e plano alheio são recusados", %{
      conn: conn,
      other_conn: other_conn,
      user: user,
      other: other
    } do
      {:ok, category} = Priorities.create_category(user, %{name: "Trabalho"})
      {:ok, item} = Priorities.create_item(user, category, %{item_type: :manual, title: "Rotina"})
      {:ok, alheio} = Plans.create_plan("user:#{other.id}", %{name: "Alheio", tree: hiit_tree()})

      %{"structuredContent" => %{"id" => id}} =
        call_tool(conn, "create_activity", %{"title" => "Minha", "item_id" => item.id})

      assert call_tool(other_conn, "update_activity", %{"activity_id" => id, "title" => "Roubada"})[
               "isError"
             ]

      assert call_tool(other_conn, "set_activity_status", %{
               "activity_id" => id,
               "action" => "discard"
             })["isError"]

      invalid = call_tool(conn, "set_activity_status", %{"activity_id" => id, "action" => "voar"})
      assert invalid["structuredContent"]["error"]["code"] == "validation_error"

      assert call_tool(conn, "link_activity_plan", %{"activity_id" => id, "plan_id" => alheio.id})[
               "isError"
             ]

      bad_date =
        call_tool(conn, "update_activity", %{"activity_id" => id, "max_deadline" => "amanhã"})

      assert bad_date["structuredContent"]["error"]["code"] == "validation_error"
    end

    test "escrita pede priorities:write", %{user: user} do
      denied = call_tool(read_only_conn(user), "create_activity", %{"title" => "X"})

      assert %{"required_scope" => "priorities:write"} = denied["structuredContent"]["error"]
    end
  end

  describe "estudo" do
    test "list_books traz os livros do usuário", %{conn: conn, user: user} do
      {:ok, _book} =
        AdaptiveStudy.create_material(user, %{
          title: "Dom Casmurro",
          format: :epub,
          status: "draft"
        })

      assert [%{"title" => "Dom Casmurro", "chapter_count" => 0}] =
               call_tool(conn, "list_books")["structuredContent"]["books"]
    end
  end

  test "associação aponta para o que a rotina usa mesmo depois de criada", %{
    conn: conn,
    user: user
  } do
    {:ok, category} = Priorities.create_category(user, %{name: "Trabalho"})
    {:ok, routine} = Routines.create_routine(user, %{name: "Dia"})

    {:ok, _} =
      Routines.add_association(routine, user, %{
        type: :category,
        category_id: category.id,
        description: "onde criar"
      })

    [%{"associations" => [%{"target" => %{"name" => "Trabalho"}}]}] =
      call_tool(conn, "list_routines")["structuredContent"]["routines"]
  end

  defp register(label) do
    {:ok, user} =
      Accounts.register_user(
        %{
          email: "#{label}#{System.unique_integer([:positive])}@teste.com",
          password: "senha12345"
        },
        authorize?: false
      )

    user
  end

  defp read_only_conn(user) do
    raw = "quiz_" <> Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
    hash = :crypto.hash(:sha256, raw) |> Base.encode16(case: :lower)

    ApiToken
    |> Ash.Changeset.for_create(
      :create,
      %{user_id: user.id, name: "Somente leitura", token_hash: hash, scopes: ["quizzes:read"]},
      authorize?: false
    )
    |> Ash.create!()

    api_conn(build_conn(), raw)
  end

  defp call_tool(conn, name, args \\ %{}) do
    response =
      conn
      |> recycle()
      |> post(~p"/api/mcp", %{
        "jsonrpc" => "2.0",
        "id" => 1,
        "method" => "tools/call",
        "params" => %{"name" => name, "arguments" => args}
      })
      |> json_response(200)

    response["result"]
  end

  defp api_conn(conn, token) do
    conn
    |> put_req_header("accept", "application/json")
    |> put_req_header("content-type", "application/json")
    |> put_req_header("authorization", "Bearer #{token}")
  end
end
