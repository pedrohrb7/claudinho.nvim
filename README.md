English version: README.en.md

# Claudinho

Claudinho (`claudinho.nvim`) conecta o Neovim ao Claude Code por um servidor WebSocket local que fala o protocolo MCP das extensões oficiais de IDE da Anthropic. Escrito em Lua puro, sem dependências.

É um hard fork do [claudecode.nvim](https://github.com/coder/claudecode.nvim), a partir do commit [`d123707`](https://github.com/coder/claudecode.nvim/commit/d1237072eb7c55f97b2d3c44b7971546edad0238). O histórico do git recomeça aqui; a atribuição ao projeto original fica neste link e no `LICENSE`.

O Claude roda no terminal do Neovim, em uma janela única com abas: cada aba é uma sessão do `claude` com o próprio servidor e o próprio lock file. Tudo se faz com o comando `:Claudinho <subcomando>`.

## Requisitos

- Neovim >= 0.12
- A CLI `claude` ([Claude Code](https://docs.anthropic.com/en/docs/claude-code)) instalada e no `PATH`

## Instalação

Com o `vim.pack` do Neovim 0.12:

```lua
vim.pack.add({ "https://github.com/pedrohrb7/claudinho.nvim" })

require("claudinho").setup({})
```

O `setup()` não inicia nada: nenhum servidor nem lock file nasce até você abrir uma aba. Se o claudecode.nvim estiver instalado, os dois plugins rodam, mas o recomendado é removê-lo (veja [Vindo do claudecode.nvim](#vindo-do-claudecodenvim)).

Para conferir a instalação, rode `:checkhealth claudinho`.

## Uso rápido

1. `:Claudinho` abre a janela do Claude e cria a aba 1. Com a janela visível, o mesmo comando a esconde (é o `toggle`). Esconder nunca encerra a sessão.
2. `:Claudinho new` abre outra aba, `:Claudinho tab 2` vai para a aba 2 e `:Claudinho tab-close` encerra a aba ativa.
3. Em modo visual, `:Claudinho send` envia a seleção ao Claude. Em uma árvore de arquivos (netrw, nvim-tree, neo-tree, oil.nvim, mini.files), `:Claudinho tree-add` adiciona o arquivo sob o cursor. `:Claudinho add %` adiciona o buffer atual.
4. Quando o Claude propõe uma edição, o diff abre no Neovim. `:Claudinho diff-accept` aceita e `:Claudinho diff-deny` rejeita.

Nenhum atalho é criado por padrão. Há um preset opcional (veja [Atalhos](#atalhos)); para mapear só um, por exemplo o envio da seleção:

```lua
vim.keymap.set("x", "<leader>as", ":Claudinho send<cr>", { desc = "Send to Claude" })
```

Com lazy.nvim, o mesmo mapeamento fica em `keys`, com `mode = "x"`:

```lua
{ "<leader>as", ":Claudinho send<cr>", mode = "x", desc = "Send to Claude" }
```

## Comandos

`:Claudinho` sem subcomando é o mesmo que `:Claudinho toggle`. O comando completa os subcomandos, os números das abas (em `tab`, `tab-close` e `tab-restart`) e arquivos (em `add`). Um subcomando desconhecido mostra um erro com a lista dos válidos.

| Subcomando                     | O que faz                                                                                                                                                                                       |
| ------------------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `toggle`                       | Esconde a janela se ela está visível; senão a mostra. Sem abas, cria a aba 1                                                                                                                    |
| `open`                         | Mostra a janela e foca o terminal (já visível, só foca). Sem abas, cria a aba 1                                                                                                                 |
| `hide`                         | Esconde a janela. A sessão continua rodando                                                                                                                                                     |
| `focus`                        | Mostra e foca a janela; com ela em foco, esconde. Sem abas, cria a aba 1                                                                                                                        |
| `new [opções]`                 | Cria uma aba nova, com o menor número livre, na pasta atual do Neovim (`:pwd`). Com opções do `claude`, a aba abre com elas (veja [Abas com opções](#abas-com-opções-new-opções))               |
| `tab <n>`                      | Ativa a aba `n` e mostra a janela                                                                                                                                                               |
| `tab-next`, `tab-prev`         | Ativam a aba seguinte ou a anterior (dão a volta)                                                                                                                                               |
| `tab-close [n]`                | Encerra a aba `n`, ou a ativa sem número: rejeita os diffs dela, encerra o processo e remove o lock file. Não pede confirmação                                                                  |
| `tab-restart <n>`              | Reabre o Claude numa aba encerrada, com o mesmo número e na mesma pasta, retomando a conversa (`--resume`) quando ela é conhecida, e reaplicando as opções do `new`. Numa aba rodando, só avisa |
| `kill-all`                     | Encerra todas as abas, rejeita todos os diffs e fecha a janela. Não pede confirmação                                                                                                            |
| `send`                         | Envia a seleção visual (ou os arquivos selecionados na árvore) como @-mention para a aba ativa                                                                                                  |
| `add {arquivo} [início] [fim]` | Adiciona um arquivo (e, opcionalmente, um intervalo de linhas) ao contexto da aba ativa                                                                                                         |
| `tree-add`                     | Adiciona o arquivo (ou os arquivos selecionados) da árvore ao contexto                                                                                                                          |
| `send-text {texto}`            | Digita o texto no terminal da aba ativa e envia. `:Claudinho! send-text {texto}` ou `send-text! {texto}` só insere, sem enviar                                                                  |
| `diff-accept`, `diff-deny`     | Aceita ou rejeita o diff da janela atual                                                                                                                                                        |
| `close-all-diffs`              | Fecha os diffs que o próprio Claudinho abriu, de todas as abas; os pedidos que esperam a ativação de uma aba são rejeitados                                                                     |
| `select-model`                 | Escolhe um modelo (lista `models`). Com uma aba rodando, envia `/model <valor>` a ela, depois da [guarda](#a-guarda-das-teclas); sem abas, cria a aba 1 com `claude --model <valor>`            |
| `select-effort`                | Envia `/effort` à aba ativa, depois da [guarda](#a-guarda-das-teclas), mostra a janela, foca o terminal e deixa o seletor de esforço do Claude aberto. Sem abas, só avisa                       |
| `mode-next`                    | Envia Shift+Tab à aba ativa, depois da [guarda](#a-guarda-das-teclas): o Claude passa ao próximo modo de permissão. Não mostra nem foca a janela. Sem abas, só avisa                            |

`send`, `add` e `tree-add` sem nenhuma aba criam a aba 1 e entregam o @-mention quando ela conectar. Com a aba ativa encerrada, eles respondem `Claude <n> has exited; run :Claudinho tab-restart <n>` e não enviam nada. Os envios vão só para a aba ativa: as outras não recebem nada do editor.

### Abas com opções (`new [opções]`)

`:Claudinho new` sem nada depois abre a aba de sempre. Com opções do `claude`, a aba abre com elas, só nela:

```vim
:Claudinho new --model sonnet --effort medium --permission-mode plan
```

- **Formas aceitas.** O valor vem depois de um espaço ou de `=` (`--model sonnet`, `--model=sonnet`). Aspas, barra invertida e `~` no começo da palavra funcionam como no `terminal_cmd`: `--append-system-prompt "seja breve"`. Nenhum shell é usado. O nome curto (`-n`) só vale sozinho: `-nnome` e `-xy` são recusados. Um valor que começa com `-` só passa com `=` (`--model=-x`); depois de um espaço, a palavra é lida como outra opção e o valor é dado como ausente.
- **Opção repetida.** Numa opção de valor único, vale a última (`--model sonnet --model opus` abre com `opus`). `--permission-mode` e `--dangerously-skip-permissions` contam como a mesma opção. As que aceitam várias (como `--add-dir`) ficam todas.
- **Vence o `terminal_cmd`.** Uma opção do `new` vence a mesma opção do `terminal_cmd`, só naquela aba: o `terminal_cmd` não muda e as outras abas continuam como estão. As opções do `terminal_cmd` que o `new` não repete valem como sempre.
- **Validação.** O plugin lê o `<terminal_cmd> --help` uma vez por sessão do Neovim (no máximo 2 s) e confere os nomes, o valor ausente e as escolhas de cada opção. Uma opção desconhecida, uma palavra solta ou um valor fora das escolhas dá um erro (sempre visível), por exemplo `[Claudinho] new: unknown option '--foo'`, e nenhuma aba é criada.
- **Reservadas.** Estas são sempre recusadas, com o motivo na mensagem (`[Claudinho] new: --resume can't be used with new (...)`):

| Opções                                                                                            | Motivo                                                          |
| ------------------------------------------------------------------------------------------------- | --------------------------------------------------------------- |
| `--settings`                                                                                      | O plugin passa o arquivo de settings da própria aba             |
| `--ide`                                                                                           | A aba já se conecta ao servidor do próprio Neovim               |
| `-r`, `--resume`, `-c`, `--continue`, `--fork-session`, `--from-pr`, `--teleport`, `--session-id` | `new` sempre abre uma conversa nova; o `tab-restart` retoma uma |
| `-p`, `--print`                                                                                   | Responde e sai, sem abrir a TUI do Claude                       |
| `--bg`, `--background`, `--desktop`, `--cloud`, `--environment`, `--tmux`                         | A sessão rodaria fora do terminal da aba                        |
| `-h`, `--help`, `-v`, `--version`                                                                 | Imprimem e saem                                                 |
| `--bare`                                                                                          | O `claude` não conecta ao Neovim nesse modo                     |

- **Completion.** Depois de `new`, o `<Tab>` oferece `--model`, `--effort` e `--permission-mode` (os que ainda não estão na linha), depois as outras opções do `--help`, sem as reservadas. Depois de um desses três (ou de `--model=`, `--effort=`, `--permission-mode=`), oferece os valores: os `value` de `models` na config, os níveis de esforço e os modos de permissão do `--help`. Depois de outra opção que pede valor, não oferece nada. A primeira completion do comando já inicia a leitura do `--help` em segundo plano.
- **`--help` ilegível.** Sem o `--help` (programa que não é o Claude, erro ou mais de 2 s), a validação é reduzida: as reservadas continuam recusadas, uma palavra de um traço só com mais de 2 letras antes do `=` (`-cp`, `-r<id>`) é recusada como opção desconhecida, e `--model`, `--effort` e `--permission-mode` precisam de um valor. Nenhum valor é conferido (`--permission-mode foo` passa) e o resto vai como está: o `claude` decide. A completion oferece só esses três e os valores deles. Uma vez por sessão do Neovim, com `notify = true`, sai o aviso `[Claudinho] Could not read the options of '<cmd> --help' (<motivo>): :Claudinho new checks only the reserved options and that --model, --effort and --permission-mode have a value`. Com o programa ausente não há aviso: a partida mostra o erro de sempre.
- **Opção que só o `claude` recusa.** Se o `claude` sai antes de ficar pronto (por exemplo `:Claudinho new --autocompact 5`, que o plugin deixa passar e o `claude` recusa), a aba é desfeita, a aba que estava ativa antes volta a ser a ativa e sai o erro, sempre visível, com a mensagem dele: `[Claudinho] new: claude did not start: <mensagem>`. Se ele sai sem dizer nada, a mensagem é `exited with code <n>`. Sair num diálogo de confiança da pasta ou de `bypassPermissions` também conta. Não há tempo limite: uma aba que nunca dá sinal de pronto fica como está até o `claude` sair.
- **Avisos de modo.** Uma aba que abre em `bypassPermissions` (por `--permission-mode bypassPermissions` ou `--dangerously-skip-permissions`) ou em `dontAsk` mostra, sempre (mesmo com `notify = false`), `Claude <n> started in bypassPermissions mode: every tool runs without asking` ou `Claude <n> started in dontAsk mode: every tool that would ask is denied`. O aviso se repete a cada `tab-restart` dessa aba.
- **`tab-restart`.** Uma aba aberta com opções guarda essas opções (só em memória) e o `tab-restart` as reaplica, junto com o `--resume`, sem ler o `--help` de novo. Elas vencem o que foi trocado dentro da TUI: um modelo escolhido com `/model` ou um modo trocado com Shift+Tab voltam ao valor das opções. Se o `claude` sai antes de ficar pronto no `tab-restart`, a aba continua `[exited]`, com as opções guardadas, e sai `[Claudinho] tab-restart: claude did not start: ...`.
- **`--safe-mode`.** É aceito: a aba abre e conecta ao próprio servidor (o `/ide` mostra o Neovim), mas o `claude` desliga a statusline e os hooks, então o status fica parcial: sem modelo nem esforço, com o modo lido do rodapé da TUI, como com `disableAllHooks`.

As outras formas de abrir uma aba (`toggle`, `open`, `focus`, `select-model` sem abas, o `+` da barra e o preset) não passam opções.

## Abas, winbar e statusline

A janela do Claude mostra o terminal da aba ativa. Trocar de aba troca só o que a janela mostra: a aba que sai continua rodando, conectada ao próprio servidor.

A winbar da janela é a barra de abas, em todos os layouts: `<n> <título>` para cada aba, separadas por `│`, e um `+` no fim.

- O título é o que o Claude dá ao terminal, sem o símbolo de status do começo (`✳`, spinners). Título vazio ou genérico (`claude`, `Claude Code`, o comando configurado) vira `Claude <n>`. Passando de `window.tab_title_max` colunas, o título é cortado com `…`.
- Clicar com o botão esquerdo numa aba a ativa; clicar no `+` abre uma aba nova. Sem espaço para todas, a barra mostra a aba ativa, o `+` e as vizinhas que couberem, com `‹` e `›` para o que ficou de fora. O número e as marcas nunca são cortados.
- `● diff`: a aba tem um diff esperando ativação. Um diff pedido por uma aba em segundo plano não abre; ele abre, na ordem de chegada, quando você ativa a aba.
- `[exited]`: o processo da aba terminou. A aba continua na barra com a saída final visível, e nenhuma aba fecha sozinha. Use `:Claudinho tab-restart <n>` para reabri-la ou `:Claudinho tab-close <n>` para tirá-la.
- Grupos de destaque (só definem o padrão, então você pode sobrescrevê-los): `ClaudinhoTabActive` (liga a `TabLineSel`), `ClaudinhoTab` (`TabLine`), `ClaudinhoTabMark` (`WarningMsg`), `ClaudinhoTabExited` (`Comment`), `ClaudinhoTabNew` (`TabLine`) e `ClaudinhoTabFill` (`TabLineFill`).

A statusline da janela mostra o status da aba ativa, desenhado pelo Neovim: modelo com versão, esforço e modo, separados por `·` (por exemplo `Opus 5.5 · high · plan`), e, na ponta direita, o contexto da aba ativa (veja [Contexto](#contexto)) e os limites de uso da conta (veja [Limites de uso](#limites-de-uso)). Um item sem dado fica fora; sem nenhum dado, a statusline fica vazia. A TUI do Claude não repete o status. Os três itens da esquerda respondem a clique (veja [Cliques](#cliques-na-statusline)).

| Item    | De onde vem                                                                                                                                                                                                                                                                                                                                  |
| ------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Modelo  | Nome do modelo que o Claude informa; a versão, quando falta no nome, sai do id (`claude-opus-5-5` vira `Opus 5.5`)                                                                                                                                                                                                                           |
| Esforço | `effort.level` informado pelo Claude (`low`, `medium`, `high`, `xhigh`, `max`), como vem                                                                                                                                                                                                                                                     |
| Modo    | A linha de modo do rodapé da TUI da própria aba, lida a cada atualização da statusline e a cada hook (o hook traz o `permission_mode`): `default` e `manual` mostram `manual`; `plan`, `auto`, `accept edits` (`acceptEdits`), `don't ask` (`dontAsk`) e `bypass permissions` (`bypassPermissions`); outro valor ou rótulo aparece como veio |

### Cliques na statusline

O botão esquerdo nos três itens da esquerda age sobre a aba ativa; o direito e o do meio não fazem nada, e os itens de contexto e de uso não são clicáveis. Como a statusline só aparece quando o `laststatus` a mostra, o clique vale só então. Com `laststatus=3` e o foco na janela do Claude, o status ocupa só as colunas dessa janela: modelo, esforço e modo na borda esquerda dela, o uso na borda direita, e o resto da linha global fica em branco. Um clique na parte em branco não faz nada (e tira o modo terminal, como qualquer clique fora de uma região).

| Item    | O que o clique faz                                                                                                     |
| ------- | ---------------------------------------------------------------------------------------------------------------------- |
| Modelo  | Abre a escolha de modelo, o mesmo que `:Claudinho select-model`                                                        |
| Esforço | O mesmo que `:Claudinho select-effort`: envia `/effort`, foca o terminal e deixa o seletor do Claude aberto            |
| Modo    | O mesmo que `:Claudinho mode-next`: o Claude passa ao próximo modo; o status muda quando o Claude confirma o novo modo |

O clique tira o Neovim do modo terminal. O plugin devolve o modo depois da ação: sempre no clique no modo, e nos outros dois quando a ação não abriu a escolha nem enviou o `/effort` (por exemplo, quando a guarda recusou). Os três cliques passam pela [guarda](#a-guarda-das-teclas) e mostram a mesma resposta dos subcomandos.

### Contexto

Antes dos limites de uso, a ponta direita mostra o contexto da aba ativa, no formato `ctx 84k/200k (42%)`: os tokens usados, o tamanho da janela de contexto e a porcentagem usada. O plugin só mostra o que o Claude informa; ele não calcula nem confere nada. Os números vêm do JSON da statusline do Claude:

| Parte       | Campo do JSON                                                                          |
| ----------- | -------------------------------------------------------------------------------------- |
| Usado       | `context_window.total_input_tokens`                                                    |
| Máximo      | `context_window.context_window_size`                                                   |
| Porcentagem | `context_window.used_percentage`, arredondada ao inteiro mais próximo (meio para cima) |

Usado e máximo saem abreviados, sempre com o ponto como separador decimal, qualquer que seja o locale:

| Tokens             | Formato                                | Exemplos                                                   |
| ------------------ | -------------------------------------- | ---------------------------------------------------------- |
| Menos de 1.000     | O número inteiro                       | `0`, `532`, `999`                                          |
| De 1.000 a 999.499 | Milhares arredondados ao inteiro e `k` | `1000` vira `1k`, `84500` vira `85k`, `200000` vira `200k` |
| 999.500 ou mais    | Milhões com uma casa e `M`, sem `.0`   | `1000000` vira `1M`, `1050000` vira `1.1M`                 |

- **Antes da primeira resposta.** O Claude ainda não informa a porcentagem, então o item mostra só o tamanho da janela: `ctx 1M` ou `ctx 200k`. O mesmo vale logo depois de um `/compact`, até a próxima resposta. Quando a porcentagem chega, o formato é sempre o completo, inclusive `ctx 0/200k (0%)`. Com o Claude Code 2.1.335, as abas de Opus, Sonnet e Haiku 5.5 começam com janela de 1M, então uma aba nova mostra `ctx 1M`; `claude-sonnet-4-5` e `claude-haiku-4-5` informam 200k (`:Claudinho new --model claude-haiku-4-5`).
- **Por aba.** O contexto é da sessão, não da conta: cada aba guarda o seu, e trocar de aba troca o item. Os limites de uso continuam sendo um valor só para todas as abas. Uma aba encerrada ou reiniciada mantém o último contexto até o primeiro dado do processo novo; uma aba nova começa sem o item. O valor fica só em memória.
- **Cores.** Os mesmos grupos e limites dos [limites de uso](#limites-de-uso): do `80%` em diante, `ClaudinhoUsageWarn`; do `95%` em diante, `ClaudinhoUsageError`, sobre a porcentagem já arredondada e sobre o item inteiro (sem o separador). Quem sobrescreve os grupos muda também a cor do contexto. Sem porcentagem (`ctx 200k`), o item fica na cor normal.
- **Sem clique.** O item de contexto não é clicável.

### Limites de uso

Depois do contexto, na ponta direita da statusline, ficam os limites da conta, no formato `5h 23% (14:30) · 7d 41% (Mon 09:00)`: o uso da janela de 5 horas e da semanal, com a hora em que cada uma zera, no fuso do Neovim. O plugin só mostra o que o Claude informa; ele não calcula nada.

| Quando a janela zera               | Formato           | Exemplo       |
| ---------------------------------- | ----------------- | ------------- |
| Hoje                               | `HH:MM`           | `14:30`       |
| Em 1 a 6 dias (data de calendário) | `<Ddd> HH:MM`     | `Mon 09:00`   |
| Em 7 dias ou mais                  | `<Mmm> <D> HH:MM` | `Dec 3 09:00` |

Os nomes dos dias e dos meses saem sempre em inglês, qualquer que seja o locale. Uma janela sem hora válida aparece só com a porcentagem (`5h 23%`). Um item some até 1 s depois de a janela zerar, também depois de suspender o computador.

- **Cores.** Do `80%` em diante o item (só ele, não o separador) usa o grupo `ClaudinhoUsageWarn`; do `95%` em diante, `ClaudinhoUsageError`. O limite vale sobre a porcentagem já arredondada. Os grupos ligam a `DiagnosticWarn` e `DiagnosticError` e só definem o padrão, então você pode sobrescrevê-los, inclusive num `ColorScheme` próprio:

```lua
vim.api.nvim_create_autocmd("ColorScheme", {
  callback = function()
    vim.api.nvim_set_hl(0, "ClaudinhoUsageWarn", { fg = "#e0af68" })
    vim.api.nvim_set_hl(0, "ClaudinhoUsageError", { fg = "#f7768e", bold = true })
  end,
})
```

- **Janela estreita.** Se o status e o lado direito não cabem juntos, o lado direito encolhe nesta ordem, usando o primeiro passo que cabe: os limites de uso perdem as horas de reset, o contexto fica compacto (`ctx 42%`), sai o `7d`, sai o `5h`, sai o contexto. O item `ctx 200k`, sem porcentagem, já é curto e fica como está até o último passo. O lado esquerdo nunca é cortado por causa do lado direito. A conta usa a largura da janela do Claude, também com `laststatus=3`; com o padrão de 0.40, o status inteiro cabe a partir de cerca de 205 colunas de tela (cerca de 198 com uma janela de 1M); de cerca de 155 a 204, só as horas de reset saem.
- **Um valor para todas as abas.** O uso é da conta, não da aba: vale o dado mais recente, de qualquer aba, e ele fica só em memória. Valores fora do intervalo (porcentagem acima de 1000, hora de reset fora de uma faixa plausível) são ignorados; `spend_limit` não aparece.
- **Quem recebe.** O Claude só informa os limites a assinantes do claude.ai (Pro, Max e Ultra), e só depois do primeiro dado da conta na sessão. Sem isso, a ponta direita fica vazia. O `statusLine` dos seus settings continua rodando nas abas do plugin (veja [O `statusLine` do usuário](#o-statusline-do-usuário)); o uso de 5 horas e semanal vem do plugin.

### O `statusLine` do usuário

O `--settings` do plugin sobrepõe o `statusLine` dos seus settings, que então nunca rodaria nas abas. Por isso o relay de cada aba o executa depois de enviar os dados ao Neovim (com `statusline.chain_user = true`, o padrão):

- **De onde vem.** Resolvido uma vez a cada início de aba (e a cada `tab-restart`), a partir do primeiro destes arquivos que tiver a chave `statusLine`: `<pasta da aba>/.claude/settings.local.json`, `<pasta da aba>/.claude/settings.json`, depois `$CLAUDE_CONFIG_DIR/settings.json` (ou `~/.claude/settings.json`). Os settings gerenciados não são lidos: um `statusLine` gerenciado vence o do plugin e roda como sempre, sem o relay. Só vale `type: "command"`; outro tipo, ou um comando que já seja o do relay do plugin, não é encadeado.
- **Como roda.** Com `/bin/sh -c`, em segundo plano, com o mesmo JSON do Claude na entrada padrão e a saída descartada: a TUI do Claude continua mostrando a linha vazia do plugin, então o que o seu comando imprime não aparece nas abas. Roda uma vez por vez em cada aba: se a execução anterior ainda não terminou, a nova é pulada.
- **`refreshInterval`.** O `refreshInterval` do seu `statusLine` é copiado para o `statusLine` da aba, para o seu comando rodar no mesmo ritmo.
- **Mudou os settings?** Rode `:Claudinho tab-restart`; o `statusLine` não é relido com a aba em execução.
- **Desligar.** `statusline.chain_user = false` (veja a [configuração](#configuração)).

### A guarda das teclas

`select-effort`, `mode-next`, `select-model` e os cliques mandam teclas à TUI do Claude. Antes, o plugin lê a tela da aba (mesmo com a janela escondida) e só envia quando ela é a esperada. O que ele espera ver:

- O campo de prompt à vista: uma linha que começa com `❯` e um espaço inseparável, entre duas linhas de `─`. Um diálogo (permissão, aprovação de plano, confiança da pasta) ou um seletor (`/model`, `/effort`, `/config`) esconde esse campo, e a guarda recusa.
- Para `select-effort` e `select-model`, o prompt vazio ou com exatamente uma linha de texto, digitada ou sugestão cinza do Claude (a tela não diz a cor). Sempre que o prompt tem exatamente uma linha, vazia ou com texto, o plugin envia Ctrl-E e Ctrl-U no mesmo envio do `/effort` ou do `/model`; numa linha vazia isso não tem efeito, e o Ctrl-Y ainda devolve um texto apagado antes (a linha digitada inclusive), e o Claude mostra a dica. O `select-model` só apaga quando um modelo é escolhido, então cancelar não apaga nada. O `mode-next` (Shift+Tab) nunca apaga e aceita texto no prompt.
- Com o modo vim do prompt do Claude ligado (`editorMode: "vim"`), `select-effort` e `select-model` exigem o marcador `-- INSERT --` no rodapé do Claude. Sem ele (modo NORMAL, o instante logo após um Esc, ou o indicador do modo vim escondido) recusam com a resposta do vim. O `mode-next` não é afetado.

Quando recusa, nada é enviado e sai uma resposta (sempre visível, com `<n>` o número da aba):

| Situação                                                                  | Resposta                                                                     |
| ------------------------------------------------------------------------- | ---------------------------------------------------------------------------- |
| Diálogo ou seletor aberto, ou tela não reconhecida                        | `Claude <n>: finish the open prompt in Claude first`                         |
| Duas ou mais linhas (em branco ou não) ou marcador `[Image #N]` no prompt | `Claude <n>: clear the prompt first (only a single line is cleared for you)` |
| Modo vim do prompt fora do INSERT                                         | `Claude <n>: switch the Claude prompt to insert mode first`                  |

O `select-model` passa pela guarda antes de abrir a escolha e de novo ao escolher, na aba ativa naquele momento. Ele nunca abre uma segunda escolha enquanto a primeira está aberta. Sem abas, abre a escolha sem guarda e a escolha cria a aba 1 com `--model`.

Uma linha longa que quebra na tela conta como duas linhas e é recusada. O `terminal.prompt_suggestions = false` ainda desliga as sugestões, mas não é mais necessário para os cliques no esforço e no modelo. Veja a [configuração](#configuração).

A checagem e o envio acontecem no mesmo passo, sem nada entre eles, mas a TUI pode abrir um diálogo entre o último desenho dela e a chegada das teclas: essa janela de um redraw é um risco residual (veja [Limitações](#limitações)).

Para obter isso, cada aba inicia com `claude --settings <arquivo>`, um arquivo temporário gerado só para ela, com a statusline e três hooks (`SessionStart`, `UserPromptSubmit` e `Stop`) que repassam os dados ao Neovim. Os hooks só observam: nunca bloqueiam nada. Seus settings de usuário e de projeto continuam valendo, e os hooks do plugin se somam aos seus; só a `statusLine` é sobreposta (a sua continua rodando, veja [O `statusLine` do usuário](#o-statusline-do-usuário)). O plugin nunca escreve em `~/.claude/settings.json`, em `~/.claude.json` nem em `.claude/` do projeto, e apaga o arquivo da aba quando ela fecha.

Sair do Neovim equivale a `kill-all`, sem perguntas: os diffs pendentes são rejeitados, as abas encerram e os lock files saem.

## Layouts

`window.layout` define onde fica a janela do Claude. O padrão é `right`. O layout vem só da configuração: para trocar, mude a config e reinicie o Neovim.

| Layout   | Onde fica                                                                              | Tamanho (config, padrão)               |
| -------- | -------------------------------------------------------------------------------------- | -------------------------------------- |
| `right`  | Split vertical na borda direita, na altura toda, ao lado de todos os splits do editor  | Largura, `window.right.width` = 0.40   |
| `left`   | Split vertical na borda esquerda, na altura toda, ao lado de todos os splits do editor | Largura, `window.left.width` = 0.40    |
| `bottom` | Split horizontal na borda de baixo, na largura toda                                    | Altura, `window.bottom.height` = 0.30  |
| `float`  | Janela flutuante centralizada                                                          | `window.float.width` e `height` = 0.80 |
| `tab`    | Aba do Neovim própria, com a janela ocupando a aba inteira                             | -                                      |

- Todo tamanho é uma fração em (0, 1) da largura (ou da altura) do editor. Os tamanhos de `right` e de `left` são independentes: com o layout `left` só valem os de `window.left`, com o `right` só os de `window.right`. As duas tabelas são validadas qualquer que seja o layout em uso.
- `window.right.diff_width` e `window.left.diff_width` (padrão `nil`) são a largura da janela enquanto um diff está aberto. Com `nil`, vale a largura normal. Os dois só se aplicam ao layout do mesmo lado.
- O `left` é o espelho do `right`. Com um explorer de arquivos (nvim-tree, `:Lexplore`) também na borda esquerda, a janela do Claude continua sendo a coluna mais externa e as larguras de ambos são mantidas, e o diff abre na área do editor, não ao lado do explorer. O plugin não mexe na janela quando você a divide (`:split`, `:help`) ou a move à mão para a borda oposta (`<C-w>H` / `<C-w>L`), nos layouts `bottom`, `float` e `tab`, e em janelas flutuantes. Limites: se você trocar de aba antes da checagem, a janela só é corrigida na próxima janela nova daquela aba; uma segunda sidebar no mesmo lado é espremida pelo próprio Neovim antes de o plugin agir. Com `window.keep_outermost = false` o plugin nunca move a janela, o que serve a um gerenciador de layout como o edgy.nvim; um valor que não seja booleano gera erro e usa `true`. Um novo `setup()` vale a partir da próxima janela nova, sem reiniciar a aba.
- No `float`, a janela se esconde quando um diff abre, para não cobri-lo, e volta com `toggle`, `open` ou `focus`. A borda usa `'winborder'` quando ele não está vazio, senão `"rounded"`.
- Fechar a janela com os comandos do Neovim (`:q`, `<C-w>c`) é o mesmo que esconder. `:q` na última janela do editor fecha a janela do Claude antes e o Neovim sai.
- Um valor de layout inválido cai em `"right"`, com uma mensagem de erro que lista os válidos: `right, left, bottom, float, tab`.

## Configuração

Os valores abaixo são os defaults reais (`lua/claudinho/config.lua`). Você só precisa passar o que quer mudar.

```lua
require("claudinho").setup({
  port_range = { min = 10000, max = 65535 },
  terminal_cmd = nil,        -- comando do Claude; nil usa "claude"
  env = {},                  -- variáveis de ambiente extras do terminal (strings)
  log_level = "info",        -- "trace" | "debug" | "info" | "warn" | "error"
  track_selection = true,
  focus_after_send = false,  -- foca o terminal depois de um envio aceito
  visual_demotion_delay_ms = 50,
  connection_wait_delay = 600,   -- ms de espera após a conexão antes de enviar @-mentions na fila e a seleção
  connection_timeout = 10000,    -- ms para o Claude conectar antes de a fila falhar com erro

  window = {
    layout = "right",        -- "right" | "left" | "bottom" | "float" | "tab"
    right = {
      width = 0.40,          -- fração da largura do editor, em (0, 1)
      diff_width = nil,      -- nil ou fração em (0, 1): largura com um diff aberto
    },
    left = {
      width = 0.40,          -- como right.width, com o layout "left"
      diff_width = nil,      -- como right.diff_width, com o layout "left"
    },
    bottom = { height = 0.30 },
    float = { width = 0.80, height = 0.80 },
    tab_title_max = 24,      -- maior título na winbar, em colunas
    keep_outermost = true,   -- right/left: mantém a janela do Claude como a coluna mais externa; false nunca a move
  },

  keymaps = { preset = false },  -- true mapeia o preset (veja Atalhos)
  notify = false,                -- notificações informativas (erros e respostas aparecem sempre)

  diff_opts = {
    layout = "vertical",              -- "vertical" | "horizontal" | "unified"
    open_in_new_tab = false,
    keep_terminal_focus = false,      -- devolve o foco ao terminal quando o diff abre
    hide_terminal_in_new_tab = false, -- com open_in_new_tab, não mostra o terminal na nova aba
    on_new_file_reject = "keep_empty", -- "keep_empty" | "close_window"
    auto_resize_terminal = true,      -- false = você controla a largura via ClaudinhoDiffOpened/Closed
  },

  models = {
    { name = "Claude Opus (Latest)", value = "opus" },
    { name = "Claude Opus (Latest, 1M context)", value = "opus[1m]" },
    { name = "Claude Sonnet (Latest)", value = "sonnet" },
    { name = "Claude Sonnet (Latest, 1M context)", value = "sonnet[1m]" },
    { name = "Claude Haiku (Latest)", value = "haiku" },
    { name = "Default (account recommended)", value = "default" },
  },

  terminal = {
    auto_insert = true,        -- entra em modo terminal ao focar uma aba rodando
    fix_streamed_paste = "auto", -- true | false | "auto"
    prompt_suggestions = true,   -- false inicia as abas sem as sugestões de prompt do Claude
  },

  statusline = {
    chain_user = true,           -- false não roda o statusLine dos seus settings nas abas
  },
})
```

Notas:

- Os valores novos inválidos (`window.*`, `keymaps.preset`, `notify`) não quebram o `setup()`: o valor volta ao padrão e sai uma mensagem de erro que nomeia a chave, o valor recebido e o valor usado. As chaves antigas (`port_range`, `diff_opts`, `models` e outras) continuam levantando erro no `setup()` quando inválidas.
- O Claude sempre roda no terminal do Neovim, na janela de `window.layout`. Não há outros providers de terminal.
- Uma aba nova inicia sempre na pasta atual do Neovim (`:pwd`, a da janela atual). Nenhuma opção muda isso.
- `terminal_cmd` pode ter argumentos (`"claude --verbose"`); o primeiro termo precisa ser um executável, senão a aba não é criada e sai um erro.
- `terminal.auto_insert` e `terminal.fix_streamed_paste` são lidas como vierem, sem entrar nos defaults; `terminal.prompt_suggestions` é a única de `terminal` com padrão (`true`).
- `terminal.prompt_suggestions`: com `true`, o plugin não mexe nas sugestões de prompt do Claude (o exemplo cinza do início e as sugestões depois das respostas, como sempre; valem seus settings, o `/config` e `CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION`). Com `false`, as abas do plugin iniciam sem sugestões: o plugin põe `promptSuggestionEnabled = false` no arquivo de settings da aba e `CLAUDE_CODE_ENABLE_PROMPT_SUGGESTION=false` no ambiente dela, isso só tira o texto cinza do prompt; os cliques no esforço e no modelo não dependem dele (a [guarda](#a-guarda-das-teclas) apaga uma linha). Uma entrada de `config.env` com essa variável vence a opção, e um settings gerenciado que liga as sugestões vence o arquivo. Vale para abas novas e para `tab-restart`. Um valor que não é booleano volta a `true`, com uma mensagem de erro.
- `statusline.chain_user`: com `true`, o relay de cada aba roda o `statusLine` dos seus settings (veja [O `statusLine` do usuário](#o-statusline-do-usuário)); com `false`, ele não roda nas abas. Vale para abas novas e para `tab-restart`. Um valor que não é booleano volta a `true`, com uma mensagem de erro.
- `diff_opts.auto_resize_terminal` vale para os layouts `right` e `left`: o plugin redimensiona a janela do Claude durante o diff (usando `diff_width`, ou a largura normal) e a devolve ao fechar.
- Com `vim.g.claudinho_auto_setup = { ... }` definido antes dos arquivos `plugin/`, o Claudinho roda o `setup()` sozinho com essa tabela.

## Atalhos

Nenhum atalho é criado por padrão. Com `keymaps = { preset = true }`, o `setup()` mapeia os subcomandos com o prefixo `<leader>a`:

| Tecla                       | Modo | Comando                                          |
| --------------------------- | ---- | ------------------------------------------------ |
| `<leader>ac`                | n    | `:Claudinho toggle`                              |
| `<leader>af`                | n    | `:Claudinho focus`                               |
| `<leader>an`                | n    | `:Claudinho new`                                 |
| `<leader>al`, `<leader>ah`  | n    | `:Claudinho tab-next`, `:Claudinho tab-prev`     |
| `<leader>a1` a `<leader>a9` | n    | `:Claudinho tab 1` a `:Claudinho tab 9`          |
| `<leader>ax`                | n    | `:Claudinho tab-close`                           |
| `<leader>am`                | n    | `:Claudinho select-model`                        |
| `<leader>ae`                | n    | `:Claudinho select-effort`                       |
| `<leader>ap`                | n    | `:Claudinho mode-next`                           |
| `<leader>ab`                | n    | `:Claudinho add %` (o buffer atual)              |
| `<leader>as`                | x    | `:Claudinho send` (a seleção visual)             |
| `<leader>aa`, `<leader>ad`  | n    | `:Claudinho diff-accept`, `:Claudinho diff-deny` |

O preset nunca sobrescreve um mapeamento seu: uma tecla já mapeada fica de fora, com um aviso informativo (veja [Notificações](#notificações)).

## Notificações

O Claudinho separa três classes de mensagem:

- Erros (comando do Claude ausente, porta ou lock file que falha, subcomando ou argumento inválido, opção inválida do `new`, `claude did not start`, valor de config inválido) aparecem sempre.
- Respostas a um comando que não fez o pedido (`No Claude tabs open`, `Claude <n> is still running`, envio para uma aba encerrada) e os avisos de modo de uma aba aberta com opções (`bypassPermissions`, `dontAsk`) também aparecem sempre.
- Avisos informativos aparecem só com `notify = true`: um diff pendente numa aba em segundo plano (`Claude <n>: pending diff for <arquivo>`), `Claude <n> exited`, as chaves removidas, o claudecode.nvim instalado, as teclas do preset já mapeadas e o `--help` ilegível do `new`. Com `notify = false`, o estado continua visível: as marcas `● diff` e `[exited]` na barra de abas e o `:checkhealth claudinho`.

Os textos saem em inglês, como mensagens do plugin.

## Limitações

- O modo vem da linha de modo do rodapé da TUI. Um rótulo que o plugin não conhece aparece como veio. Se uma versão do Claude mudar o formato do rodapé, o status mantém o último modo e a guarda recusa as teclas (`finish the open prompt in Claude first`) até o plugin ser atualizado. Com o modo vim do prompt, o plugin só conhece o modo NORMAL pelo último dado da statusline: uma troca para NORMAL menos de 300 ms antes de uma tecla pode não ser vista pelo status, mas `select-effort` e `select-model` também exigem o marcador `-- INSERT --` na tela, então recusam nesse instante (o lado seguro).
- O Ctrl-Y devolve a linha apagada só se nada mais foi apagado depois dela.
- A guarda não elimina a corrida: a TUI pode abrir um diálogo entre o último desenho e a chegada das teclas, e então elas caem no diálogo. A janela é de um redraw.
- O contexto só muda quando o Claude roda a statusline (mensagem nova, fim de um `/compact`, troca de modo ou de modelo): ele fica parado durante uma tool longa e, depois de um `/clear`, até o próximo evento. Depois de um `/compact`, pode aparecer só o tamanho da janela (`ctx 200k`) até a próxima resposta. Abas sem a statusline do plugin (`disableAllHooks`, `--safe-mode`) não mostram contexto.
- O uso só muda quando uma aba do plugin recebe dados da conta, então o gasto feito fora do Claudinho aparece atrasado. Com contas diferentes em abas diferentes (`/login` numa delas), vale a última que chegou e os números alternam. O `spend_limit` de um gateway não aparece.
- O `select-model` depende de o seletor do `vim.ui.select` chamar `on_choice(nil)` ao cancelar (o padrão, telescope, fzf-lua, snacks, mini.pick e dressing chamam). Um seletor que não chame deixa a escolha de modelo travada até reiniciar o Neovim.
- Com a statusline do plugin, a TUI do Claude esconde dicas do rodapé, como `esc to interrupt`.
- O `statusLine` do usuário roda por trás: a saída dele é descartada, nada dele aparece na TUI, e só `type: "command"` é encadeado. Ele precisa de `/bin/sh`.
- O status fica vazio enquanto a pasta não tem a confiança aceita no Claude, e também com `disableAllHooks` ou `allowManagedHooksOnly` nos settings. As abas funcionam do mesmo jeito, só sem o status.
- Com `laststatus=3`, a statusline da janela do Claude só aparece quando ela está em foco, e ocupa só as colunas dela; com `laststatus=0`, nunca.
- Recarregar os módulos do plugin com abas abertas não é suportado: o estado em memória se perde e as abas antigas só fecham com o Neovim.
- Com buffers modificados, `:wqa` grava os arquivos e para uma vez com E948, com as abas e os diffs intactos; rode `:wqa` ou `:qa` de novo para sair. `:qa` com buffers modificados dá E37/E162 e mantém as abas; `:qa!` sai e encerra as abas.
- `:bwipeout` ou `:bdelete` do buffer da aba ativa, com outras abas abertas, mostra a próxima aba na janela do Claude (no tick seguinte, com o cursor na janela só se ele estava nela). Fechar a janela do Claude e apagar o buffer da aba ativa no mesmo comando ou mapeamento (`:close | bwipeout! #`, ou teclas que rodam no mesmo passo do laço) traz a janela de volta, porque nenhum evento do Neovim distingue isso de um `:bwipeout`. Uma janela fechada ou escondida num passo anterior continua fechada.
- O token de cada aba fica no ambiente do processo do Claude e dos filhos dele (`CLAUDINHO_TOKEN`), a mesma fronteira do lock file, que o seu usuário já lê.

## Conexão do CLI e o `/ide`

Cada aba tem o próprio lock file em `~/.claude/ide/`, com `ideName = "Neovim (Claudinho <n>)"`, e o processo dela já nasce conectado ao servidor da própria aba. Dentro de uma aba, o `/ide` lista só as abas do mesmo Neovim.

Um claude aberto fora do Neovim continua isolado: o plugin não muda a configuração dele nem mexe nos lock files que não criou.

- **Conexão automática.** Com `autoConnectIde` ligado nos settings do Claude, com `--ide` ou com `CLAUDE_CODE_AUTO_CONNECT_IDE=1`, um claude aberto fora do Neovim pode se conectar sozinho a uma aba, quando a pasta dela é a única, entre os lock files, que contém a pasta do claude externo. O plugin aceita esse comportamento e não tenta impedi-lo. Para evitá-lo, abra o claude externo com `CLAUDE_CODE_AUTO_CONNECT_IDE=0` ou mantenha o `autoConnectIde` desligado (o padrão do CLI). Sem essas opções, um claude externo só se conecta com um `/ide` explícito seu.
- **Sessão externa conectada.** Um claude externo conectado a uma aba, sozinho ou pelo `/ide`, passa a ser cliente dela: recebe a seleção quando a aba está ativa, os diffs seguem as regras da aba, e fechar a aba o desconecta sem encerrá-lo.
- **Dois Neovims.** Num claude aberto fora do Neovim, dois Neovims com abas de mesmo número aparecem no `/ide` com o mesmo nome, e o CLI mostra a pasta de cada um para distingui-los. Se os dois estão na mesma pasta, as linhas ficam iguais. Dentro de uma aba o caso não ocorre, pelo que está dito acima.

## Eventos

O Claudinho dispara autocmds `User`. Os dados chegam em `args.data`.

| Evento                  | Quando                                                                                                | `data`                                                                                                                                                             |
| ----------------------- | ----------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `ClaudinhoSendComplete` | Uma vez por arquivo, de forma síncrona, quando um envio é aceito com o Claude conectado (não na fila) | `file_path` (caminho absoluto; diretório termina em `/`), `start_line`, `end_line` (0-indexados, podem ser `nil`), `context`                                       |
| `ClaudinhoDiffOpened`   | Um diff abriu (sempre, mesmo com `auto_resize_terminal = false`)                                      | `tab_name`, `file_path`, `new_file_path`, `is_new_file`, `diff_window`, `target_window`, `terminal_window` (pode ser `nil`), `tab_number` (só em diff em nova aba) |
| `ClaudinhoDiffClosed`   | Um diff fechou                                                                                        | `tab_name`, `file_path`, `reason` (texto livre, não é enum estável)                                                                                                |

`context` de `ClaudinhoSendComplete` é uma etiqueta interna de log e pode mudar. Exemplo:

```lua
vim.api.nvim_create_autocmd("User", {
  pattern = "ClaudinhoSendComplete",
  callback = function(args)
    -- args.data.file_path, args.data.start_line, args.data.end_line
  end,
})
```

## Health check

`:checkhealth claudinho` confere a versão do Neovim, o `setup()`, a CLI `claude` e as abas: sem abas, uma linha informativa; por aba, a porta, o número de clientes e o lock file (com erro se o lock file sumiu), ou o código de saída de uma aba encerrada. Na CLI, uma linha com o resultado da leitura do `<terminal_cmd> --help` que o `new` usa: `Options for :Claudinho new: <n> read from '<cmd> --help'` (ok) ou `Could not read the options of '<cmd> --help': <motivo>` (aviso, com o conselho de que a validação fica reduzida; com o programa ausente, só o erro da CLI). Também mostra, como aviso, o claudecode.nvim instalado e cada chave removida que a sua config ainda tem (`Removed config key: <chave>`), mesmo com `notify = false`.

## Vindo do claudecode.nvim

### Os dois plugins rodam, mas o recomendado é remover o claudecode.nvim

O Claudinho não se desativa mais quando o claudecode.nvim está presente: os dois carregam e funcionam. Mas o Claudinho substitui o claudecode.nvim, e manter os dois só traz confusão. Remova o claudecode.nvim da sua configuração (e do `vim.pack` ou do gerenciador).

Com `notify = true`, o Claudinho avisa uma vez por sessão:

```
[Claudinho] claudecode.nvim is also installed. Both plugins run, but Claudinho replaces it: remove claudecode.nvim.
```

O `:checkhealth claudinho` sempre mostra o aviso. A detecção vale quando `vim.g.loaded_claudecode` está definida ou quando `lua/claudecode/init.lua` está no runtimepath.

Depois do recomeço do histórico do git, quem instalou uma versão anterior deve remover o plugin e instalá-lo de novo, em vez de atualizar.

### O que mudou

| Superfície                    | claudecode.nvim                                                          | Claudinho                                                                             |
| ----------------------------- | ------------------------------------------------------------------------ | ------------------------------------------------------------------------------------- |
| Módulo                        | `require("claudecode")`, `require("claudecode.<m>")`                     | `require("claudinho")`, `require("claudinho.<m>")`; o antigo não existe               |
| Loader                        | `plugin/claudecode.lua`, Neovim >= 0.8.0                                 | `plugin/claudinho.lua`, Neovim >= 0.12                                                |
| `vim.g`                       | `loaded_claudecode`, `claudecode_auto_setup`                             | `loaded_claudinho`, `claudinho_auto_setup`                                            |
| Comandos                      | `:ClaudeCode*` (17 comandos)                                             | `:Claudinho <subcomando>` (veja a tabela abaixo)                                      |
| Servidor                      | Um servidor por Neovim, iniciado no `setup()` (`auto_start`)             | Nenhum no `setup()`; um servidor por aba                                              |
| Lock file                     | `~/.claude/ide/<porta>.lock`, `ideName = "Neovim"`                       | Um por aba, `ideName = "Neovim (Claudinho <n>)"`                                      |
| Terminal                      | Providers `auto`, `native`, `snacks`, `external`, `none` e tabela        | Só o terminal do Neovim, em uma janela única com abas                                 |
| Lado e tamanho                | `terminal.split_side`, `terminal.split_width_percentage`                 | `window.layout` e os tamanhos em `window.*`                                           |
| Eventos `User`                | `ClaudeCodeSendComplete`, `ClaudeCodeDiffOpened`, `ClaudeCodeDiffClosed` | `ClaudinhoSendComplete`, `ClaudinhoDiffOpened`, `ClaudinhoDiffClosed` (mesmos `data`) |
| Highlights                    | `ClaudeCodeInlineDiff{Add,Delete,AddSign,DeleteSign}`                    | `ClaudinhoInlineDiff{...}`, mesmos defaults                                           |
| Filetype do terminal e health | `claudecode` / `:checkhealth claudecode`                                 | `claudinho` / `:checkhealth claudinho`                                                |
| Log e notificações            | `[ClaudeCode]`, `ClaudeCode ...`                                         | `[Claudinho]`, `Claudinho ...`                                                        |
| MCP `initialize`              | `serverInfo.name = "claudecode-neovim"`                                  | `"claudinho-nvim"`                                                                    |
| Header de auth, env do CLI    | `x-claude-code-ide-authorization`, `CLAUDE_CODE_SSE_PORT`                | Iguais                                                                                |

As variáveis de configuração `vim.g.claudecode_*` (por exemplo `claudecode_auto_setup`) são ignoradas, sem aviso. Use `vim.g.claudinho_*`.

### Comandos

| claudecode.nvim                           | Claudinho                                                               |
| ----------------------------------------- | ----------------------------------------------------------------------- |
| `:ClaudeCode [args]`                      | `:Claudinho toggle`                                                     |
| `:ClaudeCodeOpen`                         | `:Claudinho open`                                                       |
| `:ClaudeCodeFocus`                        | `:Claudinho focus`                                                      |
| `:ClaudeCodeClose`                        | `:Claudinho tab-close` (a aba ativa)                                    |
| `:ClaudeCodeSend`                         | `:Claudinho send`                                                       |
| `:ClaudeCodeTreeAdd`                      | `:Claudinho tree-add`                                                   |
| `:ClaudeCodeAdd {arquivo} [início] [fim]` | `:Claudinho add {arquivo} [início] [fim]`                               |
| `:ClaudeCodeSendText[!] {texto}`          | `:Claudinho send-text[!] {texto}`                                       |
| `:ClaudeCodeDiffAccept`                   | `:Claudinho diff-accept`                                                |
| `:ClaudeCodeDiffDeny`                     | `:Claudinho diff-deny`                                                  |
| `:ClaudeCodeCloseAllDiffs`                | `:Claudinho close-all-diffs`                                            |
| `:ClaudeCodeSelectModel`                  | `:Claudinho select-model`                                               |
| `:ClaudeCodeStart`, `Stop`, `Status`      | Sem substituto: o ciclo da sessão é o da aba (`new`, `tab-close`, ...)  |
| (não existia)                             | `new`, `hide`, `tab`, `tab-next`, `tab-prev`, `tab-restart`, `kill-all` |

Os `:ClaudeCode*` não existem mais. Também saíram os providers `snacks`, `external` e `none`, e o provider em forma de tabela.

### Opções removidas

O plugin ignora estas chaves e o resto da configuração funciona. O aviso nomeia a chave e o que a substitui, sai uma vez por chave e por sessão, e só aparece com `notify = true`; o `:checkhealth claudinho` sempre as lista.

| Chave                                                                                  | Use no lugar                                                                   |
| -------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------ |
| `diff_opts.vertical_split`                                                             | `diff_opts.layout`                                                             |
| `diff_opts.open_in_current_tab`                                                        | `diff_opts.open_in_new_tab` (o valor é o inverso)                              |
| `diff_opts.auto_close_on_accept`, `diff_opts.show_diff_stats`, `queue_timeout`         | Nada: já não tinham efeito                                                     |
| `terminal.provider` (qualquer valor, inclusive `"snacks"`)                             | Nada: o Claude roda sempre no terminal do Neovim, na janela de `window.layout` |
| `terminal.provider_opts`, `terminal.external_terminal_cmd`, `terminal.snacks_win_opts` | Nada: terminais externos não são mais suportados                               |
| `terminal.split_side`                                                                  | `window.layout`                                                                |
| `terminal.split_width_percentage`                                                      | `window.right.width` (ou `window.left.width`, veja abaixo)                     |
| `terminal.diff_split_width_percentage`                                                 | `window.right.diff_width` (ou `window.left.diff_width`)                        |
| `terminal.auto_close`                                                                  | Nada: nenhuma aba fecha sozinha; use `:Claudinho tab-close`                    |
| `terminal.show_native_term_exit_tip`                                                   | Nada                                                                           |
| `auto_start`, `terminal.auto_start`                                                    | Nada: o `setup()` não inicia nada; cada aba inicia o próprio servidor          |
| `terminal.cwd`, `terminal.git_repo_cwd`, `terminal.cwd_provider`                       | Nada: uma aba nova inicia na pasta atual do Neovim (`:pwd`)                    |
| `cwd`, `git_repo_cwd`, `cwd_provider` (no topo da config)                              | Nada: igual às três acima                                                      |

Quem precisava de uma pasta fixa para o Claude deve mudar a pasta do Neovim (`:cd`) antes de abrir a aba.

### Quem usava `terminal.split_side = "left"`

O padrão do claudecode.nvim era o lado direito; quem escolhia `"left"` tem agora o layout `left`. O aviso de `terminal.split_width_percentage` cita `window.right.*`, que é o caso comum: com o layout `left`, os tamanhos ficam em `window.left`.

```lua
-- antes
terminal = {
  split_side = "left",
  split_width_percentage = 0.30,
  diff_split_width_percentage = 0.45,
}

-- depois
window = {
  layout = "left",
  left = { width = 0.30, diff_width = 0.45 },
}
```
