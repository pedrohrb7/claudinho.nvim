# Bug backlog

Confirmed bugs that need fixing, one file per bug.

- File name: `YYYY-MM-DD-short-slug.md` (date the bug was reported, slug is a few words describing it).
- Start every new entry from `TEMPLATE.md`.
- Update `Status` in place as the bug moves through `Open` -> `In progress` -> `Fixed` (link the fix), `Won't fix` (say why) or `Dropped` (the bug no longer reproduces and no fix was identified; reopen the same entry if it returns). Don't delete resolved entries - they're a record.
- Entries are written only by `backlog-keeper`, so they stay deduplicated.
- An entry needs real repro steps and evidence: the request and its filtered log lines, the failing command and its output, or the UI steps the user observed. A bug reported by the user is recorded with the steps as they observed them (`Evidence: reported by the user`); the bug fix flow reproduces it end to end before fixing. A bug report with no way to reproduce it isn't actionable.
- Keep the index below in sync whenever an entry is created or its status changes.

## Index

| Entry                                                                                                                                        | Severity | Status  |
| -------------------------------------------------------------------------------------------------------------------------------------------- | -------- | ------- |
| [Teste claude_stub "is the first PATH entry" falha no runner completo](2026-11-16-claude-stub-path-first-entry-integration.md)               | medium   | Fixed   |
| [Diff unified nao redimensiona a janela do Claude para diff_width](2026-11-17-unified-diff-does-not-resize-claude-window.md)                 | low      | Open    |
| [Teste session_spec depende do ambiente de quem o executa (CLAUDINHO_PORT herdado)](2026-11-17-session-spec-depends-on-caller-env.md)        | medium   | Fixed   |
| [E937 em BufWipeout ao sair do Claude com Ctrl+C duas vezes](2026-11-17-bufwipeout-e937-on-claude-exit.md)                                   | high     | Fixed   |
| [`:bwipeout!` da aba ativa com aba vizinha deixa a janela do Claude fechada](2026-11-17-bwipeout-active-tab-closes-claude-window.md)         | medium   | Fixed   |
| [Token do WebSocket é o mesmo token das rotas POST de relay (CLAUDINHO_TOKEN)](2026-11-18-ws-token-reused-as-relay-token.md)                 | low      | Open    |
| [Conexão HTTP sem autenticação, sem prazo ocioso e sem limite esgota descritores](2026-11-18-http-clients-no-idle-deadline-or-cap.md)        | low      | Open    |
| [Esc após `:Claudinho send` pode chegar à TUI do Claude (não verificado)](2026-11-18-send-esc-reaches-claude-tui.md)                         | low      | Open    |
| [Regra 30: seleção mais recente não é reenviada a aba nova ou reiniciada](2026-11-18-rule30-selection-not-resent-to-new-tab.md)              | medium   | Fixed   |
| [QuitPre fecha a janela do Claude antes da checagem de alterações (E37)](2026-11-18-quitpre-closes-claude-window-before-e37.md)              | low      | Open    |
| [Janela do Claude deixa de ser a mais externa quando uma sidebar abre do mesmo lado](2026-11-21-claude-window-not-outermost-with-sidebar.md) | medium   | Fixed   |
| [A `statusLine` do usuário nunca roda nas abas do plugin](2026-11-21-user-statusline-never-runs.md)                                          | medium   | Fixed   |
| [Statusline mostra o modo `manual` ao iniciar enquanto a TUI está em `auto`](2026-11-22-statusline-mode-manual-at-start.md)                  | medium   | Dropped |
| [Teste session_exit_key_spec intermitente: `mode_at_exit` é `t` em vez de `nt`](2026-11-24-session-exit-key-mode-at-exit-flaky.md)           | medium   | Open    |
| [luacov lista claude_help.lua duas vezes em luacov.report.out](2026-11-28-luacov-report-duplicate-claude-help-row.md)                        | low      | Open    |
