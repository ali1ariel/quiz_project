defmodule QuizProjectWeb.Api.OpenApiController do
  use QuizProjectWeb, :controller

  @moduledoc """
  Serve o schema OpenAPI 3.1 da API v1 em `/api/openapi.json`.

  O schema é público e pronto para importar em clientes como as Actions de
  GPTs personalizados do ChatGPT (Importar de URL + autenticação Bearer).
  Os endpoints de emissão e revogação de token ficam de fora de propósito:
  agentes devem receber um token criado na tela de Configurações, nunca
  credenciais de login.
  """

  def show(conn, _params) do
    json(conn, spec(unverified_url(conn, "/api/v1")))
  end

  defp spec(base_url) do
    %{
      openapi: "3.1.0",
      info: %{
        title: "API de quizzes",
        version: "1.0.0",
        description:
          "Crie, edite, valide e publique quizzes. Todas as operações exigem um " <>
            "Bearer token gerado em Configurações → Tokens e retornam apenas os " <>
            "recursos da conta autenticada. Documentação completa em /api/docs."
      },
      servers: [%{url: base_url}],
      security: [%{bearerAuth: []}],
      paths: paths(),
      components: %{
        securitySchemes: %{
          bearerAuth: %{type: "http", scheme: "bearer", description: "Token quiz_..."}
        },
        schemas: schemas()
      }
    }
  end

  defp paths do
    %{
      "/quizzes" => %{
        get: %{
          operationId: "listQuizzes",
          summary: "Lista os quizzes da conta",
          description: "Do mais recente para o mais antigo, com resumo das versões.",
          responses: %{
            "200" => data_response("Lista de quizzes", array_of("Quiz")),
            "401" => error_response("Token ausente ou inválido")
          }
        },
        post: %{
          operationId: "createQuiz",
          summary: "Cria um quiz em rascunho",
          description:
            "Cria o quiz e sua versão 1 com status draft. O corpo pode ser vazio; " <>
              "nome e questões só são exigidos na publicação. Requer o escopo quizzes:write.",
          requestBody: json_body("QuizInput", required: false),
          responses: %{
            "201" => data_response("Versão criada", ref("Version")),
            "422" => error_response("Parâmetros inválidos")
          }
        }
      },
      "/quizzes/import" => %{
        post: %{
          operationId: "importQuiz",
          summary: "Importa um quiz completo em uma chamada",
          description:
            "Usa o formato de importação com chaves em português. " <>
              "Requer o escopo quizzes:write.",
          requestBody: json_body("ImportQuizInput", required: true),
          responses: %{
            "201" => data_response("Versão importada", ref("Version")),
            "422" => error_response("Documento inválido")
          }
        }
      },
      "/quizzes/{id}" => %{
        get: %{
          operationId: "getQuiz",
          summary: "Busca um quiz pelo ID",
          parameters: [id_param("ID do quiz (não da versão)")],
          responses: %{
            "200" => data_response("Quiz encontrado", ref("Quiz")),
            "404" => error_response("Inexistente ou de outra conta")
          }
        },
        patch: %{
          operationId: "setQuizActive",
          summary: "Ativa ou desativa um quiz",
          description: "active=false impede novas respostas; true reabre. Requer quizzes:write.",
          parameters: [id_param("ID do quiz")],
          requestBody: json_body("ActiveInput", required: true),
          responses: %{
            "200" => data_response("Quiz atualizado", ref("Quiz")),
            "404" => error_response("Inexistente ou de outra conta"),
            "422" => error_response("active precisa ser true ou false")
          }
        }
      },
      "/quizzes/{id}/drafts" => %{
        post: %{
          operationId: "createQuizDraft",
          summary: "Garante um rascunho editável",
          description:
            "Retorna o rascunho existente ou copia a última versão publicada para a " <>
              "próxima version_number. Não recebe body. Requer quizzes:write.",
          parameters: [id_param("ID do quiz")],
          responses: %{
            "201" => data_response("Rascunho disponível", ref("Version")),
            "404" => error_response("Inexistente ou de outra conta"),
            "409" => error_response("Sem versão publicada para copiar")
          }
        }
      },
      "/quiz-versions/{id}" => %{
        get: %{
          operationId: "getQuizVersion",
          summary: "Busca uma versão completa",
          description: "Inclui todas as questões e alternativas.",
          parameters: [id_param("ID da versão, obtido em Quiz.versions")],
          responses: %{
            "200" => data_response("Versão encontrada", ref("Version")),
            "404" => error_response("Inexistente ou de outra conta")
          }
        },
        patch: %{
          operationId: "updateQuizVersion",
          summary: "Atualiza metadados de um rascunho",
          description: "Corpo parcial; edita somente versões draft. Requer quizzes:write.",
          parameters: [id_param("ID da versão em rascunho")],
          requestBody: json_body("QuizInput", required: true),
          responses: %{
            "200" => data_response("Versão atualizada", ref("Version")),
            "404" => error_response("Inexistente ou de outra conta"),
            "422" => error_response("Versão publicada ou parâmetros inválidos")
          }
        }
      },
      "/quiz-versions/{id}/validate" => %{
        post: %{
          operationId: "validateQuizVersion",
          summary: "Valida um rascunho sem alterar nada",
          description:
            "Executa as regras da publicação. Uma validação negativa ainda retorna " <>
              "HTTP 200; consulte data.valid e data.errors. Não recebe body.",
          parameters: [id_param("ID da versão")],
          responses: %{
            "200" => data_response("Resultado da validação", ref("ValidationResult")),
            "404" => error_response("Inexistente ou de outra conta")
          }
        }
      },
      "/quiz-versions/{id}/publish" => %{
        post: %{
          operationId: "publishQuizVersion",
          summary: "Publica um rascunho validado",
          description:
            "Valida, publica e congela a versão. Não recebe body. Requer quizzes:publish.",
          parameters: [id_param("ID da versão em rascunho")],
          responses: %{
            "200" => data_response("Versão publicada", ref("Version")),
            "404" => error_response("Inexistente ou de outra conta"),
            "422" => error_response("Conteúdo inválido; erros em error.details")
          }
        }
      },
      "/quiz-versions/{id}/questions" => %{
        post: %{
          operationId: "createQuestion",
          summary: "Cria uma questão no rascunho",
          description:
            "Adiciona ao fim; a posição é automática. Permite salvar incompleto — " <>
              "use a validação antes de publicar. Requer quizzes:write.",
          parameters: [id_param("ID da versão em rascunho")],
          requestBody: json_body("QuestionInput", required: true),
          responses: %{
            "201" => data_response("Questão criada", ref("Question")),
            "404" => error_response("Inexistente ou de outra conta"),
            "422" => error_response("Versão publicada ou parâmetros inválidos")
          }
        }
      },
      "/products" => %{
        post: %{
          operationId: "createProduct",
          summary: "Cadastra um produto na Wish Store",
          description:
            "Imagens não são aceitas por aqui — a galeria é sempre gerenciada pela " <>
              "interface (Configurações → Loja). Requer o escopo store:write.",
          requestBody: json_body("ProductInput", required: true),
          responses: %{
            "201" => data_response("Produto criado", ref("Product")),
            "422" => error_response("Parâmetros inválidos")
          }
        }
      },
      "/plans" => %{
        get: %{
          operationId: "listPlans",
          summary: "Lista os planos de cronômetros da conta",
          description: "Sem os arquivados, os mais recentes primeiro.",
          responses: %{"200" => data_response("Planos", array_of("Plan"))}
        }
      },
      "/plans/{id}/export" => %{
        get: %{
          operationId: "exportPlan",
          summary: "Exporta um plano como documento JSON",
          description:
            "O mesmo documento do botão Exportar da interface. Funciona para templates e " <>
              "arquivados.",
          parameters: [id_param("ID do plano")],
          responses: %{
            "200" => data_response("Documento do plano", ref("PlanDocument")),
            "404" => error_response("Inexistente ou de outra conta")
          }
        }
      },
      "/plans/import" => %{
        post: %{
          operationId: "importPlan",
          summary: "Importa um plano a partir do documento exportado",
          description:
            "Cria um plano comum (nunca template) com ids novos; nome repetido ganha o " <>
              "sufixo \" - Copia x\". Requer o escopo plans:write.",
          requestBody: json_body("PlanDocument", required: true),
          responses: %{
            "201" => data_response("Plano criado", ref("Plan")),
            "422" => error_response("Documento inválido")
          }
        }
      },
      "/health/records" => %{
        get: %{
          operationId: "listHealthRecords",
          summary: "Lista os registros do Samsung Health",
          description:
            "Do mais antigo para o mais novo, com as séries completas. next_offset nulo é " <>
              "o fim. Requer body_metrics:read.",
          parameters: [
            %{
              name: "type",
              in: "query",
              schema: %{type: "string", enum: QuizProject.BodyMetrics.HealthRecord.types()}
            },
            %{name: "from", in: "query", schema: %{type: "string", format: "date"}},
            %{name: "to", in: "query", schema: %{type: "string", format: "date"}},
            %{
              name: "limit",
              in: "query",
              schema: %{type: "integer", default: 200, maximum: 1000}
            },
            %{name: "offset", in: "query", schema: %{type: "integer", default: 0}}
          ],
          responses: %{
            "200" => %{description: "Registros, total e next_offset"},
            "422" => error_response("Parâmetros inválidos")
          }
        }
      },
      "/body-metrics" => %{
        get: %{
          operationId: "listBodyMeasurements",
          summary: "Lista as medições corporais da conta",
          description:
            "Da mais antiga para a mais nova. Peso e massas em kg, percentuais em %, TMB em " <>
              "kcal. Massas derivadas e a gordura subcutânea que a balança não envia vêm " <>
              "calculadas; as demais métricas ausentes vêm nulas. Requer body_metrics:read.",
          parameters: [
            %{name: "from", in: "query", schema: %{type: "string", format: "date"}},
            %{name: "to", in: "query", schema: %{type: "string", format: "date"}}
          ],
          responses: %{
            "200" => data_response("Medições", array_of("BodyMeasurement")),
            "422" => error_response("Data inválida")
          }
        },
        post: %{
          operationId: "createBodyMeasurement",
          summary: "Registra uma medição",
          description:
            "Exige weight e ao menos um dado de composição; só cabe uma por minuto. " <>
              "measured_at sem fuso é horário de Brasília e, ausente, vale agora. " <>
              "Requer body_metrics:write.",
          requestBody: json_body("BodyMeasurementInput", required: true),
          responses: %{
            "201" => data_response("Medição criada", ref("BodyMeasurement")),
            "422" => error_response("Dados inválidos")
          }
        }
      },
      "/body-metrics/{id}" => %{
        get: %{
          operationId: "getBodyMeasurement",
          summary: "Busca uma medição",
          description: "Requer body_metrics:read.",
          parameters: [id_param("ID da medição")],
          responses: %{
            "200" => data_response("Medição", ref("BodyMeasurement")),
            "404" => error_response("Medição não encontrada")
          }
        },
        patch: %{
          operationId: "updateBodyMeasurement",
          summary: "Corrige os valores de uma medição",
          description:
            "Só os campos enviados mudam, e null apaga o campo. A data não muda. " <>
              "Requer body_metrics:write.",
          parameters: [id_param("ID da medição")],
          requestBody: json_body("BodyMeasurementInput", required: true),
          responses: %{
            "200" => data_response("Medição atualizada", ref("BodyMeasurement")),
            "404" => error_response("Medição não encontrada"),
            "422" => error_response("Dados inválidos")
          }
        },
        delete: %{
          operationId: "deleteBodyMeasurement",
          summary: "Apaga uma medição",
          description: "Não há como desfazer. Requer body_metrics:write.",
          parameters: [id_param("ID da medição")],
          responses: %{
            "204" => %{description: "Medição apagada"},
            "404" => error_response("Medição não encontrada")
          }
        }
      },
      "/metrics" => %{
        get: %{
          operationId: "getMetrics",
          summary: "Métricas agregadas de Prioridades, Kanban e Wish Store",
          description:
            "Números para auditar se os preços da loja fazem sentido perto do ritmo de " <>
              "ganho de pontos, e base para telas próprias de acompanhamento — não é uma " <>
              "conclusão fechada tipo \"caro\"/\"barato\", só os dados.",
          responses: %{
            "200" => data_response("Métricas do usuário autenticado", ref("Metrics"))
          }
        }
      },
      "/questions/{id}" => %{
        patch: %{
          operationId: "updateQuestion",
          summary: "Atualiza uma questão de rascunho",
          description:
            "Se options for enviado, substitui a coleção inteira: itens sem id são " <>
              "criados e alternativas omitidas são excluídas. Se options for omitido, " <>
              "as alternativas atuais permanecem. Requer quizzes:write.",
          parameters: [id_param("ID da questão (não o identity_key)")],
          requestBody: json_body("QuestionInput", required: true),
          responses: %{
            "200" => data_response("Questão atualizada", ref("Question")),
            "404" => error_response("Inexistente ou de outra conta"),
            "422" => error_response("Versão publicada ou parâmetros inválidos")
          }
        },
        delete: %{
          operationId: "deleteQuestion",
          summary: "Remove uma questão do rascunho",
          description: "Renumera as posições restantes. Requer quizzes:write.",
          parameters: [id_param("ID da questão")],
          responses: %{
            "204" => %{description: "Removida; sem corpo"},
            "404" => error_response("Inexistente ou de outra conta"),
            "409" => error_response("Versão não editável")
          }
        }
      }
    }
  end

  defp schemas do
    %{
      "BodyMeasurement" => %{
        type: "object",
        properties:
          Map.merge(
            Map.new(
              QuizProject.BodyMetrics.Measurement.metrics(),
              &{&1, %{type: ["number", "null"]}}
            ),
            %{
              id: %{type: "string"},
              measured_at: %{type: "string", format: "date-time"},
              date: %{type: "string", format: "date", description: "Dia em Brasília"},
              source: %{type: ["string", "null"]},
              fat_mass: %{type: ["number", "null"], description: "Calculada, em kg"},
              subcutaneous_mass: %{type: ["number", "null"], description: "Calculada, em kg"},
              subcutaneous_estimated: %{type: "boolean"}
            }
          )
      },
      "BodyMeasurementInput" => %{
        type: "object",
        properties:
          Map.merge(
            Map.new(
              QuizProject.BodyMetrics.Measurement.metrics(),
              &{&1, %{type: ["number", "null"], minimum: 0}}
            ),
            %{measured_at: %{type: "string", format: "date-time", description: "Só na criação"}}
          )
      },
      "Quiz" => %{
        type: "object",
        properties: %{
          id: %{type: "string", format: "uuid"},
          public_slug: %{type: "string", description: "Slug do link público em /q/:public_slug"},
          active: %{type: "boolean"},
          inserted_at: %{type: "string", format: "date-time"},
          updated_at: %{type: "string", format: "date-time"},
          versions: array_of("VersionSummary").schema
        }
      },
      "VersionSummary" => %{
        type: "object",
        properties: %{
          id: %{type: "string", format: "uuid"},
          version_number: %{type: "integer"},
          name: %{type: "string"},
          status: %{type: "string", enum: ["draft", "published"]},
          published_at: %{type: ["string", "null"], format: "date-time"},
          updated_at: %{type: "string", format: "date-time"}
        }
      },
      "Version" => %{
        type: "object",
        properties: %{
          id: %{type: "string", format: "uuid"},
          quiz_id: %{type: "string", format: "uuid"},
          version_number: %{type: "integer"},
          name: %{type: "string"},
          description: %{type: "string"},
          total_points: %{type: "string", description: "Decimal como string, ex.: \"100\""},
          unequal_weights: %{type: "boolean"},
          question_order_mode: %{type: "string", enum: ["fixed", "random", "ai"]},
          status: %{type: "string", enum: ["draft", "published"]},
          published_at: %{type: ["string", "null"], format: "date-time"},
          changelog: %{type: "array", items: %{type: "string"}},
          inserted_at: %{type: "string", format: "date-time"},
          updated_at: %{type: "string", format: "date-time"},
          questions: array_of("Question").schema
        }
      },
      "Question" => %{
        type: "object",
        properties: %{
          id: %{type: "string", format: "uuid"},
          identity_key: %{type: "string", format: "uuid"},
          position: %{type: "integer", description: "Iniciada em zero"},
          statement: %{type: "string"},
          type: %{type: "string", enum: ["true_false", "single", "multiple", "text"]},
          allow_partial_credit: %{type: "boolean"},
          true_false_answer: %{type: ["boolean", "null"]},
          editor_note: %{type: ["string", "null"]},
          weight: %{type: ["string", "null"], description: "Decimal como string"},
          annulled: %{type: "boolean"},
          annulled_reason: %{type: ["string", "null"]},
          options: array_of("Option").schema
        }
      },
      "Option" => %{
        type: "object",
        properties: %{
          id: %{type: "string", format: "uuid"},
          identity_key: %{type: "string", format: "uuid"},
          position: %{type: "integer"},
          text: %{type: "string"},
          correct: %{type: "boolean"}
        }
      },
      "Product" => %{
        type: "object",
        properties: %{
          id: %{type: "string", format: "uuid"},
          name: %{type: "string"},
          description: %{type: "string"},
          price: %{type: "integer", description: "Preço em pontos"},
          link_url: %{type: "string", nullable: true, description: "URL do produto externo"},
          link_text: %{
            type: "string",
            nullable: true,
            description: "Texto exibido para o link externo"
          },
          inserted_at: %{type: "string", format: "date-time"},
          updated_at: %{type: "string", format: "date-time"}
        }
      },
      "Plan" => %{
        type: "object",
        properties: %{
          id: %{type: "string", format: "uuid"},
          name: %{type: "string"},
          description: %{type: "string", nullable: true},
          template: %{type: "boolean"},
          archived: %{type: "boolean"},
          timer_count: %{type: "integer"},
          step_count: %{type: "integer", description: "Etapas na execução (cada repetição conta)"},
          duration_ms: %{type: "integer"},
          inserted_at: %{type: "string", format: "date-time"},
          updated_at: %{type: "string", format: "date-time"}
        }
      },
      "PlanDocument" => %{
        type: "object",
        required: ["format", "version", "name", "tree"],
        properties: %{
          format: %{type: "string", enum: ["quiz_project.plan"]},
          version: %{type: "integer", enum: [1]},
          name: %{type: "string", maxLength: 80},
          description: %{type: "string", nullable: true, maxLength: 300},
          sounds: %{type: "object", description: "Som do fim do plano: {\"plan\": \"id-do-som\"}"},
          tree: %{
            type: "array",
            description:
              "Nós `timer` (name, color, duration_ms, ...) e `block` (name, color, repeat, " <>
                "children, ...). Ids são ignorados na importação.",
            items: %{type: "object"}
          }
        }
      },
      "ProductInput" => %{
        type: "object",
        required: ["name", "description", "price"],
        properties: %{
          name: %{type: "string", minLength: 1},
          description: %{type: "string", minLength: 1},
          price: %{type: "integer", minimum: 1, description: "Preço em pontos"},
          link_url: %{
            type: "string",
            description: "URL do produto externo (opcional, exigido junto com link_text)"
          },
          link_text: %{
            type: "string",
            description:
              "Texto exibido para o link externo (opcional, exigido junto com link_url)"
          }
        }
      },
      "Metrics" => %{
        type: "object",
        properties: %{
          priorities: %{
            type: "object",
            properties: %{
              categories_count: %{type: "integer"},
              items: %{
                type: "object",
                properties: %{
                  active_count: %{type: "integer"},
                  archived_count: %{type: "integer"},
                  by_type: %{
                    type: "object",
                    additionalProperties: %{type: "integer"},
                    description:
                      "Contagem por item_type: book, quiz_goal, course, checklist, manual"
                  },
                  by_tier: %{
                    type: "object",
                    additionalProperties: %{type: "integer"},
                    description:
                      "Contagem por tier (S/A/B/C/D); itens sem tier somam na chave \"nil\""
                  },
                  total_store_points: %{type: "integer"}
                }
              },
              habits: %{
                type: "object",
                properties: %{
                  active_count: %{type: "integer"},
                  archived_count: %{type: "integer"},
                  avg_store_points: %{type: "number"}
                }
              }
            }
          },
          kanban: %{
            type: "object",
            properties: %{
              total_count: %{type: "integer"},
              by_status: %{
                type: "object",
                additionalProperties: %{type: "integer"},
                description: "pendente, concluida, nao_cumprida, descartada"
              },
              by_flow: %{
                type: "object",
                additionalProperties: %{type: "integer"},
                description: "todo, fazendo, feito"
              },
              by_kind: %{
                type: "object",
                additionalProperties: %{type: "integer"},
                description: "tarefa, evento"
              },
              loose_captures_count: %{type: "integer"},
              completion_rate: %{
                type: ["number", "null"],
                description: "concluídas ÷ resolvidas (flow feito); null sem nenhuma resolvida"
              },
              recent: %{
                type: "object",
                description: "Recorte de window_days dias (padrão 30)",
                properties: %{
                  window_days: %{type: "integer"},
                  count: %{type: "integer"},
                  completed_count: %{type: "integer"},
                  store_points_earned: %{type: "integer"}
                }
              }
            }
          },
          store: %{
            type: "object",
            properties: %{
              products_count: %{type: "integer"},
              price_stats: %{
                type: "object",
                properties: %{
                  min: %{type: ["integer", "null"]},
                  max: %{type: ["integer", "null"]},
                  avg: %{type: ["number", "null"]},
                  median: %{type: ["number", "null"]}
                }
              },
              redemptions: %{
                type: "object",
                properties: %{
                  count: %{type: "integer"},
                  total_points_spent: %{type: "integer"}
                }
              },
              products_never_redeemed: %{
                type: "array",
                items: %{type: "string"},
                description: "Nomes dos produtos sem nenhum resgate"
              },
              most_redeemed: %{
                type: "array",
                description: "Até 5 produtos, do mais resgatado para o menos",
                items: %{
                  type: "object",
                  properties: %{
                    id: %{type: "string", format: "uuid"},
                    name: %{type: "string"},
                    price: %{type: "integer"},
                    redemptions: %{type: "integer"}
                  }
                }
              }
            }
          },
          pricing_audit: %{
            type: "object",
            properties: %{
              window_days: %{type: "integer"},
              avg_daily_earning: %{type: "number"},
              earning_by_source: %{
                type: "object",
                additionalProperties: %{type: "integer"},
                description: "activity, activity_task, item, habit, gift_card"
              },
              wallet_balance: %{type: "integer"},
              products: %{
                type: "array",
                items: %{
                  type: "object",
                  properties: %{
                    id: %{type: "string", format: "uuid"},
                    name: %{type: "string"},
                    price: %{type: "integer"},
                    days_of_earning: %{
                      type: ["number", "null"],
                      description:
                        "price ÷ avg_daily_earning; null sem ganho registrado na janela"
                    },
                    affordable_now: %{
                      type: "boolean",
                      description: "true se o saldo atual da carteira cobre o preço"
                    }
                  }
                }
              }
            }
          }
        }
      },
      "QuizInput" => %{
        type: "object",
        description: "Todos os campos são opcionais; envie apenas o que deseja alterar.",
        properties: %{
          name: %{type: "string"},
          description: %{type: "string"},
          total_points: %{type: "number", exclusiveMinimum: 0},
          unequal_weights: %{type: "boolean"},
          question_order_mode: %{type: "string", enum: ["fixed", "random", "ai"]}
        }
      },
      "ActiveInput" => %{
        type: "object",
        required: ["active"],
        properties: %{active: %{type: "boolean"}}
      },
      "QuestionInput" => %{
        type: "object",
        properties: %{
          statement: %{type: "string"},
          type: %{type: "string", enum: ["true_false", "single", "multiple", "text"]},
          allow_partial_credit: %{type: "boolean", description: "Use apenas com multiple"},
          true_false_answer: %{
            type: ["boolean", "null"],
            description: "Exigido para publicar questões true_false"
          },
          editor_note: %{type: ["string", "null"]},
          weight: %{type: ["number", "null"]},
          position: %{type: "integer"},
          options: %{type: "array", items: ref("OptionInput")}
        }
      },
      "OptionInput" => %{
        type: "object",
        properties: %{
          id: %{
            type: "string",
            format: "uuid",
            description: "Presente preserva a alternativa; ausente cria uma nova"
          },
          text: %{type: "string"},
          correct: %{type: "boolean", default: false},
          position: %{type: "integer", default: 0}
        }
      },
      "ImportQuizInput" => %{
        type: "object",
        description: "Formato de importação com chaves em português.",
        required: ["nome", "questoes"],
        properties: %{
          nome: %{type: "string", minLength: 1},
          descricao: %{type: "string"},
          nota_total: %{type: "number", exclusiveMinimum: 0, default: 100},
          pesos_desiguais: %{type: "boolean", default: false},
          modo_ordem: %{type: "string", enum: ["fixa", "aleatoria", "ia"], default: "fixa"},
          questoes: %{type: "array", minItems: 1, items: ref("ImportQuestionInput")}
        }
      },
      "ImportQuestionInput" => %{
        type: "object",
        required: ["enunciado", "tipo"],
        properties: %{
          enunciado: %{type: "string", minLength: 1},
          tipo: %{
            type: "string",
            enum: ["verdadeiro_falso", "unica", "multipla", "discursiva"]
          },
          resposta_verdadeiro_falso: %{
            type: "boolean",
            description: "Obrigatório em verdadeiro_falso"
          },
          alternativas: %{
            type: "array",
            minItems: 2,
            description: "Obrigatório em unica e multipla",
            items: ref("ImportOptionInput")
          },
          nota_parcial: %{type: "boolean", description: "Opcional em multipla"},
          resposta_referencia: %{
            type: "string",
            description: "Referência para correção discursiva por IA"
          },
          peso: %{type: "number", minimum: 0}
        }
      },
      "ImportOptionInput" => %{
        type: "object",
        required: ["texto"],
        properties: %{
          texto: %{type: "string"},
          correta: %{type: "boolean", default: false}
        }
      },
      "ValidationResult" => %{
        type: "object",
        properties: %{
          valid: %{type: "boolean"},
          errors: %{type: "array", items: %{type: "string"}}
        }
      },
      "Error" => %{
        type: "object",
        properties: %{
          error: %{
            type: "object",
            properties: %{
              code: %{type: "string"},
              message: %{type: "string"},
              details: %{type: "array", items: %{type: "string"}}
            }
          }
        }
      }
    }
  end

  defp ref(name), do: %{"$ref" => "#/components/schemas/#{name}"}

  defp array_of(name), do: %{schema: %{type: "array", items: ref(name)}}

  defp id_param(description) do
    %{
      name: "id",
      in: "path",
      required: true,
      description: description,
      schema: %{type: "string", format: "uuid"}
    }
  end

  defp json_body(schema_name, required: required) do
    %{
      required: required,
      content: %{"application/json" => %{schema: ref(schema_name)}}
    }
  end

  defp data_response(description, schema) do
    inner =
      case schema do
        %{schema: array_schema} -> array_schema
        other -> other
      end

    %{
      description: description,
      content: %{
        "application/json" => %{
          schema: %{type: "object", properties: %{data: inner}}
        }
      }
    }
  end

  defp error_response(description) do
    %{
      description: description,
      content: %{"application/json" => %{schema: ref("Error")}}
    }
  end
end
