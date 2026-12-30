defmodule QuizProjectWeb.KanbanLive.CalendarTest do
  use QuizProjectWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias QuizProject.Priorities

  setup :register_and_log_in_user

  defp category(user, name \\ "Categoria") do
    {:ok, category} = Priorities.create_category(user, %{name: name})
    category
  end

  defp manual_item(user, category, title) do
    {:ok, item} = Priorities.create_item(user, category, %{item_type: :manual, title: title})
    item
  end

  defp resolved_yesterday(user, item, title, status) do
    {:ok, activity} = Priorities.create_activity(user, %{title: title, item_id: item.id})

    resolve =
      if status == :concluida,
        do: &Priorities.complete_activity/2,
        else: &Priorities.mark_activity_not_done/2

    {:ok, activity} = resolve.(activity, user)

    activity
    |> Ash.Changeset.for_update(:update, %{}, authorize?: false)
    |> Ash.Changeset.force_change_attribute(
      :resolved_date,
      Date.add(Priorities.Clock.today(), -1)
    )
    |> Ash.update!()
  end

  describe "calendário" do
    test "título da atividade não é clicável — calendário é só consulta", %{
      conn: conn,
      user: user
    } do
      item = manual_item(user, category(user), "Item")
      resolved_yesterday(user, item, "Resolvida ontem", :concluida)

      {:ok, view, _html} =
        live(
          conn,
          ~p"/today/calendar?date=#{Date.to_iso8601(Date.add(Priorities.Clock.today(), -1))}"
        )

      assert has_element?(view, "span", "Resolvida ontem")
      refute has_element?(view, "button[phx-click='open_activity']", "Resolvida ontem")
    end

    test "corrigir desfecho troca o status sem mudar o dia em que a atividade aparece", %{
      conn: conn,
      user: user
    } do
      item = manual_item(user, category(user), "Item")
      activity = resolved_yesterday(user, item, "Marcada errado", :nao_cumprida)
      ontem = Date.add(Priorities.Clock.today(), -1)

      {:ok, view, html} = live(conn, ~p"/today/calendar?date=#{Date.to_iso8601(ontem)}")
      assert html =~ "Marcada errado"

      view
      |> element(
        "button[phx-click='correct_status'][phx-value-id='#{activity.id}'][phx-value-status='concluida']"
      )
      |> render_click()

      updated = Ash.get!(Priorities.Activity, activity.id, authorize?: false)
      assert updated.status == :concluida
      assert updated.resolved_date == ontem

      html = render(view)
      assert html =~ "Marcada errado"
    end

    test "tarefa presa a item ainda pendente aparece no dia dela, sem botões de correção",
         %{conn: conn, user: user} do
      cat = category(user)
      item = manual_item(user, cat, "Item")

      {:ok, _pending} =
        Priorities.create_activity(user, %{title: "Ainda em aberto", item_id: item.id})

      {:ok, view, _html} = live(conn, ~p"/today/calendar")

      assert has_element?(view, "#calendar-day-activities", "Ainda em aberto")
      refute has_element?(view, "button[phx-value-status='concluida']")
    end

    test "captura solta pendente (sem item) continua fora do calendário", %{
      conn: conn,
      user: user
    } do
      {:ok, _loose} = Priorities.create_activity(user, %{title: "Solta em aberto"})

      {:ok, view, _html} = live(conn, ~p"/today/calendar")

      refute has_element?(view, "#calendar-day-activities", "Solta em aberto")
    end

    test "logs do dia mostram a criação de uma atividade mesmo antes dela ser resolvida", %{
      conn: conn,
      user: user
    } do
      cat = category(user)
      item = manual_item(user, cat, "Item")

      {:ok, _pending} =
        Priorities.create_activity(user, %{title: "Ainda em aberto", item_id: item.id})

      {:ok, view, _html} = live(conn, ~p"/today/calendar")

      assert has_element?(
               view,
               "#calendar-day-logs",
               "Atividade \"Ainda em aberto\" criada."
             )
    end

    test "dá pra navegar e clicar num dia de um mês futuro", %{conn: conn, user: user} do
      proximo_mes = Date.add(Date.beginning_of_month(Priorities.Clock.today()), 32)
      data_futura = Date.beginning_of_month(proximo_mes)

      {:ok, evento} =
        Priorities.create_activity(user, %{
          title: "Consulta marcada",
          kind: :evento,
          logical_date: data_futura
        })

      {:ok, view, _html} =
        live(conn, ~p"/today/calendar?month=#{Calendar.strftime(proximo_mes, "%Y-%m")}")

      view
      |> element("a[href*='date=#{Date.to_iso8601(data_futura)}']")
      |> render_click()

      html = render(view)
      assert html =~ "Consulta marcada"
      assert evento.kind == :evento
    end

    test "evento aparece no dia marcado mesmo sem ter sido resolvido", %{conn: conn, user: user} do
      daqui_a_5_dias = Date.add(Priorities.Clock.today(), 5)

      {:ok, _evento} =
        Priorities.create_activity(user, %{
          title: "Reunião futura",
          kind: :evento,
          logical_date: daqui_a_5_dias
        })

      # O dia pode cair no mês seguinte: o endereço leva o mês, como os links da tela.
      mes = Calendar.strftime(daqui_a_5_dias, "%Y-%m")

      {:ok, view, _html} =
        live(conn, ~p"/today/calendar?month=#{mes}&date=#{Date.to_iso8601(daqui_a_5_dias)}")

      assert has_element?(view, "span", "Reunião futura")
    end
  end

  describe "filtro por categoria" do
    defp ontem, do: Date.add(Priorities.Clock.today(), -1)

    test "só mostra atividades e pílulas da categoria escolhida", %{conn: conn, user: user} do
      trabalho = category(user, "Trabalho")
      casa = category(user, "Casa")
      resolved_yesterday(user, manual_item(user, trabalho, "Item T"), "Relatório", :concluida)
      resolved_yesterday(user, manual_item(user, casa, "Item C"), "Lavar louça", :concluida)

      path = ~p"/today/calendar?date=#{Date.to_iso8601(ontem())}"
      {:ok, view, _html} = live(conn, path)

      assert has_element?(view, "#category-filter-#{trabalho.id}")
      assert has_element?(view, "#calendar-day-activities", "Relatório")
      assert has_element?(view, "#calendar-day-activities", "Lavar louça")

      view |> element("#category-filter-#{trabalho.id}") |> render_click()

      assert has_element?(view, "#calendar-day-activities", "Relatório")
      refute has_element?(view, "#calendar-day-activities", "Lavar louça")
    end

    test "categoria que não é do usuário é ignorada", %{conn: conn, user: user} do
      item = manual_item(user, category(user), "Item")
      resolved_yesterday(user, item, "Resolvida", :concluida)

      {:ok, view, _html} =
        live(
          conn,
          ~p"/today/calendar?category=#{Ecto.UUID.generate()}&date=#{Date.to_iso8601(ontem())}"
        )

      assert has_element?(view, "#calendar-day-activities", "Resolvida")
    end

    test "dia concluído só aparece com categoria filtrada", %{conn: conn, user: user} do
      trabalho = category(user, "Trabalho")
      item = manual_item(user, trabalho, "Rotina")
      resolved_yesterday(user, item, "Feita", :concluida)
      day = "#calendar-day-#{Date.to_iso8601(ontem())}"
      date = Date.to_iso8601(ontem())

      {:ok, view, _html} = live(conn, ~p"/today/calendar?date=#{date}")
      assert has_element?(view, "#{day}[data-complete='false']")
      refute has_element?(view, "#calendar-day-complete")

      {:ok, view, _html} = live(conn, ~p"/today/calendar?category=#{trabalho.id}&date=#{date}")
      assert has_element?(view, "#{day}[data-complete='true']")
      assert has_element?(view, "#calendar-day-complete")
    end

    test "dia com atividade não cumprida não é concluído", %{conn: conn, user: user} do
      trabalho = category(user, "Trabalho")
      item = manual_item(user, trabalho, "Rotina")
      resolved_yesterday(user, item, "Feita", :concluida)
      resolved_yesterday(user, item, "Faltou", :nao_cumprida)
      date = Date.to_iso8601(ontem())

      {:ok, view, _html} = live(conn, ~p"/today/calendar?category=#{trabalho.id}&date=#{date}")

      assert has_element?(view, "#calendar-day-#{date}[data-complete='false']")
      refute has_element?(view, "#calendar-day-complete")
    end

    test "avulsa pendente com data segura o dia aberto até ser resolvida", %{
      conn: conn,
      user: user
    } do
      trabalho = category(user, "Trabalho")
      item = manual_item(user, trabalho, "Rotina")
      hoje = Priorities.Clock.today()
      date = Date.to_iso8601(hoje)

      {:ok, aberta} =
        Priorities.create_activity(user, %{title: "Falta fazer", item_id: item.id})

      {:ok, feita} = Priorities.create_activity(user, %{title: "Já feita", item_id: item.id})
      {:ok, _} = Priorities.complete_activity(feita, user)

      {:ok, view, _html} = live(conn, ~p"/today/calendar?category=#{trabalho.id}&date=#{date}")
      assert has_element?(view, "#calendar-day-#{date}[data-complete='false']")
      refute has_element?(view, "#calendar-day-complete")

      {:ok, _} = Priorities.complete_activity(aberta, user)

      {:ok, view, _html} = live(conn, ~p"/today/calendar?category=#{trabalho.id}&date=#{date}")
      assert has_element?(view, "#calendar-day-#{date}[data-complete='true']")
      assert has_element?(view, "#calendar-day-complete")
    end

    test "logs do dia respeitam a categoria", %{conn: conn, user: user} do
      trabalho = category(user, "Trabalho")
      casa = category(user, "Casa")
      manual_item(user, trabalho, "Prioridade do trabalho")
      manual_item(user, casa, "Prioridade da casa")

      {:ok, view, _html} =
        live(
          conn,
          ~p"/today/calendar?category=#{trabalho.id}&date=#{Date.to_iso8601(Priorities.Clock.today())}"
        )

      assert has_element?(view, "#calendar-day-logs", "Prioridade do trabalho")
      refute has_element?(view, "#calendar-day-logs", "Prioridade da casa")
    end
  end
end
