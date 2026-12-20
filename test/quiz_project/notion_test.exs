defmodule QuizProject.NotionTest do
  # Ver comentário em `OAuthTest` sobre `notion_req_options` ser global.
  use QuizProject.DataCase, async: false

  alias QuizProject.Accounts
  alias QuizProject.Notion

  setup do
    Application.put_env(:quiz_project, :notion_req_options, plug: {Req.Test, __MODULE__})
    on_exit(fn -> Application.delete_env(:quiz_project, :notion_req_options) end)

    {:ok, user} =
      Accounts.register_user(%{email: "dono@teste.com", password: "senha12345"},
        authorize?: false
      )

    %{user: user}
  end

  defp stub_token_exchange do
    Req.Test.stub(__MODULE__, fn conn ->
      Req.Test.json(conn, %{
        "access_token" => "notion-access-1",
        "bot_id" => "bot-1",
        "workspace_name" => "Meu Workspace",
        "workspace_icon" => nil,
        "workspace_id" => "workspace-1"
      })
    end)
  end

  test "connect troca o código e salva a conexão", %{user: user} do
    stub_token_exchange()

    assert {:ok, connection} = Notion.connect(user, "auth-code-123")
    assert connection.access_token == "notion-access-1"
    assert connection.workspace_name == "Meu Workspace"

    assert {:ok, fetched} = Accounts.get_notion_connection(user)
    assert fetched.id == connection.id
  end

  test "connect reconectando substitui a conexão anterior", %{user: user} do
    stub_token_exchange()
    assert {:ok, first} = Notion.connect(user, "auth-code-123")

    assert {:ok, second} = Notion.connect(user, "auth-code-456")
    assert second.id != first.id

    assert {:ok, fetched} = Accounts.get_notion_connection(user)
    assert fetched.id == second.id
  end

  test "disconnect apaga a conexão local", %{user: user} do
    stub_token_exchange()
    {:ok, _connection} = Notion.connect(user, "auth-code-123")

    assert {:ok, _} = Notion.disconnect(user)
    assert {:error, :not_found} = Accounts.get_notion_connection(user)
  end

  test "set_parent_page sem conexão devolve :not_connected", %{user: user} do
    assert {:error, :not_connected} = Notion.set_parent_page(user, "abc123")
  end

  describe "com conexão existente" do
    setup %{user: user} do
      stub_token_exchange()
      {:ok, connection} = Notion.connect(user, "auth-code-123")
      %{connection: connection}
    end

    test "set_parent_page valida acesso e salva, aceitando ID puro", %{
      user: user,
      connection: connection
    } do
      page_id = "550e8400e29b41d4a716446655440000"

      Req.Test.stub(__MODULE__, fn conn ->
        assert conn.request_path == "/v1/pages/550e8400-e29b-41d4-a716-446655440000"
        Req.Test.json(conn, %{"id" => page_id})
      end)

      assert {:ok, updated} = Notion.set_parent_page(user, page_id)
      assert updated.parent_page_id == "550e8400-e29b-41d4-a716-446655440000"
      assert updated.id == connection.id
      assert updated.last_sync_error == nil
    end

    test "set_parent_page aceita a URL completa da página", %{user: user} do
      url = "https://www.notion.so/Minha-Pagina-550e8400e29b41d4a716446655440000"

      Req.Test.stub(__MODULE__, fn conn ->
        Req.Test.json(conn, %{"id" => "550e8400-e29b-41d4-a716-446655440000"})
      end)

      assert {:ok, updated} = Notion.set_parent_page(user, url)
      assert updated.parent_page_id == "550e8400-e29b-41d4-a716-446655440000"
    end

    test "set_parent_page devolve erro e registra quando a página não é acessível", %{
      user: user
    } do
      page_id = "550e8400e29b41d4a716446655440000"

      Req.Test.stub(__MODULE__, fn conn ->
        conn |> Plug.Conn.put_status(404) |> Req.Test.json(%{"message" => "not found"})
      end)

      assert {:error, :page_not_accessible} = Notion.set_parent_page(user, page_id)

      assert {:ok, connection} = Accounts.get_notion_connection(user)
      assert connection.parent_page_id == nil
      assert connection.last_sync_error != nil
    end

    test "set_parent_page devolve erro para entrada sem 32 caracteres hexadecimais", %{
      user: user
    } do
      assert {:error, :invalid_page_id} = Notion.set_parent_page(user, "não é uma página")
    end
  end
end
