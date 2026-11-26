# `:bwipeout!` da aba ativa com aba vizinha deixa a janela do Claude fechada

- **Status:** Fixed (2026-11-26, ainda não lançado; entra no próximo patch)
- **Reported:** 2026-11-17
- **Severity:** medium
- **Environment:** local, Neovim da mise
- **Source:** agent run: found during the review of the E937 fix (fix-bug run); pre-existing, not caused by that fix
- **Related:** feature base-ui, plan rule 44 (closing a tab makes the next higher tab active, else the next lower, and the window stays open while tabs remain); close path from the BufDelete/BufWipeout handler in `lua/claudinho/sessions.lua`; see also [E937](2026-11-17-bufwipeout-e937-on-claude-exit.md)

## Evidence

Observed in review of the E937 fix; no command output recorded. Code path: `setup_autocmds` handler in `lua/claudinho/sessions.lua` calling `M.close(n)`.

- Visto de novo / caso relacionado, NÃO VERIFICADO (2026-11-18, review, code-reviewer): `BufWipeout` da aba ativa com vizinha que tem diffs em espera executa close -> set_active -> open_pending -> open_diff_blocking (cria splits e buffers) dentro do autocmd de BufWipeout; o Neovim pode recusar mudanças de layout ali (estilo E1159). Evidência: `lua/claudinho/sessions.lua:519-523`. Precisa de reprodução.

- Reproduzido em 2026-11-25 (sessão principal, Neovim 0.12.3 da mise headless, `--clean`, plugin do repo no rtp, variáveis `CLAUDE_*` removidas, XDG temporários). Script: `/tmp/claude-1000/-mnt-data-workspaces-claudinho-nvim/5cec8282-98d1-46b1-a09f-e4429280482e/scratchpad/repro/bwipe.lua` (setup com `terminal_cmd = "sh"`, `:Claudinho`, `:Claudinho new`, depois `:bwipeout! <buf da aba 2>`), com o cursor na janela do editor e com o cursor na janela do Claude: mesmo resultado nos dois.
  - Antes: `tabs={1,2} active=2 claude_win=1002`. Depois: `tabs={1} active=1 claude_win=nil`, só a janela do editor sobra. Nenhuma mensagem de erro.
  - Trace de eventos (autocmds adicionados antes do wipe): `WinClosed 1002 (claude_win ainda 1002)` -> `BufWinLeave` -> `BufUnload (claude_win nil)` -> `BufWipeout (claude_win nil)`. `BufDelete` não disparou (o buffer do terminal é unlisted).
  - O caso relacionado dos diffs em espera dentro do `BufWipeout` NÃO foi exercitado nesta reprodução; segue NÃO VERIFICADO.

## Steps to reproduce

1. Open two Claude tabs.
2. With the second (active) tab shown, run `:bwipeout!` on its terminal buffer.

## Expected behavior

The tab closes and the Claude window shows the neighbour tab (plan rule 44).

## Actual behavior

The tab closes, but the Claude window ends up closed instead of showing the neighbour tab.

## Root cause

Confirmada (2026-11-25): o Neovim fecha todas as janelas que mostram o buffer antes de disparar `BufUnload`/`BufWipeout`. Quando o handler de `BufWipeout` em `lua/claudinho/sessions.lua` (`setup_autocmds`) chama `M.close(n, { buf_gone = true })`, `window.release(s.buf, neighbour.buf)` (`lua/claudinho/ui/window.lua`, `M.release`) não encontra janela válida e não faz nada; `set_active(next_active)` só chama `refresh`, que não faz nada sem janela visível. O registro de abas fica certo (aba 1 ativa), mas a janela continua fechada, contra a regra 44 do plano.

## Fix

Corrigido em 2026-11-26.

- `lua/claudinho/ui/window.lua` registra o fechamento num autocmd de `WinClosed` (`state.closed`, lido uma vez por `take_closed`).
- `lua/claudinho/sessions.lua`, `close`, torna a vizinha ativa na hora e guarda um `state.reopen` pendente.
- No tick seguinte, `reopen_window` mostra a janela sem foco na aba atual do Neovim e depois abre os diffs em espera da vizinha. Só foca a janela se ela tinha o cursor, nada tomou o cursor e a janela está visível. Isso também tira os diffs em espera de dentro do `BufWipeout`, o que cobre o caso relacionado que não foi verificado.
- A reabertura sobrevive ao fechamento da vizinha no mesmo passo (`:bwipeout! b2 b3`, ou fechar a aba logo depois) e é limpa na última aba e em `kill_all`.
- `lua/claudinho/types.lua` ganha os novos campos de estado.

Limite aceito (decisão do usuário): `:close | bwipeout! #` num só comando traz de volta a janela que o usuário fechou, porque nenhum evento do Neovim a distingue de um wipe. Dois revisores confirmaram de forma independente.

Testes de regressão: `tests/integration/window_spec.lua`, describe "tabs", casos "wiping the buffer of ..." (5 layouts, 2 casos de foco, guardas para aba não ativa e aba única, multi-wipe, close ou hide num passo anterior, diff em espera, float com diff em espera, fechamento da vizinha no mesmo passo); unit: `tests/unit/sessions_spec.lua`, describe "when Neovim closed the window with the wiped buffer".

Verificação: o repro `scratchpad/repro/bwipe.lua` agora termina em `after tabs={ 1 } active=1 claude_win=1003 ... 1003:buf2(terminal)` nos dois modos de cursor (antes: `claude_win=nil`). Gate: format 0 alterados, check 0 warnings, unit 2408/0/0/42 (seed 12345), integration 747/0/0 no Neovim 0.12.3. Três rodadas de review, veredito final: ship.
