defmodule QuizProject.Plans.Transfer do
  @moduledoc """
  Exportação e importação de planos como JSON.

  O documento tem `format` e `version` (para recusar arquivos de outra coisa ou
  de uma versão futura), mais `name`, `description`, `sounds` e `tree`, com os
  mesmos campos de `QuizProject.Plans.Tree`. Ids dos nós não são exportados nem
  respeitados na importação: cada importação gera ids novos. A importação
  sempre cria um plano comum (nunca template) e, se o nome já existe, aplica o
  mesmo sufixo `- Copia x` das cópias. Erros voltam como lista de mensagens.
  """

  alias QuizProject.Plans
  alias QuizProject.Plans.Plan
  alias QuizProject.Plans.Tree

  @format "quiz_project.plan"
  @version 1

  def format, do: @format
  def version, do: @version

  @doc "Documento exportável do plano (mapa com chaves em texto)."
  def export(%Plan{} = plan) do
    %{
      "format" => @format,
      "version" => @version,
      "name" => plan.name,
      "description" => plan.description,
      "sounds" => plan.sounds,
      "tree" => strip_ids(plan.tree)
    }
  end

  @doc "JSON indentado, pronto para baixar."
  def export_json(%Plan{} = plan), do: plan |> export() |> Jason.encode!(pretty: true)

  @doc "Nome de arquivo seguro para o download: `nome-do-plano.json`."
  def filename(%Plan{name: name}) do
    slug =
      name
      |> String.normalize(:nfd)
      |> String.replace(~r/\p{Mn}/u, "")
      |> String.replace(~r/[^a-zA-Z0-9]+/u, "-")
      |> String.trim("-")
      |> String.downcase()

    "#{if slug == "", do: "plano", else: slug}.json"
  end

  @doc "Importa a partir de texto JSON."
  def import_json(owner_key, json) when is_binary(owner_key) and is_binary(json) do
    case Jason.decode(json) do
      {:ok, data} -> import_map(owner_key, data)
      {:error, _} -> {:error, ["O arquivo não é um JSON válido."]}
    end
  end

  @doc "Importa a partir do documento já decodificado."
  def import_map(owner_key, data) when is_binary(owner_key) do
    with {:ok, attrs} <- build(owner_key, data) do
      case Plans.create_plan(owner_key, Map.delete(attrs, :original_name)) do
        {:ok, plan} -> {:ok, plan}
        {:error, reason} -> {:error, [message(reason)]}
      end
    end
  end

  @doc """
  Valida o texto sem criar nada. Devolve o que seria criado (`name` já com o
  sufixo de cópia, se for o caso, e `original_name` como veio no arquivo) ou a
  lista de problemas: é a prévia da tela de importar.
  """
  def preview_json(owner_key, json) when is_binary(owner_key) and is_binary(json) do
    case Jason.decode(json) do
      {:ok, data} -> build(owner_key, data)
      {:error, _} -> {:error, ["O arquivo não é um JSON válido."]}
    end
  end

  # Tudo que a importação confere antes de gravar: cabeçalho, tipos, nome,
  # descrição e árvore (já sem os ids de fora).
  defp build(owner_key, %{"format" => @format, "version" => version} = data)
       when is_integer(version) and version <= @version do
    with :ok <- check_text(data, "name"),
         :ok <- check_text(data, "description"),
         :ok <- check_tree(data),
         tree = data["tree"] |> Tree.regenerate_ids() |> Tree.sanitize(),
         :ok <- check_saveable(String.trim(data["name"]), data["description"], tree) do
      {:ok,
       %{
         original_name: String.trim(data["name"]),
         name: Plans.copy_name(owner_key, String.trim(data["name"])),
         description: data["description"],
         tree: tree,
         sounds: data["sounds"]
       }}
    end
  end

  defp build(_owner_key, %{"format" => @format, "version" => _}),
    do: {:error, ["Versão do formato não suportada (a máxima é #{@version})."]}

  defp build(_owner_key, _data),
    do: {:error, ["Documento não reconhecido: esperado format \"#{@format}\" e version."]}

  defp check_saveable(name, description, tree) do
    cond do
      name == "" ->
        {:error, [message(:blank_name)]}

      String.length(name) > Tree.max_name() ->
        {:error, [message(:name_too_long)]}

      is_binary(description) and String.length(String.trim(description)) > Tree.max_description() ->
        {:error, [message(:description_too_long)]}

      true ->
        with {:error, reason} <- Tree.validate_for_save(tree), do: {:error, [message(reason)]}
    end
  end

  defp check_text(data, "name") do
    if is_binary(data["name"]), do: :ok, else: {:error, ["O campo name é obrigatório (texto)."]}
  end

  defp check_text(data, key) do
    if is_nil(data[key]) or is_binary(data[key]),
      do: :ok,
      else: {:error, ["O campo #{key} precisa ser texto."]}
  end

  defp check_tree(%{"tree" => tree}) when is_list(tree), do: :ok
  defp check_tree(_), do: {:error, ["O campo tree é obrigatório (lista de nós)."]}

  defp strip_ids(nodes) do
    Enum.map(nodes, fn node ->
      node = Map.delete(node, "id")

      case node do
        %{"children" => children} -> Map.put(node, "children", strip_ids(children))
        _ -> node
      end
    end)
  end

  @doc "Mensagem em português para os erros de salvar um plano."
  def message(:blank_name), do: "Dê um nome ao plano e a cada bloco e cronômetro."
  def message(:no_timers), do: "Adicione ao menos um cronômetro."
  def message(:empty_block), do: "Há um bloco vazio."
  def message(:too_deep), do: "Blocos aninhados demais."
  def message(:too_many_steps), do: "O plano passou do limite de #{Tree.max_steps()} etapas."
  def message(:too_long), do: "O plano passou do limite de 24 horas."
  def message(:invalid_duration), do: "Duração inválida (entre 1 segundo e 24 horas)."
  def message(:invalid_repeat), do: "Repetição inválida (entre 1 e #{Tree.max_repeat()})."
  def message(:invalid_color), do: "Cor inválida."
  def message(:invalid_sound), do: "Som inválido."
  def message(:name_too_long), do: "Nome longo demais (máximo #{Tree.max_name()})."

  def message(:description_too_long),
    do: "Descrição longa demais (máximo #{Tree.max_description()})."

  def message(:countup_not_allowed), do: "Só há cronômetros regressivos."
  def message(:invalid_tree), do: "Árvore inválida."
  def message(_), do: "Não foi possível importar o plano."
end
