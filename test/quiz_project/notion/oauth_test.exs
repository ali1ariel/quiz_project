defmodule QuizProject.Notion.OAuthTest do
  # `notion_req_options` é configuração global do app — não pode rodar em
  # paralelo com outro teste que também a manipule (mesmo padrão de
  # `GoogleCalendar.OAuthTest`).
  use QuizProject.DataCase, async: false

  alias QuizProject.Notion.OAuth

  setup do
    Application.put_env(:quiz_project, :notion_req_options, plug: {Req.Test, __MODULE__})
    on_exit(fn -> Application.delete_env(:quiz_project, :notion_req_options) end)
    :ok
  end

  test "authorize_url inclui client_id, redirect_uri, owner e o state" do
    url = OAuth.authorize_url("state-xyz")

    assert url =~ "https://api.notion.com/v1/oauth/authorize?"
    assert url =~ "client_id=test-notion-client-id"
    assert url =~ "state=state-xyz"
    assert url =~ "owner=user"
    assert url =~ "response_type=code"
  end

  test "exchange_code manda Basic Auth e corpo JSON, e devolve os dados do token" do
    Req.Test.stub(__MODULE__, fn conn ->
      assert {"authorization", "Basic " <> _} =
               Enum.find(conn.req_headers, fn {key, _} -> key == "authorization" end)

      assert {"notion-version", "2022-06-28"} =
               Enum.find(conn.req_headers, fn {key, _} -> key == "notion-version" end)

      {:ok, raw_body, conn} = Plug.Conn.read_body(conn)
      body = Jason.decode!(raw_body)

      assert body["grant_type"] == "authorization_code"
      assert body["code"] == "auth-code-123"
      assert body["redirect_uri"] == "http://localhost:4002/settings/notion/callback"

      Req.Test.json(conn, %{
        "access_token" => "notion-access-1",
        "bot_id" => "bot-1",
        "workspace_name" => "Meu Workspace",
        "workspace_icon" => "https://example.com/icon.png",
        "workspace_id" => "workspace-1"
      })
    end)

    assert {:ok, token_data} = OAuth.exchange_code("auth-code-123")
    assert token_data.access_token == "notion-access-1"
    assert token_data.bot_id == "bot-1"
    assert token_data.workspace_name == "Meu Workspace"
    assert token_data.workspace_icon == "https://example.com/icon.png"
    assert token_data.workspace_id == "workspace-1"
  end

  test "exchange_code propaga erro HTTP do Notion" do
    Req.Test.stub(__MODULE__, fn conn ->
      conn |> Plug.Conn.put_status(400) |> Req.Test.json(%{"error" => "invalid_grant"})
    end)

    assert {:error, {:http_error, 400, _body}} = OAuth.exchange_code("codigo-invalido")
  end
end
