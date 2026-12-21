defmodule QuizProjectWeb.Mcp.StudyTools do
  @moduledoc """
  Ferramentas MCP de estudo: livros (EPUB) do usuário com o progresso de
  leitura. É por aqui que uma IA descobre o id de um livro para preencher um
  espaço aberto de rotina.
  """

  import QuizProjectWeb.Mcp.Result

  alias QuizProject.AdaptiveStudy
  alias QuizProject.AdaptiveStudy.Books

  def definitions do
    %{
      "list_books" => %{
        description:
          "Lista os livros (EPUB) do usuário, do mais recente ao mais antigo, com o progresso " <>
            "de leitura (capítulo atual e total).",
        scope: nil,
        properties: %{},
        required: []
      }
    }
  end

  def run("list_books", _args, user) do
    books = AdaptiveStudy.list_books(user)
    progress = Books.library_progress(user.id, Enum.map(books, & &1.id))

    ok(%{
      books:
        Enum.map(books, fn book ->
          %{current: current, total: total} =
            Map.get(progress, book.id, %{current: nil, total: 0})

          %{
            id: book.id,
            title: book.title,
            status: book.status,
            chapter_count: total,
            current_chapter: current,
            inserted_at: datetime(book.inserted_at)
          }
        end)
    })
  end

  def run(_name, _args, _user), do: validation(["argumentos inválidos"])
end
