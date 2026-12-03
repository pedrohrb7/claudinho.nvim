# luacov lista claude_help.lua duas vezes em luacov.report.out

- **Status:** Open
- **Reported:** 2026-11-28
- **Severity:** low
- **Environment:** local (checkout acessado por `/mnt/data/workspaces/claudinho.nvim` e `/home/phrb/workspaces/claudinho.nvim`)
- **Source:** agent run: aba-com-opcoes, Task 11, test-runner
- **Related:** `docs/features/aba-com-opcoes/`; [claude_stub PATH](2026-11-16-claude-stub-path-first-entry-integration.md) (efeito parecido de dois caminhos, causa não confirmada como a mesma)

## Evidence

- `./.luarocks/bin/luacov` gera `luacov.report.out` com `lua/claudinho/claude_help.lua` em duas linhas: uma com 96.18% (151 linhas, caminho absoluto) e outra com 61.15% (96 linhas).
- Hipótese não verificada: o módulo é carregado por dois caminhos (o repo abre como `/mnt/data/...` e como `/home/phrb/...`), e o luacov trata cada grafia como um arquivo.
- O entry do claude_stub cobre a duplicação de PATH por dois caminhos nos testes de integração; não cobre o relatório de cobertura.

## Steps to reproduce

1. `mise run test`.
2. `./.luarocks/bin/luacov` e procurar `claude_help.lua` em `luacov.report.out`.

## Expected behavior

Uma única linha por arquivo, com a cobertura somada.

## Actual behavior

Duas linhas para `claude_help.lua`, com números diferentes; a cobertura aparente fica distorcida.

## Root cause

Not diagnosed yet.

## Fix

Not diagnosed yet.

## Seen again

- 2026-12-03 - agent run: contexto-no-status, Task 1 (baseline) and Task 8 (gate), test-runner. Pre-existing, not caused by the feature. O relatório (`luacov -r default` depois de `mise run test`) traz uma linha com caminho absoluto (~96%) e outra com o caminho relativo `lua/claudinho/claude_help.lua` (61.15%, 96 linhas, 61 perdidas). `scripts/coverage-summary.sh` sinaliza esse caso como erro; a linha duplicada precisa ser excluída à mão dos totais.
- Causa provável (leitura do código, não reproduzida): `tests/unit/commands_spec.lua:82` carrega o módulo com `dofile("lua/claudinho/claude_help.lua")`, caminho relativo, e o luacov trata essa grafia como outro arquivo. Isso contradiz a hipótese dos dois checkouts (`/mnt/data` e `/home/phrb`); falta confirmar.
