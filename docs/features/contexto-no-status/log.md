# Implementation log - contexto-no-status

<!-- Written by /implement only, append-only. One "Run" section per /implement run and one block per task, filled from the agents' YAML reports. The stack agents read this file before coding and follow the decisions recorded here; never re-decide something already logged without a scope request. -->

## Run 2026-12-03

### Task 1 - Linha de base de testes e cobertura (done)

- **Files:** nenhum
- **Decisions:** linha de base sobre o `HEAD` (`c822071`), `BUSTED_SEED=12345 CI=true`:
  - `check`: 0 warnings, 0 erros em 237 arquivos (15,19 s)
  - `unit`: 2600 sucessos, 0 falhas, 0 erros, 44 pendentes (732,8 s)
  - `integration` (Neovim 0.12.3, plenary no SHA do CI `74b06c6`): 773 sucessos, 0 falhas, 0 erros
  - `claude --version`: 2.1.335 (as fixtures da TUI são de 2.1.332)
  - cobertura total: 88,21% (8558 linhas cobertas, 1144 não cobertas); por arquivo, os que esta feature toca: `ui/status.lua` 97,78% (5 não cobertas), `sources/session_data.lua` 96,43% (3), `session.lua` 98,68% (6), `usage.lua` 96,67% (3); os mais baixos: `ui/window.lua` 23,40%, `sources/relay.lua` 39,29%, `visual_commands.lua` 55,82%, `integrations.lua` 65,18%, `server/mock.lua` 66,94%
  - o relatório do luacov tem uma linha duplicada de `lua/claudinho/claude_help.lua` (61,15%, caminho relativo `./lua/?.lua` de um spec) ao lado da linha com caminho absoluto (96,18%); a duplicada ficou fora do total. Pré-existente, vai para o backlog no fim da execução.
- **Assumptions:** nenhuma
- **Approved scope:** nenhum
- **Migrations / env vars:** nenhuma
- **Docs pending:** nenhuma

### Task 2 - `context_window` no JSON da statusline (done)

- **Files:** `lua/claudinho/sources/session_data.lua`, `lua/claudinho/types.lua`, `tests/unit/sources/session_data_spec.lua`, `tests/fixtures/claude/statusline_context_{start,200k,1m,compact,empty,null,wrong_types}.json`
- **Decisions:**
  - `ClaudinhoStatuslineData` é declarado em `session_data.lua`, não em `types.lua`; o campo `context` entrou lá. `types.lua` só ganhou `ClaudinhoContext` (tokens, size, percent).
  - O rename `ClaudinhoUsageItem` -> `ClaudinhoRightItem` fica para a Task 4, como diz o Done when dela.
  - `context_window` reaproveita `is_empty_dict`, `finite` e `MAX_USED`: uma tabela vazia sem a metatable de `empty_dict` dá nil, com ela dá `{}`.
  - `statusline_context_wrong_types.json` não tem `version` nem `exceeds_200k_tokens` (a spec não pede).
  - Os `session_id` das fixtures novas vão de `...174001` a `...174007`.
- **Assumptions:** nenhuma
- **Approved scope:** nenhum
- **Migrations / env vars:** nenhuma
- **Docs pending:** nenhuma
- **Checks:** `check` 0 warnings; `session_data_spec` 54 sucessos; `format-check` sem mudança

### Task 3 - Valor por aba no POST de statusline (done)

- **Files:** `lua/claudinho/session.lua`, `lua/claudinho/types.lua`, `tests/unit/session_spec.lua`
- **Decisions:**
  - O ramo do contexto fica dentro do ramo de statusline de `apply_post`, antes de `screen_gen`, com o `session_data` já carregado ali. Substitui `session.data.context` inteiro só quando `same_context` diz que mudou, e só então marca `changed`.
  - POST sem `context_window` usável (ausente, `null`, `[]`, `"x"`) e POST de hook mantêm o valor.
  - `ClaudinhoSession.data` ganhou `context?: ClaudinhoContext`.
  - Os testes (`describe("context")` em "status POSTs") usam o `vim.json.decode` stubado, então passam pelo `from_statusline` real.
- **Assumptions:** nenhuma
- **Approved scope:** nenhum
- **Migrations / env vars:** nenhuma
- **Docs pending:** nenhuma
- **Checks:** `check` 0 warnings; `session_spec` 139 sucessos; os outros 13 specs que carregam `claudinho.session` passam (563 sucessos), fora `ui/status_spec`, que estava sendo editado pela Task 4 ao mesmo tempo; `format-check` sem mudança

### Task 4 - Statusline: item, abreviação, cores e ordem de corte (done)

- **Files:** `lua/claudinho/ui/status.lua`, `tests/unit/ui/status_spec.lua`
- **Decisions:**
  - `ClaudinhoRightItem` é declarado em `status.lua`, onde estava `ClaudinhoUsageItem`; `types.lua` não mudou nesta task. O nome antigo sumiu de `lua/` e `tests/`; `build` é o único chamador de `layout`.
  - `layout` monta as cinco variantes não vazias numa lista e devolve a primeira que cabe; passos sem efeito se repetem e são pulados, sem código de deduplicação.
  - Com um item só de tamanho (`ctx 200k`, 8 colunas na forma compacta) e o lado esquerdo de 24 colunas, os passos 3, 4, 5 e 6 cortam em 52, 43, 34 e 33 colunas, diferente da tabela da seção 4, que mede a forma `42%`.
  - O stub de `vim` do `busted_setup` não tem `vim.list_extend`; o código usa um laço simples.
  - `rg "%[0-9.]*[fg]"` não acha nada em `status.lua` (só `%d` e aritmética inteira).
- **Assumptions:** nenhuma
- **Approved scope:** nenhum
- **Migrations / env vars:** nenhuma
- **Docs pending:** nenhuma
- **Checks:** `check` 0 warnings; `status_spec` e os 8 specs que carregam `ui/status` ou `ui/window` passam; `format-check` sem mudança

### Task 5 - Critérios de integração (done)

- **Files:** `tests/integration/criteria_context_spec.lua` (novo, 12 casos), `tests/integration/status_click_spec.lua` (caso "ignores a click on the context item on the right, with every button")
- **Decisions:**
  - `tests/helpers/tui_child.lua` não mudou: o teste do clique calcula a célula do item no próprio spec (`nvim_eval_statusline` mais `strdisplaywidth`) e confere que a célula tem um caractere do item, então o clique não erra em silêncio.
  - Os `rate_limits.resets_at` das fixtures (1790000000) estão no passado: o spec decodifica cada fixture, troca os `rate_limits` por janelas futuras e manda pelo decoder real. `empty` vai cru; o caso `null` é decodificado e recodificado com `vim.NIL`, com um modelo a mais para saber quando o POST foi aplicado.
  - Os casos de janela estreita derivam as larguras de corte das strings reais (esquerda + `MIN_GAP` + largura de cada passo), não da tabela do plano: os 6 passos com `laststatus=2` e os passos 1 a 4 mais "nada" com `laststatus=3` (220 colunas, Neovim filho). A forma só de tamanho `ctx 200k` é coberta no caso compacto, não nos cortes de janela estreita.
  - O caso `{}` confere só que o item sai da statusline, não o que `tab.data.context` guarda.
  - O teste do clique manda `context_window = {}` no fim (num pcall) para a aba compartilhada do filho não carregar o contexto para os casos seguintes.
- **Assumptions:** nenhuma
- **Approved scope:** nenhum
- **Migrations / env vars:** nenhuma
- **Docs pending:** nenhuma
- **Checks:** no Neovim 0.12.3 com o ambiente do runner: `criteria_context_spec` 12 sucessos em 1,46 s; `status_click_spec` 39 sucessos (28,68 s); `criteria_status_spec` 20 sucessos, sem mudança (9,78 s); `check` 0 warnings em 238 arquivos; `format-check` sem mudança

### Revisão (code-reviewer: ship, sem bugs)

- **Corrigido na mesma rodada (menores):** o doc comment de `apply_post` (`session.lua`) agora diz que `session.data.context` é substituído inteiro quando o POST traz um `context_window` usável (o comentário inline foi enxugado); o brief de `sources/session_data.lua` foi requebrado na largura toda, com o mesmo texto; em `status_click_spec`, o POST de limpeza agora espera o `ctx` sair da statusline renderizada (não `data.context == nil`, porque um `context_window` vazio dá uma tabela com todos os campos nil).
- **Checks:** luacheck e treefmt limpos nos 3 arquivos; `session_spec` e `session_data_spec` 193 sucessos; `status_click_spec` 39 sucessos no 0.12.3.

### Task 6 - README.md e README.en.md (done)

- **Files:** `README.md`, `README.en.md`
- **Decisions:** subseção "Contexto" / "Context" antes de "Limites de uso" (formato, campos de origem, tabela k/M, `ctx 1M`/`ctx 200k`, por aba, cores, sem clique); parágrafo da statusline, frase dos cliques, "Janela estreita" (ordem nova, cerca de 205 colunas, de 155 a 204 só as horas saem) e Limitações atualizados; nota da medição (Opus, Sonnet e Haiku 5.5 começam com 1M; `claude-haiku-4-5` e `claude-sonnet-4-5` informam 200k)
- **Assumptions:** nenhuma
- **Approved scope:** nenhum
- **Migrations / env vars:** nenhuma
- **Docs pending:** nenhuma

### Task 7 - CHANGELOG, ARCHITECTURE, PROTOCOL e adendo do status-interativo (done)

- **Files:** `CHANGELOG.md` (Unreleased: Added e Changed), `ARCHITECTURE.md`, `PROTOCOL.md`, `docs/features/status-interativo/plan.md` (linha de cabeçalho e "## Addendum 2026-12-03" com as regras 39/40, 58/61 e 65), `docs/features/status-interativo/spec.md` (linha de cabeçalho "Adendo de 2026-12-03": a seção 5 "Largura" é substituída pela seção 3 desta spec)
- **Decisions:** nenhuma nova
- **Assumptions:** nenhuma
- **Approved scope:** nenhum
- **Migrations / env vars:** nenhuma
- **Docs pending:** nenhuma
- **Checks:** `format-check` verde (352 arquivos, 0 mudados); sem travessão no texto novo

### Task 8 - Verificação final e medição (parte automática feita; roteiro manual pendente)

- **Files:** nenhum
- **Gate** (`BUSTED_SEED=12345 CI=true`, sem `CLAUDE_CODE_SSE_PORT`, `CLAUDINHO_PORT` e `CLAUDINHO_TOKEN`): `format-check`, `check`, `unit` e `integration` no 0.12.3 e no 0.12.0, todos verdes. O `mise run all` não rodou como está porque o primeiro passo (`format`) grava arquivos; `format-check` (0 mudados em 352) ficou no lugar, e `check` e `test` rodaram como no `all`.

| Medida | Antes (Task 1) | Depois |
| --- | --- | --- |
| `unit` | 2600 sucessos, 44 pendentes | 2642 sucessos, 45 pendentes (623,6 s) |
| `integration` 0.12.3 | 773 | 786 |
| `integration` 0.12.0 | - | 786 |
| `check` | 0 warnings, 237 arquivos | 0 warnings, 238 arquivos |
| cobertura total | 88,21% | 88,35% |
| `ui/status.lua` | 97,78% (5 não cobertas) | 98,47% (4) |
| `sources/session_data.lua` | 96,43% (3) | 99,01% (1) |
| `session.lua` | 98,68% (6) | 99,36% (3) |
| `usage.lua` | 96,67% (3) | 96,67% (3), sem mudança no arquivo |

- **Diferenças:** +42 sucessos no `unit` são os casos novos de `session_data_spec`, `session_spec` e `status_spec`; o pendente a mais é `criteria_context_spec`, que fica pendente sob busted ("needs a real Neovim"); +13 na integração são os 12 casos de `criteria_context_spec` e o caso novo do clique. A cobertura sobe nos três arquivos tocados.
- **Nota:** o primeiro relatório de cobertura do gate veio de um `luacov.report.out` antigo (números iguais aos da linha de base); a sessão principal regenerou o relatório a partir do `luacov.stats.out` do gate, e os números acima são os regenerados.
- **`claude --version`:** 2.1.335, o mesmo da spec; C1 a C3 não precisam ser refeitas.
- **Comandos de critério:** sem achado. O primeiro não acha nada; o segundo só acha o `apply_post` (`session.lua` 380-417); o terceiro não acha nada; o travessão só aparece em `tests/unit/send_complete_event_spec.lua:7`, arquivo que a feature não tocou, já registrado em `docs/backlog/refactor/2026-11-17-em-dash-in-lua-comments.md`.
- **Roteiro manual:** pendente, com o usuário.
