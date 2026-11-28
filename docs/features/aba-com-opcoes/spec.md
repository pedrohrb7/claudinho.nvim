# Aba com opções: `:Claudinho new` com as opções do `claude` - spec técnica

- **Date:** 2026-11-27
- **Status:** In progress
- **Plan:** [plan.md](plan.md)
- **Implementation log:** [log.md](log.md)
- **Addendum 2026-11-27:** decisões do usuário durante a implementação: na validação reduzida, o valor de `--permission-mode` não é conferido (só o valor ausente) e uma palavra de um traço com nome de mais de 2 caracteres é recusada como desconhecida; `strip` tira de uma opção `list` na forma `=` também as palavras seguintes; o texto do aviso de `--help` ilegível e do conselho do `:checkhealth` passa a dizer "that ... have a value"; `previous_active` guarda a sessão, não o número. Muda as seções 2.2, 3.1, 4, 7 e 8 e o Testing; nenhuma task reabre. Ver [Addendum](#addendum-2026-11-27-decisões-da-implementação).

## Summary

`:Claudinho new [opções]` abre uma aba com o `claude` iniciado com as opções dadas, conferidas antes contra o `claude --help` instalado. Tudo muda só no plugin Lua, sem servidor, protocolo ou settings novos:

- dois módulos novos: `claude_help.lua` (lê, interpreta e guarda o `claude --help`, uma vez por sessão do Neovim) e `new_args.lua` (funções puras: validação, deduplicação, remoção do `terminal_cmd`, modo inicial e candidatos da completion);
- `session.lua` guarda as opções de abertura e o `terminal_cmd` sem elas, monta o argv, acompanha a partida até o sinal de pronto e informa quando o `claude` sai antes;
- `sessions.lua` cria a aba com opções, mostra os avisos de `bypassPermissions` e `dontAsk`, e desfaz a aba que não inicia;
- `commands.lua` lê as opções do `new` e completa nomes e valores; `health.lua` mostra a leitura do `--help`;
- o stub de TUI dos testes aprende `--help`, grava o argv e sabe sair na partida.

Os textos finais das mensagens estão na seção 8.

## Background

Implementa o [plano](plan.md) (aprovado em 2026-11-27, ao pedir esta spec), regras 1 a 43. Decisões do usuário que esta spec só aplica: o `tab-restart` reaplica as opções da abertura mesmo depois de trocas na TUI (regra 32); `--effort` desconhecido é recusado (regra 13); sem prompt inicial nem palavra solta (regra 4); `bypassPermissions` e `dontAsk` abrem sem confirmação, com aviso (regras 25 a 29).

Código em que a feature se apoia:

| Fato                                                                                                                                                                                                                               | Onde                                        |
| ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------- |
| `session.start(session, extra_args)` monta `parse_command(base_cmd)` + `--settings <arquivo>` + extras e roda `jobstart(cmd, { term = true })` sem shell; tudo ou nada                                                             | `lua/claudinho/session.lua`                 |
| `session.restart` chama `start` com `{ "--resume=<id>" }` ou nada                                                                                                                                                                  | `lua/claudinho/session.lua`                 |
| `handle_exit` libera servidor, lock file e settings e chama `sessions.on_exit` (aba `[exited]`, aviso informativo `Claude <n> exited`)                                                                                             | `lua/claudinho/session.lua`, `sessions.lua` |
| O servidor de cada sessão tem `on_open` (handshake WebSocket) e `on_post` (statusline e hooks), ambos já agendados no loop principal                                                                                               | `session.start`                             |
| `sources/tui_screen.read(buf)` devolve `prompt = nil` quando a tela não mostra o campo de prompt (diálogos, seletores, tela vazia); a hipótese H1 do status-interativo foi confirmada com as telas de 2.1.329 (`trust_folder.txt`) | `lua/claudinho/sources/tui_screen.lua`      |
| `sessions.new(extra_args)` escolhe o menor número livre, inicia, registra, ativa e mostra a janela; `sessions.close(n)` passa a vez ao vizinho                                                                                     | `lua/claudinho/sessions.lua`                |
| `commands.lua` cria `:Claudinho` com `nargs = "*"`; `opts.args` traz a linha crua, com aspas; `utils.parse_command` separa palavras como o shell, sem glob nem variáveis                                                           | `lua/claudinho/commands.lua`, `utils.lua`   |
| `notify.reply` (WARN) e `notify.error` (ERROR) sempre aparecem; `notify.info` só com `notify = true`                                                                                                                               | `lua/claudinho/notify.lua`                  |
| O `tests/bin/claude` dos testes responde só `--version`; com qualquer outro argumento dorme 30 s                                                                                                                                   | `tests/bin/claude`                          |

### Fatos medidos (Claude Code 2.1.332, Neovim 0.12.3, 2026-11-27)

O `claude` instalado na escrita desta spec é o 2.1.332 (o plano mediu o 2.1.328). As partidas foram medidas com um script de rascunho (fora do repo) que carrega o plugin do repo num `nvim --headless --clean` com ambiente limpo (`env -i HOME PATH TERM LANG USER`, sem as variáveis `CLAUDE*`/`CLAUDINHO*` herdadas), troca `server.init.new` e `vim.fn.jobstart` por versões que registram, com o tempo desde o `sessions.new`, o handshake, cada POST, a saída crua do job e o estado do prompt lido por `tui_screen.read` a cada 50 ms; nenhuma tecla é enviada, salvo onde dito. A validação do `claude` foi medida com `claude <opções> --version </dev/null`.

| #   | Medição                                                                                                                                                                                                                                                                                                               | Consequência no design                                                                                   |
| --- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------- |
| M1  | `claude --help`: 313 linhas, 22.345 bytes, 66 entradas em `Options:`, quebra fixa em 80 colunas com ou sem TTY e com qualquer `COLUMNS`; 3 travessões (U+2014) em descrições                                                                                                                                          | Saída determinística, boa para fixture; a fixture troca o travessão por `-`, como as fixtures de tela    |
| M2  | `vim.system({ "claude", "--help" }):wait()` no Neovim: 110 a 132 ms (5 leituras)                                                                                                                                                                                                                                      | Leitura antecipada e assíncrona na primeira completion de `:Claudinho` (seção 2.3)                       |
| M3  | Formato das entradas: `  --model <model>`, `  -c, --continue`, `  --allowedTools, --allowed-tools <tools...>`, `  -r, --resume [value]`, `  --plugin-dir <path>` com `(default: [])`, flags longas com a descrição na linha seguinte (6 espaços)                                                                      | Regras de interpretação da seção 2.1                                                                     |
| M4  | Escolhas declaradas como `(choices: "acceptEdits", "auto", ...)`, às vezes com `default: "host"` ou `preset: "true"` no mesmo parêntese, e quebradas entre linhas; `--effort` lista os níveis só na descrição: `(low, medium, high, xhigh, max)`                                                                      | Escolhas genéricas para toda opção que declara `choices`; níveis de esforço lidos da descrição           |
| M5  | `--permission-mode foo`: sai 1 com `error: option '--permission-mode <mode>' argument 'foo' is invalid. Allowed choices are acceptEdits, auto, bypassPermissions, manual, dontAsk, plan.`; `Plan` também é recusado; `default` é aceito                                                                               | Comparação exata, sem ignorar maiúsculas; `default` entra como valor extra                               |
| M6  | `--effort foo`: só avisa (`Warning: Unknown --effort value 'foo' ... Valid values: low, medium, high, xhigh, max.`) e segue; `--effort ultracode` é aceito sem aviso; a [referência do CLI](https://code.claude.com/docs/en/cli-reference) lista `low`, `medium`, `high`, `xhigh`, `max` e `ultracode`                | Regra 12 confirmada no 2.1.332: níveis do `--help` + `ultracode`                                         |
| M7  | `--input-format foo` e `--prompt-suggestions maybe` saem 1 com a mesma frase de `Allowed choices`                                                                                                                                                                                                                     | O formato de erro do plugin é o do `claude`                                                              |
| M8  | `--model --version`: o `claude` lê `--version` como o nome do modelo; `--foo --version` e `--verbose=1 --version` mostram a versão e saem 0                                                                                                                                                                           | Não há modo "só validar" no `claude`: a validação é do plugin                                            |
| M9  | `--autocompact 5`: o `claude` sai 1 em 177 ms com `error: option '--autocompact <auto\|tokens>' argument '5' is invalid. It must be 'auto', or at least 100k (e.g. 500k, 200000, or 200 as shorthand)`                                                                                                                | O caso real de "só o `claude` recusa ao iniciar" do critério de sucesso: o `--help` não declara o mínimo |
| M10 | Partida normal na pasta do repo (confiável), com `--model sonnet --effort medium --permission-mode plan`: POST do hook `SessionStart` em 460 ms, prompt na tela em 704 ms (modo `plan`), POST da statusline em 825 ms, handshake em 1.210 ms                                                                          | Sinal de pronto: o primeiro dos três tipos de sinal (seção 3.3)                                          |
| M11 | Pasta sem confiança: com o diálogo de confiança na tela, nenhum POST, nenhum handshake e nenhum prompt em 8 s. Enter em `No, exit`: sai 1 cerca de 540 ms depois; a saída termina com `Claude Code didn't start because this folder isn't trusted.` / `Run claude again and choose Yes, or run it in another folder.` | Nenhum sinal antes do diálogo: recusar a confiança é uma saída antes de pronto (regra 18)                |
| M12 | `--permission-mode bypassPermissions` (o aceite nunca foi dado nesta máquina): o diálogo `WARNING: Claude Code running in Bypass Permissions mode` aparece; nenhum sinal em 8 s. Enter em `No, exit`: sai 1, sem texto depois da TUI                                                                                  | Idem; sem texto, o erro diz `exited with code 1`                                                         |
| M13 | `--bare`: prompt em 572 a 632 ms, POST da statusline; nenhum POST de hook e **nenhum handshake em 20 s**                                                                                                                                                                                                              | `--bare` é reservada (regra 6, decisão do usuário de 2026-11-27): a aba não conectaria ao Neovim         |
| M14 | `--safe-mode`: prompt em 717 ms, handshake em 1.129 ms; nenhum POST em 8 s (statusline e hooks desligados)                                                                                                                                                                                                            | O sinal de pronto não pode depender só de POST; status parcial, como o plano prevê                       |
| M15 | `jobstart(cmd, { term = true, on_stdout = f })`: `f` recebe os bytes crus, sem a quebra de linha do terminal (com `\r`); o buffer do terminal quebra as linhas na largura da janela                                                                                                                                   | A saída do erro vem do `on_stdout`, não do buffer                                                        |
| M16 | `nvim_buf_attach(buf, false, { on_lines })` num buffer criado antes do `jobstart` recebe as atualizações do terminal (3 eventos para 2 linhas)                                                                                                                                                                        | O sinal de tela é por evento, nunca por tempo                                                            |
| M17 | `claude --permission-mode foo --help`: sai 1 sem ajuda                                                                                                                                                                                                                                                                | Um `terminal_cmd` com opção inválida leva à validação reduzida (regra 15); a aba falharia de todo jeito  |

## Design

### 0. Módulos

| Arquivo                                        | Mudança                                                                                                                                             |
| ---------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------- |
| `lua/claudinho/claude_help.lua`                | Novo. `parse(text)`, `get(cmd)`, `prefetch(cmd)`, `status(cmd)`, `_reset()`                                                                         |
| `lua/claudinho/new_args.lua`                   | Novo, sem efeito colateral. `validate`, `strip`, `start_mode`, `mode_warning`, `complete`, `RESERVED`, `FALLBACK`, `EXTRA_VALUES`                   |
| `lua/claudinho/session.lua`                    | `new` com `open_args` e `base_argv`; `start` com `opts.origin`, o argv novo e a vigia da partida; `restart` passa a origem; `output_tail` exportada |
| `lua/claudinho/sessions.lua`                   | `new(extra_args, opts)`; avisos de modo; `on_start_failed`; `close(n, { prefer })`; `restart` com o aviso                                           |
| `lua/claudinho/commands.lua`                   | `handlers.new` com opções; completion do `new`; leitura antecipada na primeira completion                                                           |
| `lua/claudinho/health.lua`                     | Linha da leitura do `--help` em `check_cli`                                                                                                         |
| `lua/claudinho/types.lua`                      | `ClaudinhoCliOption`, `ClaudinhoCliHelp`, `ClaudinhoStartWatch`; campos novos de `ClaudinhoSession`                                                 |
| `tests/bin/claude`, `tests/bin/claude_tui.lua` | `--help` imprime a fixture; o stub de TUI grava o argv e sabe sair na partida ou numa tecla                                                         |
| `tests/fixtures/claude_help/`                  | `2.1.332.txt` (saída real, travessão trocado por `-`) e `not_claude.txt` (ajuda de outro programa)                                                  |

Nada muda em `server/`, `session_settings.lua`, `sources/relay.lua`, `sources/session_data.lua`, `ui/` e `init.lua` (`open_with_model` continua chamando `sessions.new(" --model ...")`).

### 1. Contrato do subcomando

| Entrada                            | Resultado                                                                                                                             | Erros (seção 8)                                                       |
| ---------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------- |
| `:Claudinho new`                   | Exatamente o de hoje: `sessions.new()`; o `--help` não é lido; a aba não tem opções de abertura (`open_args = nil`)                   | Os de hoje (`Could not start Claude <n>: ...`)                        |
| `:Claudinho new <opções>`          | Validação (seção 2.2); passou: aba nova com o comando da seção 3.1, aviso de modo quando vale (seção 4), vigia da partida (seção 3.3) | Validação: nada é criado. Partida: a aba some e o erro mostra a saída |
| `:Claudinho tab-restart <n>`       | Aba com opções: `--resume=<id>` + as opções de abertura, sem ler o `--help`, aviso de modo de novo, vigia com origem `tab-restart`    | Saída antes de pronto: aba `[exited]`, opções guardadas, erro         |
| `:Claudinho new <Tab>` e seguintes | Seção 6                                                                                                                               | Nenhum                                                                |

As opções vêm de `opts.args` sem a primeira palavra (`new`), separadas por `utils.parse_command` (aspas, barra invertida e `~` no começo da palavra, como o `terminal_cmd`; nenhum shell). `fargs` não serve: separa por espaço e não entende aspas. Uma linha só com espaços depois de `new` é `new` sem opções.

### 2. O `claude --help`

#### 2.1 Interpretação (`claude_help.parse(text)`)

Pura. Devolve `ClaudinhoCliHelp` ou `nil, reason`.

```lua
---@class ClaudinhoCliOption
---@field long string                 -- the last `--` name of the entry: "--allowed-tools", "--background", "--model"
---@field names string[]              -- every name of the entry, in help order: { "--allowedTools", "--allowed-tools" }
---@field value "none"|"required"|"optional"|"list"
---@field placeholder string|nil      -- "<model>", "[value]", "<tools...>"
---@field choices string[]|nil        -- from "(choices: ...)", in help order
---@field repeatable boolean          -- value "list", or "(default: [])" in the description
---@field levels string[]|nil         -- only --effort: the levels of its description

---@class ClaudinhoCliHelp
---@field options ClaudinhoCliOption[]               -- help order
---@field by_name table<string, ClaudinhoCliOption>  -- every name -> its entry
```

Regras, na ordem:

1. A seção começa na linha `Options:` e acaba na próxima linha que não começa com espaço (`Commands:`) ou no fim.
2. Uma entrada começa numa linha com exatamente dois espaços e `-` (`^  %-`). As linhas seguintes com três espaços ou mais são continuação (inclusive as que, mais recuadas, começam com `--`, como `--system-prompt[-file],` na descrição do `--bare`). Linha vazia termina a entrada.
3. Na linha de início, as flags vão até o primeiro trecho de dois espaços ou mais; o resto é o começo da descrição. Sem esse trecho, a linha inteira são flags e a descrição começa na linha seguinte.
4. Nas flags: os nomes são as palavras `-x` e `--nome` antes do primeiro `<` ou `[`, separadas por `, `; o placeholder é o resto (`<model>`, `[filter]`, `<directories...>`).
5. Tipo de valor: sem placeholder, `none`; `<...>` terminando em `...>` ou `[...]` terminando em `...]`, `list`; `<x>`, `required`; `[x]`, `optional`.
6. A descrição é a junção das linhas, cada uma sem espaços nas pontas, com um espaço entre elas.
7. `choices`: o trecho entre `(choices: ` e o `)` seguinte, separado por `, `; entram os itens entre aspas (`"plan"` vira `plan`), em ordem, até o primeiro item que não está entre aspas (`default: "host"`, `preset: "true"`).
8. `repeatable`: `value == "list"` ou a descrição tem `(default: [])`.
9. `levels`, só na entrada que tem o nome `--effort` e não tem `choices`: o último parêntese da descrição cujo conteúdo é uma lista `palavra, palavra, ...` (cada item `^[%w]+$`); sem ele, `nil`.
10. A saída é reconhecida quando a seção `Options:` existe, tem ao menos uma entrada e uma delas tem o nome `--settings` (o plugin depende dela). Caso contrário: `nil, "no Claude options in the output"`.

Sobre a fixture 2.1.332 (M1, M3, M4): 66 entradas; `--permission-mode` com 6 escolhas; `--effort` com `levels = { "low", "medium", "high", "xhigh", "max" }`; `--plugin-dir` e `--plugin-url` `required` e `repeatable`; `--allowed-tools` com os dois nomes; `--prompt-suggestions` `optional` com escolhas; `--tmux` `none` (a descrição cita `--tmux=classic`, mas a opção é reservada).

#### 2.2 Validação (`new_args.validate(words, help)`)

Pura. `words` é a lista de palavras do `new` (seção 1); `help` é `ClaudinhoCliHelp` ou `nil` (validação reduzida, regra 15). Devolve `args` (a lista de palavras que vai ao `claude`, depois da deduplicação) ou `nil, message` (o texto depois de `[Claudinho] new: `). A primeira falha encerra.

Percorre as palavras da esquerda para a direita:

| Palavra                                                                            | Tratamento                                                                                                                                                                                                                                             |
| ---------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Não começa com `-`, é `-` ou é `--`                                                | Palavra solta (regra 4): erro. Na validação reduzida, só na primeira posição; nas outras, passa (pode ser valor de uma opção desconhecida)                                                                                                             |
| `--nome=valor`                                                                     | Nome é o que vem antes do primeiro `=`; valor é o resto                                                                                                                                                                                                |
| `-x` (duas letras)                                                                 | Nome curto. `-xvalor`, `-xy` e `-x=valor` não são formas aceitas: erro de opção desconhecida com a palavra inteira (trade-off, seção "Trade-offs")                                                                                                     |
| Nome em `RESERVED`, ou nome de uma entrada do `help` que tem um nome em `RESERVED` | Reservada (regra 6): erro com o nome como digitado e o motivo. Conferida antes de "desconhecida", com e sem `help`                                                                                                                                     |
| Nome fora do `help.by_name`                                                        | Desconhecida: erro com a palavra como digitada. Sem `help`: passa, e só `--model`, `--effort` e `--permission-mode` seguem as linhas abaixo, com o tipo `required` de `FALLBACK`                                                                       |
| `value = "none"`                                                                   | Com `=`: erro "takes no value". Senão, só a palavra                                                                                                                                                                                                    |
| `value = "required"`                                                               | Valor depois de `=`, ou a palavra seguinte. Sem palavra seguinte, `=` vazio, ou palavra seguinte que começa com `-` e tem mais de um caractere: erro "argument missing" (um valor que começa com `-` vai com `=`: `--append-system-prompt=-x`)         |
| `value = "optional"`                                                               | Valor depois de `=` (vazio: erro "argument missing"), ou a palavra seguinte quando ela não começa com `-`; senão, sem valor                                                                                                                            |
| `value = "list"`                                                                   | O valor depois de `=`, se houver, e as palavras seguintes até a primeira que começa com `-`. Nenhum valor: erro "argument missing"                                                                                                                     |
| Valor de uma opção com `choices`                                                   | Precisa estar em `choices` mais `EXTRA_VALUES[long]`, comparado byte a byte. Senão, erro "is invalid. Allowed choices are" com as `choices` do `help`, sem os extras (como o `claude` mostra)                                                          |
| Valor de `--effort`                                                                | Precisa estar em `levels` mais `EXTRA_VALUES["--effort"]`; a mensagem lista `levels` e os extras (`low, medium, high, xhigh, max, ultracode`). Sem `levels` no `help`, ou na validação reduzida, o valor não é conferido (o `claude` decide, regra 15) |
| Valor de `--model` e das outras opções                                             | Não é conferido (regra 14)                                                                                                                                                                                                                             |

Constantes:

```lua
-- names -> reason (rule 6); short and long names, as the plan lists them
M.RESERVED = {
  ["--settings"] = "the plugin passes the session's own settings file",
  ["--ide"] = "the tab already connects to its own Neovim server",
  ["-r"] = RESUME, ["--resume"] = RESUME, ["-c"] = RESUME, ["--continue"] = RESUME,
  ["--fork-session"] = RESUME, ["--from-pr"] = RESUME, ["--teleport"] = RESUME, ["--session-id"] = RESUME,
  ["-p"] = "it answers and exits without opening the Claude TUI", ["--print"] = "...",
  ["--bg"] = OUTSIDE, ["--background"] = OUTSIDE, ["--desktop"] = OUTSIDE, ["--cloud"] = OUTSIDE,
  ["--environment"] = OUTSIDE, ["--tmux"] = OUTSIDE,
  ["-h"] = "it prints and exits", ["--help"] = "...", ["-v"] = "...", ["--version"] = "...",
  ["--bare"] = "Claude does not connect to Neovim in bare mode", -- M13; user decision 2026-11-27
}
-- RESUME  = "new always starts a new conversation; tab-restart resumes one"
-- OUTSIDE = "the session would run outside the tab's terminal"

-- rule 12: accepted beyond what --help lists (measured M5, M6); never offered by the completion except ultracode
M.EXTRA_VALUES = { ["--permission-mode"] = { "default" }, ["--effort"] = { "ultracode" } }

-- rules 15 and 42: without --help; values of Claude Code 2.1.328, the same in 2.1.332
M.FALLBACK = {
  { long = "--model", placeholder = "<model>" },
  { long = "--effort", placeholder = "<level>", values = { "low", "medium", "high", "xhigh", "max", "ultracode" } },
  { long = "--permission-mode", placeholder = "<mode>",
    values = { "acceptEdits", "auto", "bypassPermissions", "manual", "dontAsk", "plan" } },
}
```

Na mensagem "argument missing" e nas de escolhas, a opção aparece como `<long> <placeholder>` (`'--model <model>'`, `'--name <name>'` para `-n`), como no `claude` (M5).

**Deduplicação** (regra 5, último item da lista do `new`): depois da validação, cada ocorrência é um item `{ key, words }`. A `key` é o `long` da entrada; `--permission-mode` e `--dangerously-skip-permissions` têm a mesma `key` (`"mode"`). Para uma `key` de opção `required` ou `optional` não `repeatable`, ou `"mode"`, fica só a última ocorrência, na posição dela; as outras ocorrências (lista, repetível, sem valor) ficam todas. `args` é a junção das palavras dos itens que ficaram, na ordem digitada; cada ocorrência mantém a forma digitada (`--model=sonnet` continua uma palavra). Sem `help`, só `--model`, `--effort`, `--permission-mode` e `--dangerously-skip-permissions` são deduplicadas; as desconhecidas vão como estão.

#### 2.3 Leitura e cache (`claude_help.get`, `prefetch`, `status`)

- A chave do cache é o `terminal_cmd` da config (ou `claude`), como string. Cada chave é lida uma vez por sessão do Neovim (regra 10), com sucesso ou falha; um `setup` com outro `terminal_cmd` gera outra leitura. `_reset()` limpa o cache (testes).
- A leitura roda `vim.system(argv ++ { "--help" }, { text = true, timeout = M.TIMEOUT_MS })`, com `argv = utils.parse_command(cmd)` inteiro (o mesmo comando do `terminal_cmd`, regra 10, para que wrappers como `mise exec -- claude` funcionem). Sem shell, sem `cwd` nem `env` próprios. `M.TIMEOUT_MS = 2000`.
- `prefetch(cmd)` inicia a leitura assíncrona, se a chave ainda não tem leitura nem leitura em curso. `get(cmd)` devolve o resultado; com a leitura em curso, espera por ela (`:wait()`); sem leitura, lê e espera. O resultado entra no cache no callback, no loop principal.
- Falhas (o `reason` vai para o aviso e para o `:checkhealth`): `'<x>' is not executable` (sem `vim.system`), `exited with code <n>`, `timed out after 2000 ms`, `no Claude options in the output`.
- `status(cmd)`: `{ state = "unread" }`, `{ state = "reading" }`, `{ state = "ok", count = <entradas> }` ou `{ state = "failed", reason = <texto> }`.
- Quando a leitura falha por outro motivo que não o programa ausente, `commands.lua` mostra uma vez o aviso informativo da seção 8 (`notify.info(..., { once = true })`, só com `notify = true`, regra 15). Com o programa ausente, nenhum aviso: a partida mostra o erro de hoje.

Leitura antecipada (mitigação do plano para a pausa no primeiro `<Tab>`, M2): a primeira chamada de `commands.complete`, em qualquer posição, chama `prefetch` com o `terminal_cmd` atual. Quem digita `:Claudinho n<Tab>` ou `:Claudinho <Tab>` já tem o `--help` quando chega às opções; quem digita `:Claudinho new --model x` direto espera uma vez os ~120 ms. Fora isso, a leitura acontece só quando precisa (regra 10): completion depois de `new`, `new` com opções ou `:checkhealth`.

### 3. A aba com opções (`session.lua`)

#### 3.1 Dados e argv

Campos novos em `ClaudinhoSession`:

| Campo             | Tipo                       | Vida                                                                                                                                     |
| ----------------- | -------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------- |
| `open_args`       | `string[]\|nil`            | As opções de abertura (regra 30), a saída de `validate`. `nil` numa aba aberta sem opções (e na do `select-model`, regra 35). Só memória |
| `base_argv`       | `string[]\|nil`            | `new_args.strip(parse_command(base_cmd), open_args, help)`, calculado uma vez em `session.new`. `nil` sem opções                         |
| `previous_active` | `integer\|nil`             | A aba ativa antes do `new` (regra 18)                                                                                                    |
| `watch`           | `ClaudinhoStartWatch\|nil` | Existe só entre o `jobstart` de uma partida com `open_args ~= nil` e o sinal de pronto (ou a saída)                                      |

```lua
---@class ClaudinhoStartWatch
---@field origin "new"|"tab-restart"
---@field output string[]   -- raw chunks of on_stdout, at most WATCH_BYTES in total (oldest dropped)
---@field bytes integer
---@field started_at integer -- vim.uv.now(), for the debug log
```

`session.new(number, config, opts)` aceita `opts.open_args` e `opts.help`. `session.start(session, extra_args, opts)` monta:

```
(base_argv or parse_command(base_cmd)) ++ { "--settings", <arquivo> } ++ extra_args ++ (open_args or {})
```

A conferência de executável usa o primeiro elemento desse argv. `restart` passa `{ "--resume=<id>" }` (ou nada) e `{ origin = "tab-restart" }`; o comando fica `terminal_cmd sem as opções de abertura, --settings, --resume, opções de abertura` (regra 31). O `restart` não lê o `--help` nem revalida (regra 33): `base_argv` e `open_args` já estão na sessão.

**`new_args.strip(argv, args, help)`** (regra 5): os nomes a tirar são todos os nomes (`names`) de cada opção presente em `args` e, se a `key` `"mode"` estiver em `args`, `--permission-mode` e `--dangerously-skip-permissions`. Sem `help`, só os quatro nomes de `FALLBACK` mais `--dangerously-skip-permissions`, e só se estiverem em `args`. `argv[1]` (o programa) sempre fica; da posição 2 em diante, uma palavra cujo nome (antes do `=`) está no conjunto sai junto com os valores que o `claude` leria: com `=`, só ela; senão, `required` leva a palavra seguinte (qualquer que seja, como o `claude` faz, M8), `optional` leva a seguinte se ela não começa com `-`, `list` leva as seguintes até a primeira que começa com `-`, `none` nenhuma. O resto fica na ordem. A função não muda `argv` (devolve uma lista nova) e serve, na feature seguinte, para tirar uma camada de outra (perfil de `terminal_cmd`, digitadas de perfil).

Exemplos (o `--settings` e o caminho omitidos):

| `terminal_cmd`                          | `new`                               | Comando da aba                                 |
| --------------------------------------- | ----------------------------------- | ---------------------------------------------- |
| `claude --model opus`                   | `--model sonnet`                    | `claude ... --model sonnet`                    |
| `claude --model=opus --verbose`         | `--model sonnet`                    | `claude --verbose ... --model sonnet`          |
| `claude --dangerously-skip-permissions` | `--permission-mode plan`            | `claude ... --permission-mode plan`            |
| `claude --add-dir ../a --model opus`    | `--add-dir ../b`                    | `claude --model opus ... --add-dir ../b`       |
| `claude --allowedTools Read`            | `--allowed-tools Edit`              | `claude ... --allowed-tools Edit`              |
| `claude`                                | `--model sonnet --model opus`       | `claude ... --model opus`                      |
| `claude`                                | `--add-dir a --add-dir b --verbose` | `claude ... --add-dir a --add-dir b --verbose` |
| `claude --model opus` (aba sem opções)  | (nenhuma)                           | `claude --model opus ...` (como hoje)          |

#### 3.2 Saída antes de pronto

`start`, quando `session.open_args ~= nil`, cria `session.watch` antes do `jobstart` e acrescenta ao `job_opts`:

- `on_stdout`: se `session.watch` é a vigia desta partida, guarda o pedaço (`table.concat(data, "\n")`) e corta do começo até `WATCH_BYTES = 8192` bytes no total; senão, retorna sem fazer nada. O callback fica no job a vida toda, mas depois de pronto só compara uma referência.
- `nvim_buf_attach(buf, false, { on_lines = ... })`, feito no buffer novo antes do `jobstart` (M16): cada evento, enquanto a vigia existir, agenda uma única leitura (`vim.schedule`, com um sinalizador para não empilhar) de `tui_screen.read(buf)`; `screen.prompt ~= nil` é o sinal de tela. O `on_lines` devolve `true` (desliga) quando a vigia acabou ou o buffer não é mais o da sessão.

Uma partida sem `open_args` não cria vigia, não tem `on_stdout` nem `nvim_buf_attach`: é a de hoje (regra 19).

`handle_exit`, depois de liberar servidor, lock file e settings como hoje: com `session.watch`, a vigia sai da sessão e `report("on_start_failed", session, { origin, code, tail = M.output_tail(table.concat(watch.output)) })` substitui o `report("on_exit", session)`. `session.closing` continua saindo antes (fechar a aba durante a partida não gera erro; `kill-all` e a saída do Neovim também não).

**`session.output_tail(raw)`** (pura): o texto que o `claude` escreveu por último, sem a TUI.

1. Fica o que vem depois da última sequência CSI que move o cursor ou apaga (`ESC [` + parâmetros `[%d;?]*` + final `A B C D E F G H J K S T d f`); sem nenhuma, o texto todo. O final `r` (região de rolagem) não conta: o `claude` o manda depois do texto, ao restaurar o terminal (M11).
2. Saem as sequências OSC (`ESC ]` até BEL ou `ESC \`), DCS, APC, PM e SOS (até `ESC \`), os outros CSI e as outras sequências `ESC`, e os caracteres de controle exceto `\n`; `\r\n` vira `\n`, e um `\r` sozinho recomeça a linha.
3. As linhas sem espaços nas pontas, sem as vazias; ficam as 3 últimas, unidas por um espaço. Mais de 300 caracteres: os 300 últimos, com `...` na frente. Vazio: `nil`.

Medido: M9 dá a mensagem inteira do `--autocompact`; M11 dá as duas linhas da confiança; M12 dá `nil`.

#### 3.3 Sinal de pronto

A vigia acaba (`session.watch = nil`, log de debug `Claude <n> ready (<sinal>) after <ms> ms`) no primeiro destes, sempre da partida atual:

| Sinal     | Onde                                                                                           | Medido                                            |
| --------- | ---------------------------------------------------------------------------------------------- | ------------------------------------------------- |
| `post`    | Callback agendado do `on_post`, antes de `apply_post`, para qualquer POST (statusline ou hook) | 460 ms (hook `SessionStart`), 825 ms (statusline) |
| `screen`  | Leitura agendada pelo `on_lines` com `prompt ~= nil`                                           | 572 a 717 ms                                      |
| `connect` | Callback agendado do `on_open` (handshake WebSocket)                                           | 1.129 a 1.210 ms                                  |

Os três só acontecem depois dos diálogos de confiança e de `bypassPermissions` (M11, M12): o `claude` que sai num desses diálogos sai antes de pronto (regra 18). Cobrem `--safe-mode` (tela e handshake, M14) e uma pasta com `disableAllHooks` (tela e handshake). Nenhum tempo limite: uma aba que nunca dá sinal fica em vigia até sair, e a pior consequência é ela sumir em vez de ficar `[exited]` (o risco que o plano aceita para o sinal).

### 4. Registro, avisos e desfazer (`sessions.lua`)

**`M.new(extra_args, opts)`**: `opts.open_args` e `opts.help` vão para `session.new`; `s.previous_active = M.state.active` antes de ativar. O resto é o de hoje (menor número livre, `getcwd()`, ativa, janela com foco, regra 8). Depois de a aba existir e a janela aparecer, `new_args.mode_warning(n, open_args)` devolve o aviso (ou `nil`) e ele sai por `notify.reply` (WARN, sempre, regra 27). Uma falha síncrona do `start` (porta, lock file, executável) continua o erro de hoje, sem aviso.

**`new_args.start_mode(args)`**: a última ocorrência da `key` `"mode"` em `args`: `--dangerously-skip-permissions` dá `bypassPermissions`; `--permission-mode X` ou `--permission-mode=X` dá `X`. Não precisa do `help` (os nomes são fixos), então vale no restart. `--allow-dangerously-skip-permissions` não conta (regra 28). `mode_warning(n, args)` devolve o texto da seção 8 para `bypassPermissions` e `dontAsk`, `nil` para o resto. Só `open_args` entra: o `terminal_cmd`, o `defaultMode` e o Shift+Tab nunca geram aviso (regra 28).

**`M.restart(n)`**: depois de `session.restart` dar certo, o mesmo aviso, de novo (regra 27); depois, a resposta de hoje sem `session_id` (`no session to resume, started a new one`).

**`M.on_start_failed(s, failure)`**: só para uma aba registrada (`owns`). Texto: `[Claudinho] <origin>: claude did not start: <tail>`, ou `exited with code <code>` sem `tail`.

- `origin == "new"` (regra 18): `M.close(s.number, { prefer = s.previous_active })`, depois `notify.error`. A aba some por completo: número livre, sem buffer; servidor, lock file e settings já saíram no `handle_exit`.
- `origin == "tab-restart"` (regra 34): o que o `on_exit` faz hoje (tira o servidor do `by_server`, redesenha), mas com `notify.error` no lugar do aviso informativo `Claude <n> exited`. A aba fica `[exited]`, com `open_args`, `base_argv` e o buffer com a saída.

**`M.close(n, opts)`** ganha `opts.prefer`: quando é um número de aba que existe e não é `n`, ele é a aba que assume, no lugar do vizinho; senão, a regra de hoje (o maior seguinte, senão o menor anterior; sem abas, a janela fecha). Se o usuário ativou outra aba durante a partida, a aba que falha não é a ativa e só sai da barra.

Ordem das mensagens numa aba que falha: o aviso de modo sai no `new` (síncrono), o erro sai no `handle_exit` (agendado): o erro vem depois do aviso (regra 27).

### 5. O subcomando (`commands.lua`)

```lua
function handlers.new(opts)
  local rest = (opts.args or ""):match("^%s*%S+%s*(.-)%s*$") or ""
  if rest == "" then
    sessions().new()                       -- rule 1: exactly today's new
    return
  end
  local words = utils.parse_command(rest)
  local cmd = terminal_cmd()               -- config.current().terminal_cmd or "claude"
  local help, reason = claude_help.get(cmd)
  if not help then warn_unreadable(cmd, reason) end   -- notify.info once; not for a missing program
  local args, err = new_args.validate(words, help)
  if not args then
    notify.error("[Claudinho] new: " .. err)          -- rule 16: always shown
    return
  end
  sessions().new(nil, { open_args = args, help = help })
end
```

`toggle`, `open`, `focus`, `select-model`, o `+` da barra, o preset e os envios continuam chamando `sessions.new()` ou `sessions.new(" --model ...")`, sem `opts` (regras 35 e 36). `tab-restart` e os outros subcomandos mantêm os próprios argumentos (regra 37).

### 6. Completion

`commands.complete` chama `claude_help.prefetch` na primeira vez (seção 2.3) e, com `words[1] == "new"` e `index >= 2`, devolve `new_args.complete(arg_lead, previous_words, help, models)`, com `help = claude_help.get(cmd)` (ou `nil`) e `models = config.current().models`. `previous_words` são as palavras completas depois de `new`.

| Situação                                                                                    | Lista (filtrada pelo prefixo de `arg_lead`, regra 43)                                                                                                                                                                                       |
| ------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `arg_lead` começa com `--model=`, `--effort=` ou `--permission-mode=`                       | Os valores da linha abaixo, cada um com o prefixo `--nome=` (a completion troca a palavra inteira)                                                                                                                                          |
| Última palavra completa é um nome de `--model` (no `help`, qualquer nome da entrada)        | Os `value` de `models`, na ordem da config, sem repetidos, sem os que têm espaço (regra 39)                                                                                                                                                 |
| Última palavra completa é um nome de `--effort`                                             | `levels` do `help` + `ultracode` (regra 40); sem `levels` ou sem `help`, `FALLBACK`                                                                                                                                                         |
| Última palavra completa é um nome de `--permission-mode`                                    | `choices` do `help` (`manual` sim, `default` não); sem `help`, `FALLBACK`                                                                                                                                                                   |
| Última palavra completa é outra opção `required` ou `list`, e `arg_lead` não começa com `-` | Nada (regra 41)                                                                                                                                                                                                                             |
| Qualquer outra                                                                              | `--model`, `--effort`, `--permission-mode`, menos os que já estão na linha em qualquer forma (nome, alias, `=`); depois o `long` das outras entradas, na ordem do `--help`, sem as reservadas (regra 38). Sem `help`, só os três (regra 42) |

### 7. Saúde (`health.lua`)

Em `check_cli`, depois da versão, `claude_help.get(cmd)` (lê se ainda não leu) e uma linha:

| Estado   | Linha                                                                                                                                                                                                                |
| -------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `ok`     | `ok`: `Options for :Claudinho new: <count> read from '<cmd> --help'`                                                                                                                                                 |
| `failed` | `warn`: `Could not read the options of '<cmd> --help': <reason>`, com o conselho `:Claudinho new checks only the reserved options and the values of --model, --effort and --permission-mode; Claude checks the rest` |

Com o programa ausente, a linha de erro de hoje (`Claude CLI not found`) já aparece e esta não é mostrada.

### 8. Mensagens (texto final)

| Situação                | Classe                         | Texto                                                                                                                                                                            |
| ----------------------- | ------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Opção desconhecida      | erro                           | `[Claudinho] new: unknown option '--foo'` (a palavra como digitada, com `=valor` se houver)                                                                                      |
| Reservada               | erro                           | `[Claudinho] new: --resume can't be used with new (new always starts a new conversation; tab-restart resumes one)`                                                               |
| Palavra solta           | erro                           | `[Claudinho] new: 'hello' is not an option`                                                                                                                                      |
| Valor ausente           | erro                           | `[Claudinho] new: option '--model <model>' argument missing`                                                                                                                     |
| Fora das escolhas       | erro                           | `[Claudinho] new: option '--permission-mode <mode>' argument 'foo' is invalid. Allowed choices are acceptEdits, auto, bypassPermissions, manual, dontAsk, plan.`                 |
| Esforço desconhecido    | erro                           | `[Claudinho] new: option '--effort <level>' argument 'foo' is invalid. Allowed choices are low, medium, high, xhigh, max, ultracode.`                                            |
| Sem valor recebendo `=` | erro                           | `[Claudinho] new: option '--verbose' takes no value`                                                                                                                             |
| Saída antes de pronto   | erro                           | `[Claudinho] new: claude did not start: <tail>` / `[Claudinho] tab-restart: claude did not start: exited with code <n>`                                                          |
| `bypassPermissions`     | aviso, sempre (`notify.reply`) | `Claude <n> started in bypassPermissions mode: every tool runs without asking`                                                                                                   |
| `dontAsk`               | aviso, sempre (`notify.reply`) | `Claude <n> started in dontAsk mode: every tool that would ask is denied`                                                                                                        |
| `--help` ilegível       | informativo, uma vez           | `[Claudinho] Could not read the options of '<cmd> --help' (<reason>): :Claudinho new checks only the reserved options and the values of --model, --effort and --permission-mode` |

Motivos das reservadas: `--settings` "the plugin passes the session's own settings file"; `--ide` "the tab already connects to its own Neovim server"; retomada "new always starts a new conversation; tab-restart resumes one"; `-p`/`--print` "it answers and exits without opening the Claude TUI"; fora do terminal "the session would run outside the tab's terminal"; ajuda e versão "it prints and exits"; `--bare` "Claude does not connect to Neovim in bare mode".

### 9. Segurança, privacidade, observabilidade e rollout

- **Segurança.** Nenhum shell: o `--help` e a aba rodam por argv, então `opus[1m]`, `*` e `$` chegam como digitados (regra 3). O plugin nunca responde diálogos do Claude (regra 17, 29): a vigia só lê. Os avisos de `bypassPermissions` e `dontAsk` sempre aparecem.
- **Privacidade.** As opções ficam só em memória (regra 30); a saída guardada pela vigia (no máximo 8 KB) só existe até o sinal de pronto ou a saída e vai, no máximo, para a mensagem de erro. Nada é escrito em disco.
- **Observabilidade.** `logger.debug("new", ...)`: a leitura do `--help` (comando, tempo em ms, entradas ou motivo), as opções validadas, o argv final da aba, o sinal de pronto com o tempo desde o `jobstart`, a saída antes de pronto com o código. O argv pode trazer texto do usuário (`--append-system-prompt`): só no log de debug, que é local e desligado por padrão.
- **Rollout.** Sem flag: `new` sem opções não muda, e nenhuma outra entrada usa o caminho novo. Reverter é reverter os commits da feature; nada persiste.

### 10. Contratos internos antes e depois

| Função                         | Antes                                      | Depois                                                                                       |
| ------------------------------ | ------------------------------------------ | -------------------------------------------------------------------------------------------- |
| `session.new(n, config, opts)` | `opts.format_path`                         | + `opts.open_args`, `opts.help`                                                              |
| `session.start(s, extra)`      | argv: `terminal_cmd`, `--settings`, extras | + `opts.origin`; argv: `base_argv`, `--settings`, extras, `open_args`; vigia com `open_args` |
| `session.output_tail(raw)`     | -                                          | novo, puro                                                                                   |
| `sessions.new(extra)`          | -                                          | `sessions.new(extra, opts)`; sem `opts`, o de hoje                                           |
| `sessions.close(n, opts)`      | `opts.buf_gone`                            | + `opts.prefer`                                                                              |
| `sessions.on_start_failed`     | -                                          | novo, chamado por `session.lua`                                                              |

**Perfis de aba (feature seguinte, sem spec aqui).** O desenho deixa o caminho aberto: `validate` recebe uma lista de palavras (um perfil gera a dele) e devolve a mensagem sem prefixo (o perfil acrescenta `profile 'review': `); `strip` tira uma camada de qualquer argv; `open_args` distingue `nil` (sem opções) de uma lista, então "perfil vazio é aba com opções" (regra 23 dos perfis) é só passar `{}`; a primeira palavra solta continua recusada, e o perfil a ocupa sem mudar o resto.

### 11. Finais crus medidos (base dos testes de `output_tail`)

Os últimos bytes do `on_stdout` de cada partida medida, como literais Lua (LuaJIT aceita `\x`). O `session_spec` usa estes textos como estão; o resultado esperado de `output_tail` vem depois de cada um.

```lua
-- M9: claude --autocompact 5 (no TUI at all)
local M9 = "error: option '--autocompact <auto|tokens>' argument '5' is invalid. It must be 'auto', or at least 100k (e.g. 500k, 200000, or 200 as shorthand)\r\n\x1b[?25h"
-- -> the whole first line

-- M11: "No, exit" in the trust dialog (last 460 of 1,690 bytes)
local M11 = "m\x1b[?2026$p\x1b_Gi=31,s=1,v=1,a=q,t=d,f=24;AAAA\x1b\\\x1b[16t\x1b[?1016$p\x1b[c\x1b[?1006l\x1b[?1003l\x1b[?1002l\x1b[?1000l\x1b[1D\x1b[4B\x1b[?1004l\x1b[>4m\x1b[<u\x1b[?2031l\x1b[?2004l\x1b(B\x0f\x1b[?1016l\x1b[?1006l\x1b[?1003l\x1b[?1002l\x1b[?1000l\x1b[?7h\x1b[?25h\x1b7\x1b[r\x1b8\x1b]0;\x07\r\nClaude Code didn't start because this folder isn't trusted.\r\nRun claude again and choose Yes, or run it in another folder.\r\n\x1b[?1006l\x1b[?1003l\x1b[?1002l\x1b[?1000l\x1b(B\x0f\x1b[?1016l\x1b[?1006l\x1b[?1003l\x1b[?1002l\x1b[?1000l\x1b[>4m\x1b[?1004l\x1b[?2031l\x1b[?2004l\x1b[?7h\x1b[<u\x1b[?25h\x1b7\x1b[r\x1b8\x1b]0;\x07"
-- -> "Claude Code didn't start because this folder isn't trusted. Run claude again and choose Yes, or run it in another folder."

-- M12: "No, exit" in the bypassPermissions dialog (last 460 of 1,464 bytes)
local M12 = "y\x07https://code.claude.com/docs/en/security\x1b]8;;\x07\r\r\n\r\r\n\x1b[3G\x1b[38;5;153m\xe2\x9d\xaf\x1b[5GNo,\x1b[9Gexit\x1b[39m\r\r\n\x1b[5GYes,\x1b[10GI\x1b[12Gaccept\r\r\n\r\r\n\x1b[3G\x1b[38;5;246m\x1b[3mEnter\x1b[9Gto\x1b[12Gconfirm\x1b[20G\xc2\xb7\x1b[22GEsc\x1b[26Gto\x1b[29Gcancel\x1b[23m\x1b[39m\r\r\n\x1b[2C\x1b[4A\x1b[>0q\x1b[?u\x1b]7501;?\x07\x1b[c\x1b[<u\x1b[>5u\x1b[>4;2m\x1b[?2026$p\x1b_Gi=31,s=1,v=1,a=q,t=d,f=24;AAAA\x1b\\\x1b[16t\x1b[?1016$p\x1b[c\x1b[?1006l\x1b[?1003l\x1b[?1002l\x1b[?1000l\x1b[2D\x1b[4B\x1b[?1004l\x1b[>4m\x1b[<u\x1b[?2031l\x1b[?2004l\x1b(B\x0f\x1b[?1016l\x1b[?1006l\x1b[?1003l\x1b[?1002l\x1b[?1000l\x1b[?7h\x1b[?25h\x1b7\x1b[r\x1b8\x1b]0;\x07"
-- -> nil (the error says "exited with code 1")
```

## Alternatives considered

| Ponto                     | Alternativa                                               | Por que não                                                                                                                                                                   |
| ------------------------- | --------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Fonte das opções válidas  | Lista fixa no código (nomes, tipos e valores do 2.1.332)  | Envelhece a cada versão do Claude; o plano decidiu pelo `--help` instalado (regra 2). A lista fixa fica só como reduzida (`FALLBACK`)                                         |
| Fonte das opções válidas  | Deixar o `claude` validar e só desfazer a aba que falha   | O `claude` aceita `--effort foo` e `--model --version` (M6, M8); a aba abriria e sumiria a cada erro de digitação, com a TUI piscando                                         |
| Sinal de pronto           | Só o handshake WebSocket                                  | `--bare` nunca conecta (M13): uma saída depois de horas faria a aba sumir com a conversa                                                                                      |
| Sinal de pronto           | Só o primeiro POST                                        | `--safe-mode` e `disableAllHooks` não mandam POST (M14)                                                                                                                       |
| Sinal de pronto           | Um tempo limite (ex.: pronto depois de 3 s vivo)          | Proibido pelo plano (regra 18) e errado nos diálogos: o de confiança fica aberto o tempo que o usuário quiser (M11)                                                           |
| Sinal de tela             | Ler a tela num timer enquanto a vigia existe              | Funciona, mas é polling; o `on_lines` (M16) dá o mesmo por evento                                                                                                             |
| Saída do erro             | As últimas linhas do buffer do terminal                   | O buffer quebra as linhas na largura da janela (M15) e mostra o desenho da TUI; o `on_stdout` dá o texto inteiro                                                              |
| Leitura do `--help`       | Síncrona só na primeira necessidade                       | 110 a 132 ms (M2) no primeiro `<Tab>` depois de `new`; a leitura antecipada tira a pausa sem rodar nada fora do `:Claudinho`                                                  |
| Leitura do `--help`       | No `setup`                                                | O `setup` não roda processos (regra 2 da base-ui) e a maioria das sessões nunca usa opções                                                                                    |
| Comando do `--help`       | Só o programa (`argv[1] --help`)                          | Quebra wrappers (`mise exec -- claude`, `npx ...`); o `terminal_cmd` inteiro é "o mesmo comando" da regra 10, e um `terminal_cmd` inválido falharia a aba de todo jeito (M17) |
| Remoção do `terminal_cmd` | Confiar no `claude` com opções repetidas (a última vence) | Comportamento não documentado; o plano decidiu tirar (regra 5)                                                                                                                |

## Trade-offs

- **Nome curto só sozinho.** `-n nome` e `-w` valem; `-nnome`, `-cw` e `-n=nome` são recusados como desconhecidos, embora o `claude` aceite as duas primeiras formas. Em troca, a validação, a deduplicação e a remoção têm uma forma só por palavra. Ninguém digita essas formas no `new`, e a mensagem mostra a palavra.
- **Valor que começa com `-`.** Só com `=` (`--append-system-prompt=-x`): o plugin recusa onde o `claude` leria a palavra como valor (M8). Ganha-se a recusa de `--model --effort high` (regra 11).
- **Validação reduzida.** Sem `--help` legível, `--effort foo` passa e o `claude` só avisa; uma palavra solta depois de uma opção desconhecida passa. Ganha-se nunca recusar tudo por não ler o `--help` (regra 15).
- **Vigia sem prazo.** Uma aba que nunca dá nenhum dos três sinais some se sair, mesmo muito depois. Nenhuma partida medida ficou sem sinal; o custo da alternativa (prazo) é a regra 18 falhar nos diálogos.
- **`on_stdout` a vida toda.** O callback fica no job depois de pronto e só compara uma referência por pedaço de saída. É o preço de não ter como tirar o callback de um job.
- **Leitura antecipada.** O `--help` roda na primeira completion de `:Claudinho`, mesmo que o usuário complete outro subcomando. Uma leitura de ~120 ms por sessão, em segundo plano, por nenhuma pausa no `<Tab>`.

## Testing

### Suítes

`check`, `unit`, `format` em toda task de código; `integration` no 0.12.3 nas tasks 8 e 11 (o 0.12.0 sob demanda, na 11); `all` no fim. Todas pelo `test-runner`.

### Testes novos e alterados

| Arquivo                                         | Casos                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| ----------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `tests/unit/claude_help_spec.lua` (novo)        | Fixture 2.1.332: 66 entradas; `--model` `required` `<model>`; `-c`/`--continue` `none`; `--allowedTools`/`--allowed-tools` mesma entrada, `long = "--allowed-tools"`, `list`; `-r`/`--resume` `optional`; `--plugin-dir` `required` e `repeatable`; `--permission-mode` com as 6 escolhas em ordem; escolhas quebradas entre linhas; `--permission-prompts` sem o `default:`; `--prompt-suggestions` sem o `preset:`; `--effort` com os 5 níveis; continuação recuada que começa com `--` (descrição do `--bare`) não vira entrada; flags longas com a descrição na linha seguinte (`--allowedTools`, `--exclude-dynamic-system-prompt-sections`). `not_claude.txt`, texto vazio e uma seção sem `--settings`: `nil` com o motivo. `get`: uma leitura por chave (com `vim.system` falso), falha guardada e não relida, outra chave lê de novo; código 1, tempo limite (124) e programa ausente dão os motivos da seção 2.3; `prefetch` seguido de `get` espera a mesma leitura; `status` nos quatro estados                                                                                                                                                                                                                                                                                                                                               |
| `tests/unit/new_args_spec.lua` (novo)           | `validate` com a fixture: cada linha da tabela da seção 2.2 e cada mensagem da seção 8; `--model=sonnet`; `--permission-mode Plan` recusado; `default` aceito; `ultracode` aceito; `--model --effort high` ausente; `--model sonnet hello` solta; `--add-dir a b`; `--append-system-prompt "be brief"` (palavras de `parse_command`); `opus[1m]` intacto; `-n nome`; `-nnome` desconhecido; `--resume=x`, `-c`, `--bg` (alias de reservada), `--bare`, `--settings '{"x":1}'`; `--verbose=1`; `--model=` ausente; `--` solta; opção escondida (ex.: `--enable-auto-mode`) desconhecida. Deduplicação: `--model a --model b`, `--permission-mode plan --dangerously-skip-permissions`, `--add-dir a --add-dir b`, `--plugin-dir A --plugin-dir B`, `--verbose --verbose`. Validação reduzida (`help = nil`): reservadas, solta só na primeira posição, ausente nos três, `--effort foo` passa, desconhecida passa, dedup só dos quatro. `strip`: a tabela de exemplos da seção 3.1, nome curto (`-n x`), `optional` seguido de opção, reduzida só com os quatro; `argv` de entrada não muda. `start_mode`/`mode_warning`: as duas opções, `=`, a última vence, `--allow-dangerously-skip-permissions` sem aviso, `acceptEdits` sem aviso. `complete`: cada linha da tabela da seção 6, sem `help`, `models` com repetidos e com espaço, filtro por prefixo |
| `tests/unit/session_spec.lua`                   | argv com `base_argv`, `--settings`, extras e `open_args` na ordem; sem `open_args`, o argv e o `job_opts` de hoje (sem `on_stdout`, sem `nvim_buf_attach`); `restart` com `--resume=<id>` antes das opções de abertura e sem ler o `--help`; vigia criada com `open_args`; cada sinal acaba com a vigia (POST, handshake, tela com prompt), a tela sem prompt não; saída com vigia chama `on_start_failed` com origem, código e `tail`, sem vigia `on_exit`; `closing` não chama nenhum; corte em 8 KB; `output_tail`: os finais crus de M9, M11 e M12 da seção 11 (literais no próprio spec), texto simples, só sequências, mais de 3 linhas, mais de 300 caracteres                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `tests/unit/sessions_spec.lua`                  | `new(nil, { open_args })`: menor número, ativa, janela, `previous_active`; aviso de `bypassPermissions`, `--dangerously-skip-permissions` e `dontAsk` com `notify = false`, nenhum para `plan` e para aba sem opções; `restart` mostra o aviso de novo; `on_start_failed` de `new`: a aba sai, o número fica livre, a anterior volta a ser a ativa, sem outras a janela fecha, a anterior já fechada passa ao vizinho, aba não ativa só sai da barra, erro depois do aviso; de `tab-restart`: `[exited]`, `open_args` guardadas, erro em vez de `Claude <n> exited`; `close(n, { prefer })`; status não vem das opções (`s.data` vazio depois do `new`)                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `tests/unit/commands_spec.lua`                  | `new` sem opções e só com espaços: `sessions.new()` sem `opts` e sem ler o `--help`; `new --model sonnet`: `sessions.new(nil, { open_args = ... })`; erro de validação com `notify = false` e nenhum `sessions.new`; aspas de `opts.args`; aviso informativo uma vez com `--help` ilegível e nenhum com o programa ausente; `toggle`, `open`, `focus` e `select-model` sem `opts`; `tab-restart 1 --model x` continua o erro de uso; completion delegada a `new_args.complete`; `prefetch` na primeira completion                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         |
| `tests/unit/health_spec.lua`                    | Linha `ok` com a contagem, `warn` com o motivo, nenhuma com o programa ausente                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| `tests/unit/claude_stub_spec.lua`               | `claude --help` do stub imprime a fixture 2.1.332 e sai 0                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `tests/integration/new_options_spec.lua` (novo) | Real Neovim, stub de TUI. Com `terminal_cmd = "<stub> --model opus"` e `--model=opus` noutra rodada: `new --model sonnet --effort medium --permission-mode plan` grava o argv `<stub> --settings <f> --model sonnet --effort medium --permission-mode plan` (sem `opus`); uma aba sem opções grava o `terminal_cmd` inteiro; cada caso inválido do critério ("Inválido não abre aba") não deixa aba, buffer, lock file em `CLAUDE_CONFIG_DIR/ide` nem arquivo de settings; o stub que sai 1 na partida com o texto de M9: a aba some, sem sobras, e o erro tem o texto; o stub numa tela de diálogo (`2.1.329/trust_folder`) que sai com Enter: a aba some; o stub que desenha o prompt e depois sai: `[exited]`; o stub não recebe nenhum byte antes de pronto; `tab-restart` de aba com opções: argv com `--resume=<id>` e as opções, mesmo depois de outro `--model` mandado à TUI; aviso de modo com `notify = false` no `new` e no `tab-restart`; restart que sai antes de pronto: `[exited]` e erro `tab-restart:`; duas abas com opções diferentes, argv de cada uma independente                                                                                                                                                                                                                                                                  |

Os testes `unit` trocam `vim.system` (ausente no mock) por um falso que devolve o texto da fixture; nenhum teste roda o `claude` real.

### Regras do plano e testes

| Regras     | Testes                                                                                                                                                |
| ---------- | ----------------------------------------------------------------------------------------------------------------------------------------------------- |
| 1, 36, 37  | `commands_spec` (sem opções, outras entradas, `tab-restart` com argumento extra); `new_options_spec` (aba sem opções)                                 |
| 2, 3       | `claude_help_spec` (nomes, aliases, tipos); `new_args_spec` (`=`, aspas, `opus[1m]`, aliases)                                                         |
| 4          | `new_args_spec` (solta na primeira e em outras posições, `--`)                                                                                        |
| 5          | `new_args_spec` (`strip`, deduplicação, reduzida); `new_options_spec` (argv real)                                                                     |
| 6, 7       | `new_args_spec` (cada reservada, alias de reservada, `--remote-control` aceito)                                                                       |
| 8          | `sessions_spec`                                                                                                                                       |
| 9, 11, 16  | `new_args_spec` (mensagens); `commands_spec` (`notify = false`, nada criado); `new_options_spec` (sem sobras)                                         |
| 10         | `claude_help_spec` (uma leitura por chave, espera da leitura em curso); `commands_spec` (`prefetch`)                                                  |
| 12, 13, 14 | `new_args_spec` (`default`, `ultracode`, `foo`, `Plan`, `--model` qualquer)                                                                           |
| 15         | `claude_help_spec` (motivos); `new_args_spec` (reduzida); `commands_spec` (aviso uma vez); `health_spec`                                              |
| 17         | `new_options_spec` (nenhum byte enviado antes de pronto)                                                                                              |
| 18         | `session_spec` (vigia, sinais, `output_tail`); `sessions_spec` (desfazer, ativa anterior, janela); `new_options_spec` (saída na partida e no diálogo) |
| 19, 20     | `session_spec` (sem vigia); `new_options_spec` (`[exited]` depois de pronto)                                                                          |
| 21 a 24    | `sessions_spec` (`s.data` vazio depois do `new`); `new_options_spec` (duas abas independentes)                                                        |
| 25 a 29    | `new_args_spec` (`start_mode`, `mode_warning`); `sessions_spec` (aviso com `notify = false`, no restart, ordem com o erro)                            |
| 30 a 34    | `session_spec` (argv do restart, sem `--help`); `sessions_spec` (`tab-restart` que falha); `new_options_spec` (restart depois de troca na TUI)        |
| 35         | `commands_spec` e `sessions_spec` (`select-model` sem `opts`, aba sem `open_args`)                                                                    |
| 38 a 43    | `new_args_spec` (`complete`); `commands_spec` (delegação)                                                                                             |

## Implementation order

Stacks fora da lista do template, como nas features anteriores: `test-runner` para medição e gate, `docs-writer` para docs, `usuário` para o que nenhum agente executa. Nenhuma task faz commit até a Task 12. A única pergunta da spec (`--bare`) foi decidida pelo usuário em 2026-11-27 (Open questions).

### Task 1 - Linha de base de testes e cobertura

- **Stack:** test-runner (sem código)
- **Files:** nenhum arquivo do repo (os números vão para `log.md`, escrito pelo `/implement`)
- **Depends on:** -
- **Done when:** o `log.md` registra, sobre o `HEAD` e com `BUSTED_SEED=12345 CI=true`: totais do `unit` (sucessos, falhas, erros, pendentes) e o tempo; warnings do `check`; cobertura total e por arquivo de `lua/claudinho/`; totais do `integration` no 0.12.3; `claude --version`
- **Status:** done

### Task 2 - Leitura e interpretação do `claude --help`

- **Stack:** lua
- **Files:** `lua/claudinho/claude_help.lua`, `lua/claudinho/types.lua`, `tests/unit/claude_help_spec.lua`, `tests/fixtures/claude_help/*.txt`, `tests/bin/claude`, `tests/unit/claude_stub_spec.lua`
- **Depends on:** Task 1
- **Done when:** `tests/fixtures/claude_help/2.1.332.txt` é a saída real de `claude --help` do 2.1.332 com o travessão trocado por `-` (e a da versão instalada, se outra, registrada no log); `not_claude.txt` existe; `parse`, `get`, `prefetch` e `status` seguem as seções 2.1 e 2.3; o `tests/bin/claude` responde `--help` com a fixture; `claude_help_spec` e `claude_stub_spec` passam; `check`, `unit` e `format` verdes
- **Status:** done

### Task 3 - Validação, deduplicação, remoção e completion das opções

- **Stack:** lua
- **Files:** `lua/claudinho/new_args.lua`, `tests/unit/new_args_spec.lua`
- **Depends on:** Task 2
- **Done when:** `validate`, `strip`, `start_mode`, `mode_warning` e `complete` seguem as seções 2.2, 3.1, 4 e 6, com `RESERVED` da seção 2.2, inclusive `--bare`; cada mensagem é o texto da seção 8; `new_args_spec` passa; `check`, `unit` e `format` verdes
- **Status:** done

### Task 4 - Sessão: argv com opções de abertura e vigia da partida

- **Stack:** lua
- **Files:** `lua/claudinho/session.lua`, `lua/claudinho/types.lua`, `tests/unit/session_spec.lua`
- **Depends on:** Task 3
- **Done when:** a seção 3 está aplicada: argv da seção 3.1 em `start` e `restart`, vigia só com `open_args`, os três sinais de pronto, `on_start_failed` no lugar de `on_exit` antes de pronto, `output_tail` com os finais crus medidos da seção 11 (M9, M11, M12) como literais em `session_spec`; uma sessão sem `open_args` tem o argv e o `job_opts` de hoje; `session_spec` passa; `check`, `unit` e `format` verdes
- **Status:** done

### Task 5 - Registro: aba com opções, avisos e desfazer

- **Stack:** lua
- **Files:** `lua/claudinho/sessions.lua`, `tests/unit/sessions_spec.lua`
- **Depends on:** Task 4
- **Done when:** a seção 4 está aplicada: `new(extra, opts)`, `previous_active`, avisos no `new` e no `restart` por `notify.reply`, `on_start_failed` das duas origens, `close(n, { prefer })`; `sessions_spec` passa; `check`, `unit` e `format` verdes
- **Status:** done

### Task 6 - Subcomando `new` com opções e completion

- **Stack:** lua
- **Files:** `lua/claudinho/commands.lua`, `tests/unit/commands_spec.lua`
- **Depends on:** Task 5
- **Done when:** as seções 5 e 6 estão aplicadas; `new` sem opções chama `sessions.new()` sem ler o `--help`; erros com `notify = false` aparecem; o aviso de `--help` ilegível aparece uma vez; a completion lista o que a seção 6 diz; `commands_spec` passa; `check`, `unit` e `format` verdes
- **Status:** done

### Task 7 - `:checkhealth` com a leitura do `--help`

- **Stack:** lua
- **Files:** `lua/claudinho/health.lua`, `tests/unit/health_spec.lua`
- **Depends on:** Task 2
- **Done when:** a seção 7 está aplicada; `health_spec` passa; `check`, `unit` e `format` verdes
- **Status:** done

### Task 8 - Stub de TUI e critérios de integração

- **Stack:** lua
- **Files:** `tests/bin/claude_tui.lua`, `tests/helpers/tui_stub.lua`, `tests/integration/new_options_spec.lua`
- **Depends on:** Task 6
- **Done when:** o stub de TUI, com qualquer argumento `--help`, imprime `tests/fixtures/claude_help/2.1.332.txt` (ou o arquivo de `CLAUDINHO_TUI_HELP`) e sai 0; grava o próprio argv em `<dir>/<port>.argv`; com `CLAUDINHO_TUI_EXIT=<código>` e `CLAUDINHO_TUI_EXIT_TEXT=<texto>` imprime o texto e sai na partida, antes de desenhar; o script aceita o alvo `{ "exit": <código> }`; o comentário de cabeçalho (em inglês) descreve as variáveis novas; `tui_stub.lua` lê o argv gravado; `new_options_spec` cobre os casos da seção Testing; `integration` verde no 0.12.3; `check` e `format` verdes
- **Status:** done

### Task 9 - README.md e README.en.md

- **Stack:** docs-writer
- **Files:** `README.md`, `README.en.md`
- **Depends on:** Task 8
- **Done when:** nas duas línguas, com as mesmas seções: `new [opções]` na tabela de comandos com o exemplo `:Claudinho new --model sonnet --effort medium --permission-mode plan`; as formas aceitas (espaço, `=`, aspas, nome curto só sozinho, valor com `-` só com `=`); a completion (os três primeiros, os valores de `models`, esforço e modo); a lista de reservadas com o motivo; o que acontece com uma opção que só o `claude` recusa ao iniciar (a aba some com a mensagem dele, exemplo `--autocompact 5`); os avisos de `bypassPermissions` e `dontAsk`, sempre visíveis; o `tab-restart` que reaplica as opções e vence trocas feitas na TUI; a opção do `new` que vence a mesma do `terminal_cmd` só naquela aba; a validação reduzida e o `:checkhealth`; `--safe-mode` com o status parcial (conecta, mas sem statusline nem hooks); `--bare` entre as reservadas, com o motivo (o `claude` não conecta ao Neovim nesse modo); sem travessão; `format` verde
- **Status:** done

### Task 10 - CHANGELOG, ARCHITECTURE, CLAUDE.md e adendo da base-ui

- **Stack:** docs-writer
- **Files:** `CHANGELOG.md`, `ARCHITECTURE.md`, `CLAUDE.md`, `docs/features/base-ui/plan.md`
- **Depends on:** Task 8
- **Done when:** `## [Unreleased]` tem, em inglês, Added (`:Claudinho new` com opções, completion, avisos de modo, aba que não inicia é desfeita, linha do `:checkhealth`) e Changed (`tab-restart` reaplica as opções de abertura); `ARCHITECTURE.md` cita `claude_help.lua` e `new_args.lua` e a vigia da partida; `CLAUDE.md` lista os dois módulos novos e `tests/fixtures/claude_help/` em `## Structure`, sem mudar `## Test suites` nem `## Workflow`; o plano da base-ui ganha a linha de cabeçalho e o adendo datado que aponta as regras 4, 41, 64 e 68 mudadas por esta feature, como o adendo de 2026-11-18; sem travessão; `format` verde
- **Status:** done

### Task 11 - Verificação final e medição

- **Stack:** test-runner (sem código), com o roteiro manual feito pelo usuário
- **Files:** nenhum arquivo do repo (resultados no `log.md`)
- **Depends on:** Task 7, Task 9, Task 10
- **Done when:** `all` verde; `integration` verde no 0.12.3 e no 0.12.0 (sob demanda), com o plenary no SHA do CI; o log tem a tabela antes/depois (testes, cobertura total e por arquivo) explicando cada diferença, o tempo de `claude_help.parse` sobre a fixture (alvo: menos de 5 ms) e o tempo da leitura do `--help` no Neovim; `claude --version` da entrega registrado e, se for outro que 2.1.332, as medições M5, M6, M9, M13 refeitas e a fixture da versão acrescentada; o usuário fez o roteiro manual e o resultado de cada passo está no log; `git status docs/backlog` sem entrada nova
- **Status:** pending

### Task 12 - Fechamento: release 0.4.0

- **Stack:** usuário (a sessão principal só roda cada comando com autorização explícita no momento)
- **Files:** `docs/features/aba-com-opcoes/plan.md`, `docs/features/aba-com-opcoes/spec.md`, `docs/features/README.md`, `VERSION`, `CHANGELOG.md`
- **Depends on:** Task 11
- **Done when:** o trabalho da feature está commitado no `main` com autorização do usuário; plano e spec em `Implemented` e o Index atualizado, também commitados; `mise run release minor --dry-run` mostra `0.4.0`; `mise run release minor` gravou `0.4.0`, fez o commit `chore(release): 0.4.0` e criou a tag local `v0.4.0`; o push fica com o usuário
- **Status:** pending

## Verification

### Suítes ao fim

`check`, `unit`, `format`, `integration` (0.12.3, e 0.12.0 sob demanda: `mise exec neovim@0.12.0 -- ./scripts/run_integration_tests_individually.sh`) e `all`, pelo `test-runner`. De dentro de um shell do Claude Code, sem `CLAUDE_CODE_SSE_PORT`, `CLAUDINHO_PORT` e `CLAUDINHO_TOKEN` (`env -u ...`).

### Comandos de critério (sessão principal, só leitura)

```sh
# Nenhum shell no caminho novo: argv direto
rg -n "jobstart|vim.system|termopen" lua/claudinho/claude_help.lua lua/claudinho/new_args.lua lua/claudinho/session.lua
# As opções de abertura nunca vão para disco
rg -n "io.open|fs_open|writefile" lua/claudinho/claude_help.lua lua/claudinho/new_args.lua
# Travessão nas docs, no código e nos testes
rg -n "\x{2014}" README.md README.en.md CHANGELOG.md CLAUDE.md ARCHITECTURE.md lua tests docs/features/aba-com-opcoes
```

### Roteiro manual do usuário

No Neovim 0.12.3 do mise, com o `claude` real, `require("claudinho").setup({ notify = false })` salvo onde dito. Cada resultado vai para o log da Task 11.

1. `:Claudinho new --model sonnet --effort medium --permission-mode plan`: aba nova; o primeiro status mostra o Sonnet e `medium`, e o modo `plan`.
2. Segunda aba com `new --model opus --permission-mode acceptEdits`; alternar entre as duas: cada uma mostra o próprio modelo, esforço e modo.
3. `:Claudinho new <Tab>`: `--model`, `--effort`, `--permission-mode` primeiro; `--model <Tab>` lista os `value` de `models`; `--effort <Tab>` termina em `ultracode`; `--permission-mode <Tab>` lista `manual` e não `default`; `--model=<Tab>` completa com o prefixo. Anotar se houve pausa no primeiro `<Tab>`.
4. Cada um, com `ls ~/.claude/ide/` antes e depois: `new --permission-mode foo`, `new --effort foo`, `new --foo`, `new --model`, `new hello`, `new --resume x`, `new --verbose=1`: nenhuma aba, nenhum lock file novo, o erro da seção 8.
5. `new --autocompact 5`: a aba aparece e some; o erro mostra a mensagem do `claude` (M9); nenhum lock file sobra; a ativa volta a ser a anterior.
6. Numa pasta nova (sem confiança), `:cd` nela e `new --model sonnet`: o diálogo de confiança aparece; `No, exit`: a aba some com `Claude Code didn't start because this folder isn't trusted. ...`.
7. `new --permission-mode bypassPermissions` (com `notify = false`): o aviso aparece; se for a primeira vez na máquina, o diálogo do Claude vem depois; `No, exit`: a aba some e o erro diz `exited with code 1`, depois do aviso. Repetir aceitando: a aba segue em `bypass permissions`. `new --dangerously-skip-permissions` e `new --permission-mode dontAsk`: o aviso de cada um.
8. Na aba do passo 1: `/model` para o Opus na TUI, `/exit`, `:Claudinho tab-restart <n>`: a conversa volta no Sonnet, `medium`, `plan`. Na aba do passo 7: o aviso aparece de novo no restart.
9. `terminal_cmd = "claude --model opus"`: `new --model sonnet` abre no Sonnet; `:Claudinho new` sem opções abre no Opus. Com `terminal_cmd = "claude --model=opus --verbose"`, o mesmo.
10. `new --worktree teste-opcoes` num repositório git: a aba trabalha na worktree; `/exit` e `tab-restart`: anotar o que o `claude` faz com o `--worktree` repetido (segue ou sai; se sair, `[exited]` com o erro `tab-restart:`). O mesmo com `new -n revisao`.
11. `new --safe-mode`: a aba abre e conecta (`/ide` mostra o Neovim), o status fica parcial (sem modelo nem esforço). `new --bare`: recusado, nenhuma aba, `[Claudinho] new: --bare can't be used with new (Claude does not connect to Neovim in bare mode)`.
12. `new` sem opções, `toggle` e `open` sem abas, o `+` da barra, `<leader>an` e `select-model` sem abas: tudo como antes; nenhum aviso.
13. `:checkhealth claudinho`: a linha `Options for :Claudinho new: <n> read from 'claude --help'`. Com `terminal_cmd = "sh -c 'exec claude \"$@\"' x"` ou outro wrapper que não responde `--help` como o `claude`, e `notify = true`: o aviso informativo uma vez, a linha `warn` no `:checkhealth`, e `new --effort foo` passa ao `claude`.
14. `new --model sonnet` e `tab-close` enquanto a TUI ainda abre: a aba fecha, nenhum erro.

## Open questions

Nenhuma em aberto. Decidida pelo usuário em 2026-11-27:

| #   | Pergunta                                                                                                | Decisão                                                                                                                                             | Onde está nesta spec                                                         |
| --- | ------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------- |
| 1   | `--bare` não conecta ao servidor da aba no 2.1.332 (M13): reservar ou aceitar e documentar a limitação? | Reservar (regra 6), motivo `Claude does not connect to Neovim in bare mode`. O adendo do plano (regra 6 e caso de borda de `--bare`) é do `planner` | M13, seção 2.2 (`RESERVED`), seção 8, Testing, Tasks 3 e 9, roteiro passo 11 |

## Addendum 2026-11-27: decisões da implementação

Origem: decisões do usuário em 2026-11-27, durante a implementação ([log](log.md)) e na revisão de código e de segurança das Tasks 3 a 7. A spec estava In progress: o texto aprovado acima não foi reescrito; onde ele e este adendo divergem, vale este adendo. Nenhuma regra do plano muda: as decisões 1 e 3 aplicam a regra 15 (o `claude` decide o que o plugin não sabe conferir) e a regra 6 (reservadas sempre recusadas); as outras corrigem o desenho. O Status das tasks não muda; a Task 9 (README) segue estes textos.

### Decisões

| #   | Decisão                                                                                                                                                                                                                                                                                                                                            | Muda                                                                                                         |
| --- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------ |
| 1   | Validação reduzida (sem `--help` legível): o valor de `--permission-mode` não é conferido, como o de `--effort` (regra 15: o `claude` decide). Em `--model`, `--effort` e `--permission-mode` vale só a conferência de valor ausente (`option '<long> <placeholder>' argument missing`). A completion continua oferecendo os valores de `FALLBACK` | Seção 2.2: linha "Valor de uma opção com `choices`" e modo reduzido; trade-off "Validação reduzida"; Testing |
| 2   | `new_args.strip`: uma opção `list` na forma `=` leva também as palavras seguintes até a primeira que começa com `-`, como `validate` e o `claude` as leem (era "com `=`, só ela"). As outras formas com `=` continuam levando só a própria palavra                                                                                                 | Seção 3.1 (`strip` e tabela de exemplos); Testing                                                            |
| 3   | Validação reduzida: uma palavra de um traço só cujo nome, antes de um `=`, tem mais de 2 caracteres (`-cp`, `-r<id>`, `-nnome`) é recusada como opção desconhecida, como com o `help` ("nome curto só sozinho"). Assim uma reservada nunca passa escondida numa forma curta colada (achado da revisão de segurança)                                | Seção 2.2 (linhas `-x` e "Nome fora do `help.by_name`"); trade-off "Nome curto só sozinho"; Testing          |
| 4   | Texto do aviso de `--help` ilegível (seção 8) e do conselho do `warn` do `:checkhealth` (seção 7): `:Claudinho new checks only the reserved options and that --model, --effort and --permission-mode have a value` (era "...and the values of --model, --effort and --permission-mode")                                                            | Seções 7 e 8; Testing                                                                                        |
| 5   | `previous_active` guarda a sessão que era a ativa antes do `new`, não o número dela. No `on_start_failed` de origem `new`, o número atual dessa sessão é o `prefer` só se ela ainda estiver registrada (`owns`); senão, o `close` cai no vizinho (regra de hoje). Evita entregar a aba ativa a uma aba que reusou o número                         | Seções 3.1 e 4; Testing                                                                                      |

### Texto que vale

**Seção 2.2, tabela da validação:**

| Palavra                          | Tratamento (substitui a linha aprovada)                                                                                                                                                                                                                                                                           |
| -------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `-x` (duas letras)               | Nome curto. `-xvalor`, `-xy` e `-x=valor` não são formas aceitas: erro de opção desconhecida com a palavra inteira, com e sem `help`. Sem `help`, a regra é uma palavra que começa com um traço só e cujo nome, antes do primeiro `=`, tem mais de 2 caracteres; ela é recusada antes da conferência de reservada |
| Nome fora do `help.by_name`      | Desconhecida: erro com a palavra como digitada. Sem `help`: passa (salvo a linha acima), e só `--model`, `--effort` e `--permission-mode` seguem as linhas abaixo, com o tipo `required` de `FALLBACK` e só a conferência de valor ausente                                                                        |
| Valor de uma opção com `choices` | Como aprovado, só com `help`. Sem `help`, nenhum valor é conferido: `--permission-mode foo` passa, como `--effort foo`, e o `claude` decide (regra 15)                                                                                                                                                            |

**Seção 3.1, `strip`:** "uma palavra cujo nome (antes do `=`) está no conjunto sai junto com os valores que o `claude` leria: `list` leva as seguintes até a primeira que começa com `-`, com ou sem `=`; as outras formas com `=` levam só a própria palavra; sem `=`, `required` leva a palavra seguinte (qualquer que seja, M8), `optional` leva a seguinte se ela não começa com `-`, `none` nenhuma". Linha nova na tabela de exemplos:

| `terminal_cmd`                            | `new`            | Comando da aba                           |
| ----------------------------------------- | ---------------- | ---------------------------------------- |
| `claude --add-dir=../a ../b --model opus` | `--add-dir ../c` | `claude --model opus ... --add-dir ../c` |

(`base_argv` = `claude --model opus`.)

**Seção 3.1, campo `previous_active`:** tipo `ClaudinhoSession|nil`; a sessão que era a ativa antes do `new` (regra 18), ou `nil` na primeira aba.

**Seção 4:** em `M.new`, `s.previous_active` recebe a sessão ativa (não `M.state.active`, que é o número). Em `M.on_start_failed`, origem `new`: `prefer` é `s.previous_active.number` quando `s.previous_active` existe e ainda está registrada (`owns`); senão, `prefer` fica `nil` e `M.close(s.number, { prefer })` segue a regra do vizinho.

**Seção 7, linha `failed`:** `warn`: `Could not read the options of '<cmd> --help': <reason>`, com o conselho `:Claudinho new checks only the reserved options and that --model, --effort and --permission-mode have a value; Claude checks the rest` (o final `; Claude checks the rest` fica como estava).

**Seção 8, linha `--help` ilegível:** `[Claudinho] Could not read the options of '<cmd> --help' (<reason>): :Claudinho new checks only the reserved options and that --model, --effort and --permission-mode have a value`.

### Testing

| Arquivo                        | Casos que mudam ou entram                                                                                                                                                                                                                                                                                 |
| ------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `tests/unit/new_args_spec.lua` | Validação reduzida: `--permission-mode foo` passa (como `--effort foo`); ausente nos três continua erro; `-cp`, `-r<id>`, `-nnome` e `-cp=x` recusados como `unknown option` com a palavra inteira; `-c` e `-r` continuam reservadas. `strip`: a linha nova da tabela de exemplos (`--add-dir=../a ../b`) |
| `tests/unit/sessions_spec.lua` | `on_start_failed` de `new`: a sessão anterior fechada e o número dela reusado por outra aba antes da falha: a ativa passa ao vizinho, não à aba que reusou o número; a anterior ainda registrada volta a ser a ativa pelo número atual dela                                                               |
| `tests/unit/commands_spec.lua` | O texto novo do aviso de `--help` ilegível (decisão 4)                                                                                                                                                                                                                                                    |
| `tests/unit/health_spec.lua`   | O texto novo do conselho do `warn` (decisão 4)                                                                                                                                                                                                                                                            |

### Esclarecimentos da revisão (não são decisões)

O desenho de `session.output_tail` (seção 3.2) fica como aprovado; a implementação o lê assim:

- O CR é tratado com atraso: um `\r` seguido de `\n` é fim de linha (inclusive `\r\r\n`), e um `\r` sozinho só recomeça a linha quando vem texto imprimível depois dele (sequências de escape e outros controles no meio não contam). Um `\r` sem texto imprimível depois, antes do `\n` ou no fim, não apaga a linha (`"hello world\r\r\n"` dá `hello world`).
- O limite de 300 é em caracteres, não em bytes, e o corte nunca parte um caractere UTF-8.
