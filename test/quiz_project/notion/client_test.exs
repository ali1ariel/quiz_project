defmodule QuizProject.Notion.ClientTest do
  use QuizProject.DataCase, async: false

  alias QuizProject.Notion.Client

  setup do
    Application.put_env(:quiz_project, :notion_req_options, plug: {Req.Test, __MODULE__})
    on_exit(fn -> Application.delete_env(:quiz_project, :notion_req_options) end)
    :ok
  end

  defp assert_notion_version(conn) do
    assert {"notion-version", "2022-06-28"} =
             Enum.find(conn.req_headers, fn {key, _} -> key == "notion-version" end)

    assert {"authorization", "Bearer token-123"} =
             Enum.find(conn.req_headers, fn {key, _} -> key == "authorization" end)
  end

  test "create_page manda parent e properties corretos" do
    Req.Test.stub(__MODULE__, fn conn ->
      assert conn.request_path == "/v1/pages"
      assert_notion_version(conn)

      {:ok, raw_body, conn} = Plug.Conn.read_body(conn)
      body = Jason.decode!(raw_body)

      assert body["parent"] == %{"page_id" => "parent-1"}

      assert get_in(body, ["properties", "title", "title"])
             |> List.first()
             |> get_in(["text", "content"]) ==
               "Minha Página"

      Req.Test.json(conn, %{"id" => "page-1", "url" => "https://notion.so/page-1"})
    end)

    assert {:ok, %{"id" => "page-1"}} =
             Client.create_page("token-123", "parent-1", "Minha Página")
  end

  test "append_block_children manda os blocos recebidos" do
    children = [%{type: "paragraph", paragraph: %{rich_text: []}}]

    Req.Test.stub(__MODULE__, fn conn ->
      assert conn.request_path == "/v1/blocks/block-1/children"
      assert conn.method == "PATCH"

      {:ok, raw_body, conn} = Plug.Conn.read_body(conn)
      body = Jason.decode!(raw_body)

      assert length(body["children"]) == 1

      Req.Test.json(conn, %{"results" => [%{"id" => "child-1"}]})
    end)

    assert {:ok, %{"results" => [%{"id" => "child-1"}]}} =
             Client.append_block_children("token-123", "block-1", children)
  end

  test "retrieve_page trata 404 como erro http" do
    Req.Test.stub(__MODULE__, fn conn ->
      conn |> Plug.Conn.put_status(404) |> Req.Test.json(%{"message" => "not found"})
    end)

    assert {:error, {:http_error, 404, _body}} = Client.retrieve_page("token-123", "page-404")
  end

  test "search manda a query de texto" do
    Req.Test.stub(__MODULE__, fn conn ->
      assert conn.request_path == "/v1/search"

      {:ok, raw_body, conn} = Plug.Conn.read_body(conn)
      body = Jason.decode!(raw_body)

      assert body["query"] == "mapa mental"

      Req.Test.json(conn, %{"results" => []})
    end)

    assert {:ok, %{"results" => []}} = Client.search("token-123", "mapa mental")
  end
end
