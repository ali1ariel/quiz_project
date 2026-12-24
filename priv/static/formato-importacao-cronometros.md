# Como criar um JSON para importar um plano de cronômetros

Este guia explica, campo a campo, como montar o arquivo JSON que a importação de
planos de cronômetros aceita. O mesmo formato vale para:

- o botão **Importar** na tela Cronômetros;
- `POST /api/v1/plans/import` (escopo `plans:write`);
- a ferramenta MCP `import_plan` (argumento `data`).

É também o formato que o botão **Exportar** gera, então a forma mais segura de
começar é exportar um plano existente e editar o arquivo.

---

## 1. Conceitos

Um **plano** é uma árvore de nós executados em ordem:

- **Cronômetro** (`timer`): uma contagem regressiva com duração fixa.
- **Bloco** (`block`): agrupa nós e os repete `repeat` vezes.

Exemplo mental de "Foco 25/5, 4 vezes": um bloco com `repeat: 4`, contendo um
cronômetro de 25 min e outro de 5 min.

Os **ids dos nós não existem no arquivo**. Se vierem, são ignorados, e cada
importação gera ids novos.

---

## 2. Estrutura geral

```json
{
  "format": "quiz_project.plan",
  "version": 1,
  "name": "Nome do plano",
  "description": "Opcional",
  "sounds": { "plan": "none" },
  "tree": [ /* nós */ ]
}
```

| Campo         | Tipo    | Obrigatório | Regra                                                                 |
| ------------- | ------- | ----------- | --------------------------------------------------------------------- |
| `format`      | string  | sim         | Exatamente `"quiz_project.plan"`. Outro valor é recusado.             |
| `version`     | inteiro | sim         | Hoje `1`. Versão maior que a suportada é recusada.                    |
| `name`        | string  | sim         | Até 80 caracteres, não pode ser vazio.                                |
| `description` | string  | não         | Até 300 caracteres.                                                   |
| `sounds`      | objeto  | não         | Só a chave `plan` (som do fim do plano): `"none"` ou omitida.         |
| `tree`        | lista   | sim         | Lista de nós, na ordem de execução. Ao menos um cronômetro.           |

Se a conta já tem um plano com o mesmo `name`, o importado vira
`"nome - Copia 1"` (ou o menor número livre). O plano importado **nunca** é um
template.

---

## 3. Nó cronômetro (`"kind": "timer"`)

```json
{
  "kind": "timer",
  "name": "Foco",
  "color": "blue",
  "duration_ms": 1500000,
  "description": "Trabalho sem distração",
  "sound": "none",
  "mute_countdown": true,
  "pause_at_end": true
}
```

| Campo            | Tipo    | Obrigatório | Regra                                                                                  |
| ---------------- | ------- | ----------- | -------------------------------------------------------------------------------------- |
| `kind`           | string  | sim         | `"timer"`.                                                                             |
| `name`           | string  | sim         | Até 80 caracteres, não pode ser vazio.                                                 |
| `color`          | string  | sim         | Uma das cores da seção 5.                                                              |
| `duration_ms`    | inteiro | sim         | Milissegundos, de `1000` (1 s) a `86400000` (24 h).                                    |
| `description`    | string  | não         | Até 300 caracteres.                                                                    |
| `sound`          | string  | não         | `"none"` = silêncio no fim do cronômetro. Omitido = som padrão.                        |
| `mute_countdown` | boolean | não         | `true` desliga os bips dos 3 últimos segundos. Omitido equivale a `false`.             |
| `pause_at_end`   | boolean | não         | `true` faz a execução parar no fim deste cronômetro e esperar o play antes de seguir para o próximo. Omitido equivale a `false` (emenda direto). |
| `mode`           | string  | não         | Se presente, tem que ser `"countdown"`. Só existem cronômetros regressivos.            |

---

## 4. Nó bloco (`"kind": "block"`)

```json
{
  "kind": "block",
  "name": "Ciclo",
  "color": "slate",
  "repeat": 4,
  "description": "Quatro rodadas",
  "sound": "none",
  "children": [
    { "kind": "timer", "name": "Foco", "color": "blue", "duration_ms": 1500000 },
    { "kind": "timer", "name": "Pausa", "color": "green", "duration_ms": 300000 }
  ]
}
```

| Campo         | Tipo    | Obrigatório | Regra                                                                   |
| ------------- | ------- | ----------- | ----------------------------------------------------------------------- |
| `kind`        | string  | sim         | `"block"`.                                                              |
| `name`        | string  | sim         | Até 80 caracteres, não pode ser vazio.                                  |
| `color`       | string  | sim         | Uma das cores da seção 5.                                               |
| `repeat`      | inteiro | sim         | De `1` a `99`. Quantas vezes os filhos executam em sequência.           |
| `children`    | lista   | sim         | Cronômetros e/ou outros blocos. **Não pode ser vazia.**                 |
| `description` | string  | não         | Até 300 caracteres.                                                     |
| `sound`       | string  | não         | `"none"` = silêncio no fim do bloco. Omitido = som padrão.              |

Blocos podem conter blocos, até **5 níveis**.

---

## 5. Cores

`blue`, `green`, `amber`, `red`, `gray`, `slate`.

Qualquer outro valor falha com "Cor inválida.".

---

## 6. Sons

A importação aceita só duas opções, em `sound` (cronômetro e bloco) e em
`sounds.plan` (fim do plano):

| Valor      | Efeito                                         |
| ---------- | ---------------------------------------------- |
| omitido    | Toca o som padrão daquela posição.             |
| `"none"`   | Silêncio no fim daquela etapa.                 |

Qualquer outro valor falha com "Som inválido.".

---

## 7. Limites do plano inteiro

| Limite                          | Valor      | Mensagem de erro                                  |
| ------------------------------- | ---------- | ------------------------------------------------- |
| Níveis de blocos aninhados      | 5          | "Blocos aninhados demais."                        |
| Etapas totais                   | 500        | "O plano passou do limite de 500 etapas."         |
| Duração total                   | 24 horas   | "O plano passou do limite de 24 horas."           |
| Cronômetros                     | pelo menos 1 | "Adicione ao menos um cronômetro."              |

**Como contar etapas e duração:** cada repetição de um bloco conta. Um bloco com
`repeat: 4` e dois cronômetros de 25 min e 5 min soma 8 etapas e 2 h de duração
(`4 × (25 + 5) min`). Em blocos aninhados os `repeat` se multiplicam.

---

## 8. Exemplo completo

Pomodoro com 4 ciclos, uma pausa longa no fim e um bloco sem som:

```json
{
  "format": "quiz_project.plan",
  "version": 1,
  "name": "Pomodoro 4x",
  "description": "4 ciclos de 25/5 e pausa longa",
  "sounds": { "plan": "none" },
  "tree": [
    {
      "kind": "block",
      "name": "Ciclos",
      "color": "slate",
      "repeat": 4,
      "children": [
        {
          "kind": "timer",
          "name": "Foco",
          "color": "blue",
          "duration_ms": 1500000,
          "description": "Sem celular"
        },
        {
          "kind": "timer",
          "name": "Pausa curta",
          "color": "green",
          "duration_ms": 300000,
          "mute_countdown": true,
          "pause_at_end": true
        }
      ]
    },
    {
      "kind": "timer",
      "name": "Pausa longa",
      "color": "amber",
      "duration_ms": 900000,
      "sound": "none"
    }
  ]
}
```

Resultado: 9 etapas, duração total de 2 h 15 min (`4 × 30 min + 15 min`).

---

## 9. Como importar

**Pela interface:** tela Cronômetros → **Importar** → escolha o arquivo `.json`.
A tela valida e mostra uma prévia antes de criar.

**Pela API:**

```bash
curl -X POST https://SEU_DOMINIO/api/v1/plans/import \
  -H 'Authorization: Bearer quiz_SEU_TOKEN' \
  -H 'Content-Type: application/json' \
  -d @plano.json
```

O token precisa do escopo `plans:write`. Tokens emitidos antes desse escopo
existir não o têm: gere um novo.

Respostas:

- `201`: `{"data": {"id": "...", "name": "...", "timer_count": 3, "step_count": 9, "duration_ms": 8100000, ...}}`
- `422`: `{"error": {"code": "validation_error", "details": ["Cor inválida."]}}`
- `403`: `{"error": {"code": "insufficient_scope", "required_scope": "plans:write"}}`

**Pelo MCP:**

```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "method": "tools/call",
  "params": {
    "name": "import_plan",
    "arguments": { "data": { "format": "quiz_project.plan", "version": 1, "name": "...", "tree": [] } }
  }
}
```

`data` é o objeto do plano, não uma string JSON.

---

## 10. Erros comuns

| Mensagem                                                | Causa                                                      |
| ------------------------------------------------------- | ---------------------------------------------------------- |
| "O arquivo não é um JSON válido."                       | Vírgula sobrando, aspas erradas, comentário no JSON.       |
| "Documento não reconhecido: esperado format ..."        | `format` ou `version` ausente ou diferente do esperado.    |
| "Versão do formato não suportada (a máxima é 1)."       | `version` maior que 1.                                     |
| "O campo name é obrigatório (texto)."                   | `name` ausente ou não é string.                            |
| "O campo tree é obrigatório (lista de nós)."            | `tree` ausente ou não é lista.                             |
| "Dê um nome ao plano e a cada bloco e cronômetro."      | `name` vazio ou só com espaços em algum nó.                |
| "Nome longo demais (máximo 80)."                        | Nome de plano, bloco ou cronômetro acima de 80 caracteres. |
| "Descrição longa demais (máximo 300)."                  | Descrição acima de 300 caracteres.                         |
| "Duração inválida (entre 1 segundo e 24 horas)."        | `duration_ms` fora de 1000 a 86400000 ou não inteiro.      |
| "Repetição inválida (entre 1 e 99)."                    | `repeat` fora de 1 a 99 ou não inteiro.                    |
| "Há um bloco vazio."                                    | `children: []` em algum bloco.                             |
| "Só há cronômetros regressivos."                        | `mode` com valor diferente de `"countdown"`.               |
| "Árvore inválida."                                      | Nó sem `kind` reconhecido, `mute_countdown` ou `pause_at_end` não booleano, `children` não lista. |

---

## 11. Checklist antes de importar

1. `format` é `"quiz_project.plan"` e `version` é `1`.
2. `name` do plano, de cada bloco e de cada cronômetro está preenchido (até 80 caracteres).
3. Todo cronômetro tem `color` válida e `duration_ms` inteiro entre 1000 e 86400000.
4. Todo bloco tem `color` válida, `repeat` entre 1 e 99 e `children` não vazio.
5. `sound` e `sounds.plan`, quando usados, valem só `"none"`.
6. Nenhum `id` é necessário, e `mode`, se usado, é `"countdown"`.
7. Etapas totais ≤ 500, duração total ≤ 24 h, no máximo 5 níveis de blocos.
8. O JSON é válido (sem comentários nem vírgulas sobrando).
