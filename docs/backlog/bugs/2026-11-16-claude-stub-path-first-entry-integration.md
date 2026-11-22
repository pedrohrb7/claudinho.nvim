# Teste de integração claude_stub "is the first PATH entry" falha no runner completo

- **Status:** Fixed (2026-11-21)
- **Reported:** 2026-11-16
- **Severity:** medium
- **Environment:** local (Neovim 0.12.3, mise 2026.10.17 em `/usr/bin/mise`)
- **Source:** agent run: base-ui, Task 5 gate, test-runner
- **Related:** `docs/features/base-ui/`; `tests/minimal_init.lua`; `scripts/run_integration_tests_individually.sh`

## Evidence

- `tests/integration/claude_stub_spec.lua:13` ("is the first PATH entry") afirma que o diretório de `tests/bin/claude` é igual à primeira entrada de `vim.env.PATH`. `tests/minimal_init.lua` prepende `tests/bin` ao PATH, uma única vez.
- `mise exec -- ./scripts/run_integration_tests_individually.sh`: 3 de 3 execuções completas em 2026-11-16 falharam (525 passaram, 1 falhou), inclusive uma em `HEAD` (`19c7974`) sem alterações na working tree.
- O mesmo comando por arquivo do runner (mesmos VIMINIT, CLAUDINHO_MINIMAL_INIT e diretórios XDG temporários), isolado, passa 4 de 4, com e sem `mise exec`.
- Passou no runner completo nos gates das Tasks 1-4 do base-ui em 2026-11-15 (526 passaram).
- O runner guarda só o final da saída: o valor de PATH da asserção que falhou não foi capturado.
- Mudou entre os dois dias: mise reinstalado, `mise install --locked` e `mise run setup` refeitos, plenary reinstalado no SHA do CI (74b06c6c75e4eeb3108ec01852001636d85a932b). Sob `mise exec`, o PATH começa com `.luarocks/bin`, `fixtures/bin` e os diretórios de instalação do mise.
- `claude_stub_spec.lua` ordena primeiro em `tests/integration` (provavelmente o primeiro arquivo executado; inferido, não observado).

- Visto de novo (2026-11-16, gate da Task 9 do base-ui, test-runner): no runner completo, a asserção mostrou a primeira entrada do PATH como `/home/phrb/workspaces/claudinho.nvim/tests/bin`, enquanto o valor esperado (diretório do stub calculado a partir de `debug.getinfo(1, "S").source` em `tests/integration/claude_stub_spec.lua`) fica sob `/mnt/data/workspaces/claudinho.nvim`. Os dois caminhos são o mesmo checkout: `readlink -f /home/phrb/workspaces/claudinho.nvim` resolve para `/mnt/data/workspaces/claudinho.nvim`. Rodar o arquivo direto pelo caminho `/mnt/data` passa.
- Observação (2026-11-17, gate da Task 23 do base-ui, test-runner): o teste passou no runner completo de integração (Neovim 0.12.3). A falha é, portanto, intermitente ou dependente do caminho de execução; o entry segue Open.
- Visto de novo (2026-11-18, gate final da Task 21 do base-ui, test-runner): na primeira execução do gate falhou com "Passed in '/home/phrb/workspaces/claudinho.nvim/tests/bin', expected '/mnt/data/workspaces/claudinho.nvim/tests/bin'". A primeira entrada do PATH era o diretório do stub do mesmo repo por outro caminho (o repo também abre como /home/phrb/workspaces/claudinho.nvim), não um `claude` real. Na reexecução o mesmo arquivo passou. Sugere que o spec compara caminhos sem resolvê-los, ou que o PATH vaza de um runner anterior.

- Visto de novo (2026-11-20, feature status-interativo, Tasks 1 e 15, test-runner): `tests/integration/claude_stub_spec.lua:14` falha no Neovim 0.12.3 e 0.12.0 e no HEAD de base, com o repo acessado por `/home/phrb/workspaces/claudinho.nvim` (link para `/mnt/data/workspaces/claudinho.nvim`): esperado `/mnt/data/workspaces/claudinho.nvim/tests/bin`, recebido `/home/phrb/workspaces/claudinho.nvim/tests/bin`. Correção sugerida: comparar `vim.fn.resolve` dos dois lados.

## Steps to reproduce

1. `mise exec -- ./scripts/run_integration_tests_individually.sh` (Neovim 0.12.3).
2. Ver o resumo: 1 falha em `claude_stub_spec.lua` "is the first PATH entry".

## Expected behavior

O teste passa: a primeira entrada de `vim.env.PATH` é o diretório de `tests/bin`.

## Actual behavior

Falha no runner completo (3 de 3); passa isolado (4 de 4). Não é causado por mudança de feature; o gate de integração local fica vermelho. Status no CI desconhecido.

## Root cause

`tests/minimal_init.lua` montava `stub_dir` a partir do próprio caminho de origem. Carregado por VIMINIT e dofile, esse caminho vinha de `$PWD` em `scripts/run_integration_tests_individually.sh`, que mantém a grafia do link simbólico (`/home/phrb/...`). A guarda de PATH comparava strings, então o diretório do stub era prependido duas vezes, em duas grafias. Além disso, `tests/integration/claude_stub_spec.lua` comparava o próprio caminho sem resolvê-lo.

## Fix

Corrigido em 2026-11-21 (alterações ainda sem commit, sobre d40ef78). `tests/minimal_init.lua` e `claude_stub_spec.lua` resolvem o caminho com `vim.uv.fs_realpath` (`vim.fn.resolve` como fallback): o PATH tem uma única entrada e a asserção compara formas canônicas.

Arquivos alterados: `tests/minimal_init.lua`, `tests/integration/claude_stub_spec.lua`.

Teste de regressão: o próprio `tests/integration/claude_stub_spec.lua:14`, que agora passa pelas duas grafias, com caminho relativo ou absoluto.

Gate: integração no 0.12.3 com 707 ok e 0 falhas, a partir de `/mnt/data/workspaces/claudinho.nvim` e do link `/home/user/workspaces/claudinho.nvim`.
