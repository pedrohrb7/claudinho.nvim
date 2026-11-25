# A `statusLine` do usuário nunca roda nas abas do plugin

- **Status:** Fixed (2026-11-22)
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

Corrigido em 2026-11-22. O relay de statusline agora encadeia a `statusLine` original do usuário.

- **Resolução:** novo `lua/claudinho/user_statusline.lua`, chamado na abertura da aba e no `tab-restart`. Procura em `<cwd>/.claude/settings.local.json`, `<cwd>/.claude/settings.json`, `$CLAUDE_CONFIG_DIR/settings.json` ou `~/.claude/settings.json`; o primeiro arquivo com `statusLine` vale. Só `type: "command"`. Managed settings não são lidos (um `statusLine` gerenciado tem precedência sobre o `--settings` e roda sozinho). O `refreshInterval` do usuário é copiado para a `statusLine` do relay (decisão do usuário, 2026-11-22).
- **`session.lua`:** `CLAUDINHO_CHAIN_CMD` no env da aba (vazio quando não há comando ou com `statusline.chain_user = false`) e `CLAUDINHO_CHAINED` limpo; fechar a aba remove o lock dela.
- **`sources/relay.lua`:** depois do POST, roda o comando com `/bin/sh -c`, destacado, com o mesmo JSON no stdin por um arquivo 0600, saída descartada, filho sem `CLAUDINHO_PORT`/`CLAUDINHO_TOKEN` e com `CLAUDINHO_CHAINED=1` (que só pula o encadeamento). Lock por aba com pid, criado de forma atômica, em `$XDG_RUNTIME_DIR` ou `<tmpdir>/claudinho-<uid>` (0700, conferido com lstat); o filho remove o próprio lock ao sair; uma execução que encontra a anterior ainda rodando é pulada.
- **`config.lua`:** opção `statusline.chain_user` (padrão `true`).
- **Arquivos:** `lua/claudinho/{user_statusline,sources/relay,session,session_settings,config,types}.lua`; docs README.md, README.en.md, CHANGELOG.md, ARCHITECTURE.md, PROTOCOL.md, CLAUDE.md.
- **Teste de regressão:** `tests/unit/sources/relay_spec.lua` (describe "chaining the user statusLine") e `tests/unit/session_spec.lua` (describe "the user statusLine chain"); mais `tests/unit/user_statusline_spec.lua` e casos de integração em `tests/integration/relay_spec.lua` (JSON exato no stdin, corpo de 300 KB, lock, aspas e `$`).
- **Revisão:** code-reviewer (ship); 6 achados minor corrigidos na mesma rodada (corrida do lock, vida do lock, pasta por usuário, CHAINED, CHAIN_CMD herdado, stdin truncado).
- **Reprodução antes:** numa aba do claudinho (Claude Code 2.1.330), 30 s de leitura de /proc: o relay de statusline rodou 5 vezes e o `statusline.sh` do usuário 0.
- **Verificação depois:** pendente do usuário, com a versão do repo carregada.

## Decisão

- **2026-11-21 - Won't fix.** O usuário decidiu não corrigir.
- Motivo: o único consumidor dos efeitos colaterais da `statusLine` do usuário era a integração com o conky dele, que está sendo removida. O plugin não precisa da `statusLine` do usuário para funcionar, e o README.md já documenta que o plugin sobrepõe a `statusLine` nas abas do plugin.
- Reabertura: a entrada pode ser reaberta se surgir uma necessidade do plugin que dependa de a `statusLine` do usuário rodar. A correção proposta acima serve de ponto de partida.
- **2026-11-22 - Reaberta.** O usuário decidiu reabrir e corrigir, com a correção proposta em `## Fix` (relay encadeia a `statusLine` original), depois do release 0.3.0. Correção pelo fluxo fix-bug.
- **2026-11-22 - Corrigida.** A correção entrou em 2026-11-22; veja `## Fix`.
