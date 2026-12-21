defmodule QuizProjectWeb.Mcp.StudyTools do
  @moduledoc """
  Ferramentas MCP de estudo: livros (EPUB) do usuário com o progresso de
  leitura. É por aqui que uma IA descobre o id de um livro para preencher um
  espaço aberto de rotina.
  """

  import QuizProjectWeb.Mcp.Result

  alias QuizProject.AdaptiveStudy
  alias QuizProject.AdaptiveStudy.Books
  alias QuizProject.Attempts
  alias QuizProject.Quizzes

  def definitions do
    %{
      "list_books" => %{
        description:
          "Lista os livros (EPUB) do usuário, do mais recente ao mais antigo, com o progresso " <>
            "de leitura (capítulo atual e total).",
        scope: nil,
        properties: %{},
        required: []
      },
      "get_book" => %{
        description:
          "Um livro com o sumário (capítulos em ordem de leitura) e o capítulo em que o " <>
            "usuário parou. Use para planejar leitura (\"ler do capítulo 4 ao 6\").",
        scope: nil,
        properties: %{
          "book_id" => %{type: "string", description: "ID do livro (veja list_books)"}
        },
        required: ["book_id"]
      },
      "get_quiz_performance" => %{
        description:
          "Desempenho do usuário nas próprias tentativas de um quiz, da mais antiga à mais " <>
            "recente: percentual, acertos, erros e \"não sei\" de cada uma, melhor resultado " <>
            "e a variação entre a primeira e a última. Serve para decidir o que revisar.",
        scope: nil,
        properties: %{
          "quiz_id" => %{type: "string", description: "ID do quiz (veja list_quizzes)"}
        },
        required: ["quiz_id"]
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

  def run("get_book", %{"book_id" => id}, user) do
    with {:ok, book} <- AdaptiveStudy.get_material(id, user),
         true <- book.format == :epub do
      chapters = Books.list_chapters(book.id)
      position = Books.get_position(user.id, book.id)
      current = position && Enum.find(chapters, &(&1.id == position.chapter_id))

      ok(%{
        id: book.id,
        title: book.title,
        status: book.status,
        chapter_count: length(chapters),
        current_chapter: current && current.position,
        chapters: Enum.map(chapters, &%{position: &1.position, title: &1.title, level: &1.level})
      })
    else
      false -> domain_error(:not_found)
      {:error, error} -> domain_error(error)
    end
  end

  def run("get_quiz_performance", %{"quiz_id" => id}, user) do
    with {:ok, quiz} <- Quizzes.get_owned_quiz(id, user) do
      attempts = Attempts.list_finished_for_participant(user, quiz.id)

      percents =
        attempts |> Enum.map(& &1.percent) |> Enum.reject(&is_nil/1) |> Enum.map(&to_float/1)

      ok(%{
        quiz: %{id: quiz.id, name: latest_name(quiz)},
        attempts_count: length(attempts),
        best_percent: percents |> Enum.max(fn -> nil end),
        change_percent: change(percents),
        attempts: Enum.map(attempts, &attempt/1)
      })
    else
      {:error, error} -> domain_error(error)
    end
  end

  def run(_name, _args, _user), do: validation(["argumentos inválidos"])

  defp latest_name(%{versions: versions}) do
    case Enum.max_by(versions, & &1.version_number, fn -> nil end) do
      nil -> nil
      version -> version.name
    end
  end

  defp attempt(attempt) do
    summary = Attempts.result_summary(attempt)

    %{
      id: attempt.id,
      quiz_version_id: attempt.quiz_version_id,
      finished_at: datetime(attempt.finished_at),
      percent: attempt.percent && to_float(attempt.percent),
      correct: summary.correct,
      incorrect: summary.incorrect,
      partial: summary.partial,
      dont_know: summary.dont_know,
      total: summary.total
    }
  end

  defp change([first | rest]) when rest != [], do: Float.round(List.last(rest) - first, 1)
  defp change(_percents), do: nil

  defp to_float(%Decimal{} = value), do: value |> Decimal.to_float() |> Float.round(1)
end
