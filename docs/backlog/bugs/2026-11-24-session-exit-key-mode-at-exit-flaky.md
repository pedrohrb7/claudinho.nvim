# Teste session_exit_key_spec intermitente: `mode_at_exit` é `t` em vez de `nt`

- **Status:** Open
- **Reported:** 2026-11-24
- **Severity:** medium
- **Environment:** local, Neovim 0.12.3 (mise), runner de integração
- **Source:** agent run: gate completo da correção de `2026-11-21-user-statusline-never-runs.md`, em develop no commit da release 0.3.1
- **Related:** [2026-11-17-bufwipeout-e937-on-claude-exit.md](2026-11-17-bufwipeout-e937-on-claude-exit.md) (origem do teste)

## Evidence

- Teste: `tests/integration/session_exit_key_spec.lua:75`, "session exit key keeps the buffer, the tab and the window when a key is typed in an ended terminal in terminal mode".
- Falha: `assert.equals("nt", result.mode_at_exit)` -> esperado `'nt'`, recebido `'t'`.
- Primeira execução (`mise exec -- ./scripts/run_integration_tests_individually.sh`, sem `CLAUDE_CODE_SSE_PORT`/`CLAUDINHO_PORT`/`CLAUDINHO_TOKEN`): 729 success, 1 failed. Log: `/tmp/claudinho_integ.log`.
- Reexecução só do arquivo: 68 success, 0 failed. Log: `/tmp/claudinho_rerun.log`.
- Pré-existente: a mudança daquele gate só tocou env e lock em `lua/claudinho/session.lua`, não o caminho de TermClose, tecla de saída ou modo.

## Steps to reproduce

1. Rodar `mise exec -- ./scripts/run_integration_tests_individually.sh` (Neovim 0.12.3, sem as variáveis `CLAUDE_CODE_SSE_PORT`, `CLAUDINHO_PORT`, `CLAUDINHO_TOKEN`).
2. Observar o teste acima: o processo `sh -c 'sleep 1; exit 0' claude-test` termina e o modo é lido.

Intermitente: falhou 1 vez; a reexecução do arquivo passou. Frequência não medida.

## Expected behavior

Com o processo encerrado, o guard sai do modo terminal para o normal (regras 39 e 40 do base-ui): `mode_at_exit == "nt"`.

## Actual behavior

Às vezes `mode_at_exit == "t"`.

## Root cause

Not diagnosed yet. Hipótese não verificada: corrida de tempo entre o fim do processo (TermClose) e a leitura do modo no teste.

## Fix

Not fixed yet.
