defmodule QuizProjectWeb.McpPlanningTest do
  use QuizProjectWeb.ConnCase, async: true

  import QuizProject.PlanFixtures

  alias QuizProject.Accounts
  alias QuizProject.AdaptiveStudy
  alias QuizProject.Plans
  alias QuizProject.Priorities
  alias QuizProject.Priorities.Clock

  setup %{conn: conn} do
    user = register("dono")
    other = register("outro")
    {:ok, token, _record} = Accounts.issue_api_token(user, %{name: "MCP"})
    {:ok, other_token, _record} = Accounts.issue_api_token(other, %{name: "Outro"})

    {:ok, category} = Priorities.create_category(user, %{name: "Trabalho"})
    {:ok, item} = Priorities.create_item(user, category, %{item_type: :manual, title: "Rotina"})

    %{
      conn: api_conn(conn, token),
      other_conn: api_conn(build_conn(), other_token),
      user: user,
      other: other,
      category: category,
      item: item
    }
  end

  describe "agenda" do
    test "list_activities aceita intervalo e status, e as atrasadas têm ferramenta própria", %{
      conn: conn,
      item: item
    } do
      today = Clock.today()
      yesterday = Date.add(today, -1)
      tomorrow = Date.add(today, 1)

      for {title, date} <- [{"Ontem", yesterday}, {"Hoje", today}, {"Amanhã", tomorrow}] do
        call_tool(conn, "create_activity", %{
          "title" => title,
          "item_id" => item.id,
          "date" => Date.to_iso8601(date)
        })
      end

      listed =
        call_tool(conn, "list_activities", %{
          "date" => Date.to_iso8601(yesterday),
          "to" => Date.to_iso8601(tomorrow)
        })

      assert ["Ontem", "Hoje", "Amanhã"] =
               Enum.map(listed["structuredContent"]["activities"], & &1["title"])

      none =
        call_tool(conn, "list_activities", %{
          "date" => Date.to_iso8601(yesterday),
          "to" => Date.to_iso8601(tomorrow),
          "status" => "concluida"
        })

      assert [] = none["structuredContent"]["activities"]

      overdue = call_tool(conn, "list_overdue_activities")
      assert [%{"title" => "Ontem"}] = overdue["structuredContent"]["activities"]
    end

    test "intervalo invertido e status desconhecido são recusados", %{conn: conn} do
      backwards =
        call_tool(conn, "list_activities", %{"date" => "2027-02-10", "to" => "2027-02-01"})

      assert backwards["structuredContent"]["error"]["code"] == "validation_error"

      status = call_tool(conn, "list_activities", %{"status" => "voando"})
      assert status["structuredContent"]["error"]["code"] == "validation_error"
    end

    test "adia e cancela o adiamento, e recusa data que não é futura", %{conn: conn, item: item} do
      %{"structuredContent" => %{"id" => id}} =
        call_tool(conn, "create_activity", %{"title" => "Adiável", "item_id" => item.id})

      until = Date.to_iso8601(Date.add(Clock.today(), 3))

      snoozed = call_tool(conn, "snooze_activity", %{"activity_id" => id, "until" => until})
      refute snoozed["isError"]
      assert snoozed["structuredContent"]["id"] == id

      cleared = call_tool(conn, "clear_activity_snooze", %{"activity_id" => id})
      refute cleared["isError"]

      past = Date.to_iso8601(Date.add(Clock.today(), -2))
      denied = call_tool(conn, "snooze_activity", %{"activity_id" => id, "until" => past})
      assert denied["isError"]

      bad = call_tool(conn, "snooze_activity", %{"activity_id" => id, "until" => "depois"})
      assert bad["structuredContent"]["error"]["code"] == "validation_error"
    end

    test "reagendar só vale para evento, e atividade alheia não é achada", %{
      conn: conn,
      other_conn: other_conn,
      item: item
    } do
      %{"structuredContent" => %{"id" => id}} =
        call_tool(conn, "create_activity", %{"title" => "Tarefa", "item_id" => item.id})

      args = %{"activity_id" => id, "date" => Date.to_iso8601(Date.add(Clock.today(), 2))}

      assert call_tool(conn, "reschedule_event", args)["isError"]

      assert call_tool(other_conn, "snooze_activity", %{
               "activity_id" => id,
               "until" => args["date"]
             })["structuredContent"]["error"]["code"] == "not_found"
    end
  end

  describe "checklist" do
    test "cria, marca, reabre e remove itens", %{conn: conn, item: item} do
      %{"structuredContent" => %{"id" => id}} =
        call_tool(conn, "create_activity", %{"title" => "Com checklist", "item_id" => item.id})

      created =
        call_tool(conn, "create_activity_task", %{"activity_id" => id, "title" => "Passo 1"})

      assert [%{"id" => task_id, "title" => "Passo 1", "done" => false}] =
               created["structuredContent"]["tasks"]

      done = call_tool(conn, "toggle_activity_task", %{"activity_id" => id, "task_id" => task_id})
      assert [%{"done" => true}] = done["structuredContent"]["tasks"]

      reopened =
        call_tool(conn, "toggle_activity_task", %{"activity_id" => id, "task_id" => task_id})

      assert [%{"done" => false}] = reopened["structuredContent"]["tasks"]

      removed =
        call_tool(conn, "delete_activity_task", %{"activity_id" => id, "task_id" => task_id})

      assert [] = removed["structuredContent"]["tasks"]

      assert [] =
               call_tool(conn, "list_activity_tasks", %{"activity_id" => id})["structuredContent"][
                 "tasks"
               ]
    end

    test "item de outra atividade ou de outro usuário não é achado", %{
      conn: conn,
      other_conn: other_conn,
      item: item
    } do
      ids =
        for title <- ["A", "B"] do
          %{"structuredContent" => %{"id" => id}} =
            call_tool(conn, "create_activity", %{"title" => title, "item_id" => item.id})

          id
        end

      [a, b] = ids

      %{"structuredContent" => %{"tasks" => [%{"id" => task_id}]}} =
        call_tool(conn, "create_activity_task", %{"activity_id" => a, "title" => "Só da A"})

      assert call_tool(conn, "toggle_activity_task", %{"activity_id" => b, "task_id" => task_id})[
               "isError"
             ]

      assert call_tool(other_conn, "list_activity_tasks", %{"activity_id" => a})["isError"]
    end
  end

  describe "resumos" do
    test "get_day_summary conta por status e traz o registro do dia", %{
      conn: conn,
      category: category,
      item: item
    } do
      for title <- ["Feita", "Pendente"] do
        call_tool(conn, "create_activity", %{"title" => title, "item_id" => item.id})
      end

      %{"structuredContent" => %{"activities" => activities}} =
        call_tool(conn, "list_activities")

      feita = Enum.find(activities, &(&1["title"] == "Feita"))

      call_tool(conn, "set_activity_status", %{
        "activity_id" => feita["id"],
        "action" => "complete"
      })

      summary =
        call_tool(conn, "get_day_summary", %{"category_id" => category.id})["structuredContent"]

      assert %{"concluida" => 1, "pendente" => 1} = summary["totals"]
      assert length(summary["activities"]) == 2
      assert Enum.any?(summary["events"], &(&1["message"] =~ "concluída"))

      other_category =
        call_tool(conn, "get_day_summary", %{"category_id" => Ecto.UUID.generate()})

      assert other_category["structuredContent"]["activities"] == []
    end

    test "get_category_summary dá a taxa e os concluídos por dia", %{
      conn: conn,
      category: category,
      item: item
    } do
      for title <- ["Feita", "Não cumprida"] do
        call_tool(conn, "create_activity", %{"title" => title, "item_id" => item.id})
      end

      %{"structuredContent" => %{"activities" => activities}} =
        call_tool(conn, "list_activities")

      for {title, action} <- [{"Feita", "complete"}, {"Não cumprida", "not_done"}] do
        activity = Enum.find(activities, &(&1["title"] == title))

        call_tool(conn, "set_activity_status", %{
          "activity_id" => activity["id"],
          "action" => action
        })
      end

      summary =
        call_tool(conn, "get_category_summary", %{"category_id" => category.id})[
          "structuredContent"
        ]

      assert summary["completion_rate"] == 0.5
      assert length(summary["completed_per_day"]) == 7
      assert List.last(summary["completed_per_day"])["completed"] == 1
    end

    test "get_category_summary recusa categoria alheia e intervalo invertido", %{
      conn: conn,
      other_conn: other_conn,
      category: category
    } do
      assert call_tool(other_conn, "get_category_summary", %{"category_id" => category.id})[
               "structuredContent"
             ]["error"]["code"] == "not_found"

      backwards =
        call_tool(conn, "get_category_summary", %{
          "category_id" => category.id,
          "from" => "2027-03-10",
          "to" => "2027-03-01"
        })

      assert backwards["structuredContent"]["error"]["code"] == "validation_error"
    end
  end

  describe "hábitos" do
    test "cria o hábito, devolve a ocorrência de hoje e permite marcá-lo como feito", %{
      conn: conn,
      item: item
    } do
      created =
        call_tool(conn, "create_habit", %{"item_id" => item.id, "title" => "Planejar o dia"})

      refute created["isError"]
      habit = created["structuredContent"]
      assert %{"title" => "Planejar o dia", "frequency" => "daily"} = habit
      assert %{"id" => activity_id, "status" => "pendente"} = habit["today_activity"]

      done =
        call_tool(conn, "set_activity_status", %{
          "activity_id" => activity_id,
          "action" => "complete"
        })

      assert %{"status" => "concluida"} = done["structuredContent"]

      listed = call_tool(conn, "list_habits")["structuredContent"]["habits"]
      assert [%{"today_activity" => %{"status" => "concluida"}, "streak" => streak}] = listed
      assert streak >= 1
    end

    test "hábito semanal que não é devido hoje não tem ocorrência de hoje", %{
      conn: conn,
      item: item
    } do
      other_day = rem(Date.day_of_week(Clock.today()), 7) + 1

      created =
        call_tool(conn, "create_habit", %{
          "item_id" => item.id,
          "title" => "Semanal",
          "frequency" => "weekly",
          "weekdays" => [other_day]
        })

      assert %{"frequency" => "weekly", "today_activity" => nil} = created["structuredContent"]
    end

    test "arquiva o hábito e ele sai da lista", %{conn: conn, item: item} do
      %{"structuredContent" => %{"id" => id}} =
        call_tool(conn, "create_habit", %{"item_id" => item.id, "title" => "Temporário"})

      archived = call_tool(conn, "archive_habit", %{"habit_id" => id})
      assert %{"archived" => true} = archived["structuredContent"]

      assert [] = call_tool(conn, "list_habits")["structuredContent"]["habits"]
    end

    test "recusa frequência inválida, prioridade alheia e hábito alheio", %{
      conn: conn,
      other_conn: other_conn,
      item: item
    } do
      invalid =
        call_tool(conn, "create_habit", %{
          "item_id" => item.id,
          "title" => "X",
          "frequency" => "sempre"
        })

      assert invalid["structuredContent"]["error"]["code"] == "validation_error"

      assert call_tool(other_conn, "create_habit", %{"item_id" => item.id, "title" => "X"})[
               "isError"
             ]

      %{"structuredContent" => %{"id" => id}} =
        call_tool(conn, "create_habit", %{"item_id" => item.id, "title" => "Meu"})

      assert call_tool(other_conn, "archive_habit", %{"habit_id" => id})["isError"]
    end
  end

  describe "execuções de plano" do
    test "lista as execuções do plano do usuário e recusa o de outro", %{
      conn: conn,
      other_conn: other_conn,
      user: user
    } do
      {:ok, plan} = Plans.create_plan("user:#{user.id}", %{name: "Pomodoro", tree: hiit_tree()})

      result = call_tool(conn, "list_plan_sessions", %{"plan_id" => plan.id, "limit" => 500})
      refute result["isError"]

      assert %{"plan" => %{"name" => "Pomodoro"}, "total_sessions" => 0, "sessions" => []} =
               result["structuredContent"]

      assert call_tool(other_conn, "list_plan_sessions", %{"plan_id" => plan.id})["isError"]
    end
  end

  describe "estudo" do
    test "get_book devolve o livro, e livro de outro usuário não é achado", %{
      conn: conn,
      other_conn: other_conn,
      user: user
    } do
      {:ok, book} =
        AdaptiveStudy.create_material(user, %{
          title: "Dom Casmurro",
          format: :epub,
          status: "draft"
        })

      result = call_tool(conn, "get_book", %{"book_id" => book.id})["structuredContent"]
      assert %{"title" => "Dom Casmurro", "chapter_count" => 0, "chapters" => []} = result
      assert result["current_chapter"] == nil

      assert call_tool(other_conn, "get_book", %{"book_id" => book.id})["isError"]
    end

    test "get_quiz_performance sem tentativas, e quiz alheio recusado", %{
      conn: conn,
      other_conn: other_conn
    } do
      %{"structuredContent" => %{"quiz_id" => quiz_id}} =
        call_tool(conn, "create_quiz", %{"name" => "Prova de revisão"})

      result =
        call_tool(conn, "get_quiz_performance", %{"quiz_id" => quiz_id})["structuredContent"]

      assert %{"attempts_count" => 0, "best_percent" => nil, "change_percent" => nil} = result
      assert result["quiz"]["name"] == "Prova de revisão"

      assert call_tool(other_conn, "get_quiz_performance", %{"quiz_id" => quiz_id})["isError"]
    end
  end

  describe "edição e arquivamento de planos" do
    setup %{user: user} do
      {:ok, plan} = Plans.create_plan("user:#{user.id}", %{name: "HIIT", tree: hiit_tree()})
      %{plan: plan}
    end

    test "update_plan muda só o que foi enviado", %{conn: conn, plan: plan} do
      result = call_tool(conn, "update_plan", %{"plan_id" => plan.id, "name" => "Novo"})

      refute result["isError"]
      {:ok, updated} = Plans.get_plan(plan.id)
      assert updated.name == "Novo"
      assert length(updated.tree) == length(plan.tree)
    end

    test "update_plan recusa outro usuário, nome vazio e árvore de outro tipo", context do
      %{conn: conn, other_conn: other_conn, plan: plan} = context

      for {who, args} <- [
            {other_conn, %{"name" => "Alheio"}},
            {conn, %{"name" => ""}},
            {conn, %{"tree" => "x"}}
          ] do
        assert call_tool(who, "update_plan", Map.put(args, "plan_id", plan.id))["isError"]
      end

      assert {:ok, %{name: "HIIT"}} = Plans.get_plan(plan.id)
    end

    test "set_plan_archived arquiva, lista e desarquiva", %{conn: conn, plan: plan} do
      args = %{"plan_id" => plan.id, "archived" => true}
      refute call_tool(conn, "set_plan_archived", args)["isError"]

      assert [] = call_tool(conn, "list_plans")["structuredContent"]["plans"]

      archived = call_tool(conn, "list_plans", %{"archived" => true})
      assert [%{"archived" => true}] = archived["structuredContent"]["plans"]

      assert call_tool(conn, "update_plan", %{"plan_id" => plan.id, "name" => "X"})["isError"]

      refute call_tool(conn, "set_plan_archived", %{args | "archived" => false})["isError"]
      assert [_] = call_tool(conn, "list_plans")["structuredContent"]["plans"]
    end

    test "list_plans recusa archived que não é booleano", %{conn: conn} do
      assert call_tool(conn, "list_plans", %{"archived" => "true"})["isError"]
    end

    test "get_plan_session traz etapas e pausas da execução encerrada", context do
      %{conn: conn, plan: plan} = context
      {:ok, run} = QuizProject.Plans.Run.start_over(plan, 420_000)
      t0 = ~U[2026-12-22 08:00:00.000000Z]
      {:ok, _} = QuizProject.Plans.Run.play(run.id, now: t0)
      {:ok, _} = QuizProject.Clocks.conclude(run.id, now: DateTime.add(t0, 30, :second))
      session = QuizProject.Clocks.History.last_session(run.id)

      result =
        call_tool(conn, "get_plan_session", %{"plan_id" => plan.id, "session_id" => session.id})

      report = result["structuredContent"]["report"]
      assert report["active_ms"] == 30_000
      assert [%{"status" => "partial", "real_ms" => 30_000} | _] = report["steps"]
    end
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
