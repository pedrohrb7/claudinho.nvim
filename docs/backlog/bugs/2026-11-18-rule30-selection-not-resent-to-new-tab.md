# Regra 30: seleção mais recente não é reenviada a aba nova ou reiniciada

- **Status:** Open
- **Reported:** 2026-11-18
- **Severity:** medium
- **Environment:** local
- **Source:** agent run: base-ui, review, code-reviewer; o usuário decidiu registrar para depois
- **Related:** feature base-ui, plan rule 30; `lua/claudinho/sessions.lua`, `lua/claudinho/mention_queue.lua`

## Evidence

`lua/claudinho/sessions.lua:169-182`; `lua/claudinho/mention_queue.lua` (`on_open` só descarrega a fila de menções). Não reproduzido.

- Reproduzido em 2026-11-25 (sessão principal, Neovim 0.12.3 da mise headless, `--clean`, plugin do repo no rtp, variáveis `CLAUDE_*` removidas, XDG temporários). Script: `/tmp/claude-1000/-mnt-data-workspaces-claudinho-nvim/5cec8282-98d1-46b1-a09f-e4429280482e/scratchpad/repro/rule30.lua` (setup com `track_selection = true` e um claude falso que só dorme; seleção feita numa janela do editor com `selection.update_selection()`, depois uma aba é criada ou reiniciada, depois um cliente WebSocket de `tests/helpers/ws_client.lua` conecta ao servidor da aba com o token, como o Claude faria, e contam-se as mensagens `selection_changed` em 1,5 s).
  - A) primeira aba criada com seleção na linha 3: nenhum `selection_changed` após conectar. B) segunda aba criada com seleção na linha 2: nenhum. C) aba 1 reiniciada (`:Claudinho tab-restart 1`) com seleção na linha 1: nenhum.
  - Controle: ativar uma aba já conectada (aba 1) com seleção na linha 4 entrega um `selection_changed` (linha 3, 0-based), então a parte de troca de aba da regra 30 funciona.

## Steps to reproduce

1. Tenha uma seleção ativa no editor.
2. Crie ou reinicie uma aba do Claude (ela ainda não conectou).
3. A aba vira ativa.

## Expected behavior

A seleção mais recente chega ao Claude da aba nova assim que ele conecta (se a regra 30 cobrir abas novas).

## Actual behavior

O reenvio ocorre ao ativar a aba, quando o Claude ainda não conectou: o broadcast não alcança ninguém e nada reenvia no handshake.

## Root cause

Confirmada (2026-11-25): `set_active` em `lua/claudinho/sessions.lua` chama `selection.resend_latest()` quando a aba vira ativa, antes de o Claude conectar, então o broadcast não alcança nenhum cliente. O `on_open` do servidor em `lua/claudinho/session.lua` (por volta da linha 364) só chama `session.queue:on_open()` (fila de menções) e nada reenvia a seleção mais recente após o handshake. A aba nova só recebe a seleção no próximo movimento de cursor ou mudança de seleção no editor.

## Fix

Não corrigido.

Questão aberta (resolvida em 2026-11-25): a regra 30 cobre abas novas/reiniciadas? Resposta do usuário: sim. Quando o Claude da aba ativa conecta, ele deve receber a seleção mais recente (`on_open` também deve reenviá-la). A correção entra logo depois do bug do bwipeout.
