defmodule QuizProjectWeb.Mcp.Server do
  @moduledoc """
  Servidor MCP (Model Context Protocol) sobre o transporte Streamable HTTP.

  Implementa o subconjunto stateless do protocolo: `initialize`, `ping`,
  `tools/list` e `tools/call` como mensagens JSON-RPC 2.0 em um único POST.
  Notificações e respostas do cliente são aceitas sem corpo (HTTP 202).
  """

  alias QuizProjectWeb.Mcp.Tools

  @default_protocol_version "2025-06-18"
  @supported_protocol_versions ["2025-06-18", "2025-03-26", "2024-11-05"]

  @server_info %{name: "quiz_project", title: "Quiz Project", version: "0.1.0"}
  @instructions """
  Quiz Project reúne áreas que se conectam. Mapa:

  - Rotinas: roteiros (instruções) com associações a plano, prioridade, categoria, livro ou quiz. \
  Comece por list_routines: se o usuário pedir algo que uma rotina cobre, siga as instruções dela. \
  Associação com open_slot=true é um espaço aberto: descubra o id com a ferramenta de how_to_fill \
  ou pergunte ao usuário.
  - Prioridades e Kanban: categorias contêm prioridades; atividades são os cards do dia. \
  Dia: list_activities (dia ou intervalo), list_overdue_activities, create_activity, \
  update_activity, set_activity_status (concluir, descartar, reabrir…), snooze_activity, \
  reschedule_event, checklist (*_activity_task) e vínculo com planos (link_activity_plan). \
  Estrutura: list_categories, create_category, create_priority. Hábitos: list_habits, \
  create_habit, archive_habit; marque um hábito como feito com set_activity_status na \
  today_activity dele. Retrospectiva: get_day_summary e get_category_summary.
  - Cronômetros: planos de cronômetros em blocos repetíveis. \
  Ferramentas: list_plans, export_plan, import_plan, update_plan, set_plan_archived, \
  list_plan_sessions (execuções e desfechos), get_plan_session (etapas e pausas de uma execução).
  - Estudo: livros EPUB com progresso de leitura (list_books, get_book com os capítulos) e \
  desempenho em quizzes (get_quiz_performance).
  - Quizzes: criação, edição, validação e publicação. Ferramentas: list_quizzes e demais *_quiz*.
  - Loja e métricas: create_product e get_metrics.
  - Saúde (medições corporais): para analisar a evolução, comece por get_body_summary; use \
  get_body_trend para a série por medição, semana ou mês e compare_body_periods para dois \
  intervalos. Registros: list_body_measurements, get_body_measurement, create_body_measurement, \
  update_body_measurement, delete_body_measurement (apaga de vez: confirme antes) e \
  import_body_measurements (CSV do openScale). "better"/"worse" seguem uma convenção geral \
  (better_when), não são avaliação médica.
  - Saúde (dados do relógio): list_health_records traz sono, exercícios, frequência cardíaca, \
  Energy Score e temperatura da pele; get_health_record traz um registro com as leituras completas.

  Leituras não pedem escopo, exceto as de Saúde (body_metrics:read); escritas pedem (quizzes:write, plans:write, routines:write, \
  priorities:write, store:write, body_metrics:write).
  """

  @doc """
  Processa uma mensagem JSON-RPC já decodificada.

  Retorna `{:reply, resposta}` para requisições ou `:accepted` para
  notificações e respostas enviadas pelo cliente.
  """
  def handle(%{"_json" => messages}, _user, _token) when is_list(messages) do
    {:reply, error_response(nil, -32600, "Lotes JSON-RPC não são suportados")}
  end

  def handle(%{"jsonrpc" => "2.0", "method" => method} = message, user, token) do
    case Map.fetch(message, "id") do
      {:ok, id} when not is_nil(id) ->
        {:reply, dispatch(method, Map.get(message, "params", %{}), id, user, token)}

      _ ->
        :accepted
    end
  end

  # Respostas do cliente (resultado de requisições iniciadas pelo servidor).
  def handle(%{"jsonrpc" => "2.0", "id" => _id} = message, _user, _token)
      when is_map_key(message, "result") or is_map_key(message, "error") do
    :accepted
  end

  def handle(message, _user, _token) do
    {:reply, error_response(Map.get(message, "id"), -32600, "Requisição JSON-RPC inválida")}
  end

  defp dispatch("initialize", params, id, _user, _token) do
    result(id, %{
      protocolVersion: negotiate_version(params["protocolVersion"]),
      capabilities: %{tools: %{listChanged: false}},
      serverInfo: @server_info,
      instructions: @instructions
    })
  end

  defp dispatch("ping", _params, id, _user, _token), do: result(id, %{})

  defp dispatch("tools/list", _params, id, _user, _token) do
    result(id, %{tools: Tools.definitions()})
  end

  defp dispatch("tools/call", %{"name" => name} = params, id, user, token) do
    case Tools.call(name, Map.get(params, "arguments", %{}), user, token.scopes) do
      {:ok, tool_result} -> result(id, tool_result)
      {:error, :unknown_tool} -> error_response(id, -32602, "Ferramenta desconhecida: #{name}")
    end
  end

  defp dispatch("tools/call", _params, id, _user, _token) do
    error_response(id, -32602, "O parâmetro name é obrigatório")
  end

  defp dispatch(method, _params, id, _user, _token) do
    error_response(id, -32601, "Método não encontrado: #{method}")
  end

  defp negotiate_version(requested) when requested in @supported_protocol_versions,
    do: requested

  defp negotiate_version(_requested), do: @default_protocol_version

  defp result(id, result), do: %{jsonrpc: "2.0", id: id, result: result}

  defp error_response(id, code, message) do
    %{jsonrpc: "2.0", id: id, error: %{code: code, message: message}}
  end
end
