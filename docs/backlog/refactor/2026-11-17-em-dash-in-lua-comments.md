# Em dash in pre-existing Lua comments

- **Status:** Proposed
- **Opened:** 2026-11-17
- **Scope:** `lua/claudinho/tools/open_file.lua:603`, `lua/claudinho/terminal/paste_fix.lua:133`, `tests/unit/send_complete_event_spec.lua:7`
- **Source:** agent run: base-ui, task 12, lua agent

- Visto de novo (2026-11-20, feature status-interativo, Task 14, sessão principal): `tests/unit/send_complete_event_spec.lua:7` ("disconnected path — that delivery ...") tem um em dash, vindo do commit ecad272, anterior à feature.

## Motivation

O projeto proíbe o em dash, e a Verification (Task 21) da spec base-ui o procura em `lua/`. Sem a correção, a verificação final não fica limpa.

## Current state

Dois comentários antigos usam o caractere em dash nos arquivos listados.

## Proposed change

Trocar o em dash por "-" nos dois comentários, antes da Task 21 da spec base-ui.

## Risks

Baixo: só comentários.

## Out of scope

Mudanças de comportamento do plugin.

- Visto de novo (2026-11-28, feature aba-com-opcoes, Task 11, sessão principal): `tests/unit/send_complete_event_spec.lua:7` ainda tem o em dash ("disconnected path — that delivery is debounced and never re-enters send_at_mention)"), detectado pelo comando de critérios da spec (`rg -n "\x{2014}" ... lua tests ...`). A feature não tocou o arquivo (última alteração em ecad272).
