# Statusline mostra o modo `manual` ao iniciar enquanto a TUI está em `auto`

- **Status:** Dropped
- **Reported:** 2026-11-22
- **Severity:** medium
- **Environment:** local, Claude Code 2.1.330, checkout do repositório (`develop` = 0.3.0 mais a correção não commitada da cadeia da `statusLine` do usuário)
- **Source:** user report
- **Related:** feature `status-interativo` (modo ao vivo, lançada na 0.3.0)

## Evidence

Reported by the user. Dados reunidos pela sessão principal:

- `~/.claude/settings.json` tem `permissions.defaultMode = "auto"`; o `.claude/settings.json` do projeto não define `defaultMode`.
- A aba onde ocorreu roda o checkout do repositório, com `CLAUDINHO_CHAIN_CMD` definido (visto no arquivo de settings e no env da aba).
- Ainda não verificado se a 0.3.0 sozinha (sem a correção não commitada da cadeia da `statusLine`) também mostra o problema.

Palavras do usuário: "abro o Claudinho e na statusline está que o modo atual é manual, mas acima o claude mostra que está no modo auto; quando troco Shift+Tab ambos sincronizam; fechei e abri de novo e estava manual na statusline e auto abaixo do campo de input".

## Steps to reproduce

1. Definir `permissions.defaultMode = "auto"` nas settings do usuário.
2. Abrir uma aba do Claude com `:Claudinho`.
3. Antes de qualquer Shift+Tab, comparar o item de modo da statusline com o indicador de modo do Claude abaixo do campo de input.
4. Fechar e abrir de novo: o mesmo se repete a cada início.

## Expected behavior

A statusline mostra `auto` desde a primeira atualização, igual à TUI.

## Actual behavior

A statusline mostra `manual` e a TUI mostra `auto`. Após um Shift+Tab, os dois concordam. Repete a cada novo início.

## Dropped (2026-11-25)

O usuário relatou em 2026-11-25 que o problema não acontece mais: ao abrir o Claudinho com `permissions.defaultMode = "auto"`, a statusline e a TUI mostram o mesmo modo. Nenhuma causa raiz foi diagnosticada e não se conhece commit que tenha corrigido. Uma ligação plausível, mas não verificada, é a correção da 0.3.1 (`81f38e3 fix: run the user's statusLine from the relay of each tab`), já que a entrada foi registrada enquanto essa correção ainda estava sem commit na árvore de trabalho. Se voltar a acontecer, reabrir esta entrada em vez de criar uma nova.

## Root cause

Not diagnosed. The bug no longer reproduces.

## Fix

No fix applied; dropped. See "Dropped" above for the plausible but unverified link to 81f38e3.
