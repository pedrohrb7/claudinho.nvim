# A `statusLine` do usuário nunca roda nas abas do plugin

- **Status:** Won't fix
- **Reported:** 2026-11-21
- **Severity:** medium
- **Environment:** local
- **Source:** user report
- **Related:** `bug.md` (relato do usuário, na raiz); o relay vem da base-ui (0.2.0), não é regressão de status-interativo. Correção prevista num patch próprio depois do 0.3.0, pelo fluxo fix-bug.

## Evidence

Reportado pelo usuário (2026-11-21, 16:09):

- `~/.cache/claude/rate-limits.json` tem mtime e `updated_at` 15:39:53.
- Duas sessões do claudinho (PIDs 26093 e 22690) continuaram respondendo depois disso.
- Ambas rodam com `--settings /tmp/nvim.<user>/.../claudinho-*.json`, cujo único `statusLine` é o relay.
- O conky do usuário lê esse cache e mostra limites com até cerca de 1 h de atraso. O lado do conky fica nos dotfiles do usuário e está fora de escopo.

Verificado no código pela sessão principal: `lua/claudinho/session_settings.lua` grava o `statusLine` do relay; `lua/claudinho/sources/relay.lua` só envia o JSON ao servidor da aba e sai. README.md (linhas 134 e 158) descreve a sobreposição como intencional ("só a `statusLine` é sobreposta").

## Steps to reproduce

Como o usuário observou:

1. Ter em `~/.claude/settings.json` uma `statusLine` com efeito colateral, por exemplo `sh "$HOME/dotfiles/.claude/statusline.sh"`, que grava `~/.cache/claude/rate-limits.json`.
2. Usar o Claude numa aba do claudinho.nvim por um tempo.
3. Comparar o mtime de `~/.cache/claude/rate-limits.json` com o horário atual.

## Expected behavior

A `statusLine` do usuário continua rodando (com o mesmo JSON no stdin) e seus efeitos colaterais, como caches e integrações, seguem atualizados.

## Actual behavior

Cada aba inicia `claude --settings <arquivo temporário>`, e o `--settings` tem precedência sobre a `statusLine` do usuário. O comando do usuário nunca roda; o cache só atualiza quando o Claude é usado num terminal comum.

Contorno: usar o Claude num terminal comum.

## Root cause

Cada aba inicia `claude --settings <arquivo temporário>` (`lua/claudinho/session_settings.lua`). O `statusLine` desse arquivo é o relay (`nvim --clean -l .../claudinho/sources/relay.lua statusline`). Como o `--settings` tem precedência, a `statusLine` de `~/.claude/settings.json` não roda. O relay só posta o JSON no servidor da aba e sai, sem encadear o comando original.

## Fix

Não será corrigido (decisão de 2026-11-21, veja "Decisão").

Correção que havia sido proposta (aceita pelo usuário antes da decisão, registrada como referência): o relay de statusline também encadeia a `statusLine` original do usuário.

1. Resolver o comando original no Neovim, na abertura da aba (não a cada chamada do relay), com a mesma precedência que o Claude usa sem `--settings`: managed settings, `.claude/settings.local.json`, `.claude/settings.json` no cwd da aba, e `~/.claude/settings.json` (ou `$CLAUDE_CONFIG_DIR/settings.json`). Passar o comando ao relay numa variável de ambiente por aba, como a porta e o token. Uma mudança no meio da sessão exige `tab-restart`.
2. O relay posta primeiro e depois inicia o comando do usuário destacado (`detached = true`), com o mesmo JSON no stdin e stdout/stderr descartados. Sai sem esperar. O filho destacado também sobrevive ao Claude cancelando o script em execução quando chega um novo POST. Um arquivo de lock por aba impede um segundo spawn enquanto o anterior roda, para que um comando travado não acumule processos.
3. Recursão: nunca encadear um comando que contenha `claudinho/sources/relay.lua`. Definir também `CLAUDINHO_CHAINED=1` para o filho, e o relay sai de imediato ao vê-lo.
4. O filho não herda `CLAUDINHO_PORT` nem `CLAUDINHO_TOKEN`.
5. Nova opção `statusline.chain_user`, padrão true, para desligar o encadeamento.
6. A saída continua descartada: a TUI do Claude não repete o status, como o README promete.
7. Sem `statusLine` do usuário, nada muda.
8. Docs: README pt/en (linhas 134 e 158), CHANGELOG e a descrição do relay em ARCHITECTURE e PROTOCOL.

## Decisão

- **2026-11-21 - Won't fix.** O usuário decidiu não corrigir.
- Motivo: o único consumidor dos efeitos colaterais da `statusLine` do usuário era a integração com o conky dele, que está sendo removida. O plugin não precisa da `statusLine` do usuário para funcionar, e o README.md já documenta que o plugin sobrepõe a `statusLine` nas abas do plugin.
- Reabertura: a entrada pode ser reaberta se surgir uma necessidade do plugin que dependa de a `statusLine` do usuário rodar. A correção proposta acima serve de ponto de partida.
