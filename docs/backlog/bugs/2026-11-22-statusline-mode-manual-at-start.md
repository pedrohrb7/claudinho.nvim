# Statusline mostra o modo `manual` ao iniciar enquanto a TUI está em `auto`

- **Status:** Open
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

## Root cause

Not diagnosed yet.

## Fix

Not diagnosed yet.
