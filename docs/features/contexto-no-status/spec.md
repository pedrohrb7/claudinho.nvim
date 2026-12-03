# Contexto no status: tamanho e uso da janela de contexto na statusline - spec técnica

- **Date:** 2026-12-03
- **Status:** In progress
- **Plan:** [plan.md](plan.md)
- **Implementation log:** [log.md](log.md)
- **Decisão do usuário (2026-12-03, ao aprovar o plano):** pergunta em aberto 1 do plano, opção (a): no passo 3 da regra 21, sem percentual, `ctx 200k` fica como está e só sai no passo 6 (regra 22 como escrita). As premissas P1 a P4 valem como escritas.

## Summary

O item `ctx <usado>/<máximo> (<n>%)` entra à direita da statusline da janela do Claude, antes dos limites de uso, com o valor da aba ativa. Tudo muda só no plugin Lua; o servidor, o relay, os hooks, o arquivo de settings da sessão, a winbar e o `setup` não mudam:

| Camada                     | O que muda                                                                                                                                                           |
| -------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `sources/session_data.lua` | `from_statusline` passa a devolver `context` (o `context_window` validado: tokens, máximo e percentual), e `same_context` compara dois valores                       |
| `session.lua`              | `apply_post` guarda o `context` de um POST de statusline em `session.data.context`, substituindo o valor inteiro, e avisa o registro quando ele muda                 |
| `ui/status.lua`            | `format_tokens` (abreviação `k`/`M`), `context_item` (forma completa, parcial e compacta, com a cor), e `layout` com a ordem de corte nova de seis passos (regra 21) |
| `types.lua`                | `ClaudinhoContext`; `context` em `session.data` e em `ClaudinhoStatuslineData`; `ClaudinhoUsageItem` passa a `ClaudinhoRightItem`                                    |

`usage.lua`, `ui/window.lua`, `sessions.lua`, `config.lua` e `ui/tabbar.lua` não mudam: o redraw já acontece pelo `sessions.on_change` de hoje, e a aba encerrada já mantém `session.data`.

## Background

Implementa o [plano](plan.md) (aprovado em 2026-12-03, ao pedir esta spec), regras 1 a 24, com as premissas P1 a P4. Decisões do usuário que esta spec só aplica: formato `ctx 84k/200k (42%)`, primeiro item à direita, sem clique, por aba; abreviação `k`/`M`; cores e grupos dos limites de uso; o contexto é o último a sair na janela estreita; `ctx 200k` sem percentual fica no passo 3 (pergunta 1, opção (a)); nenhuma opção nova; winbar sem mudança.

Código em que a feature se apoia:

| Fato                                                                                                                                                                                                                                                             | Onde                               |
| ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------- |
| O relay posta o JSON inteiro da statusline no servidor da aba (`POST /claudinho/statusline`, com o token da aba); `apply_post` decodifica no loop principal                                                                                                      | `sources/relay.lua`, `session.lua` |
| `apply_post` mescla `session_id`, `model`, `effort` e `mode` em `session.data` só quando o campo veio (regra 52 da base-ui), passa `rate_limits` a `usage.update` quando não é `nil`, e chama `sessions.on_change` quando algo mudou                             | `session.lua`                      |
| `sessions.on_change` redesenha a janela para qualquer aba registrada; o `render` lê só a aba ativa, então um POST de uma aba em segundo plano não muda o que está à vista                                                                                        | `sessions.lua`, `ui/status.lua`    |
| `session.restart` e `handle_exit` não tocam em `session.data`: a aba encerrada e a reiniciada mantêm o status até o primeiro POST novo (premissa P2)                                                                                                             | `session.lua`                      |
| `session_data.rate_limits` já trata `{}` (metatable de `vim.empty_dict()`, F15 do status-interativo) como objeto e `[]`, `null` e tipos errados como ausente; `finite` rejeita `NaN` e infinito                                                                  | `sources/session_data.lua`         |
| `status.layout(left_width, usage, width, now)` escolhe a variante do uso que cabe (`left_width + MIN_GAP + direita <= width`); `build` monta o texto com `%=` ou na faixa (`band`) com `laststatus=3`; `percent` e `level` fazem o arredondamento e a cor do uso | `ui/status.lua`                    |
| Os grupos `ClaudinhoUsageWarn` e `ClaudinhoUsageError` já são ligados com `default = true` e religados no `ColorScheme`                                                                                                                                          | `ui/status.lua`, `ui/window.lua`   |

### Fatos medidos (Claude Code 2.1.335, Neovim 0.12.3, 2026-12-03)

Medidos pelo specker com um script de rascunho (fora do repo) que roda o `claude` real num terminal (`jobstart` com `term = true`) de um `nvim --headless --clean`, com ambiente limpo (`env -i HOME PATH TERM LANG USER`), na pasta do repositório, com `--settings` cujo `statusLine` é um script que grava o JSON recebido e imprime uma linha vazia, como o relay. Nenhum prompt foi enviado à API: os números depois de uma resposta vêm da documentação ([Status line](https://code.claude.com/docs/en/statusline), "Available data" e "Context window fields") e o roteiro manual os confere.

| #   | Medição                                                                                                                                                                                                                                                                      | Consequência no design                                                                                                                                |
| --- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------- |
| C1  | Primeiro POST da sessão: `context_window` = `{ total_input_tokens: 0, total_output_tokens: 0, context_window_size: 1000000, current_usage: null, used_percentage: null, remaining_percentage: null }`; `exceeds_200k_tokens: false` no topo. Os números são inteiros no JSON | A sessão começa em `ctx 1M` (sem percentual, regra 6). A fixture `statusline_context_start.json` tem essa forma                                       |
| C2  | `context_window_size` no primeiro POST por `--model`: `opus`, `sonnet`, `haiku` (Opus, Sonnet e Haiku 5.5), `opus[1m]` e `sonnet[1m]`: `1000000`; `claude-sonnet-4-5` e `claude-haiku-4-5`: `200000`                                                                         | Nesta versão, os modelos padrão já têm 1M. A aba de 200k do critério "Por aba" e do roteiro manual abre com `:Claudinho new --model claude-haiku-4-5` |
| C3  | `/model claude-haiku-4-5` na TUI: um POST em menos de 5 s, com `context_window_size: 200000`; `/model opus` depois: outro POST, com `1000000`                                                                                                                                | O máximo muda no POST que segue a troca de modelo pelo `/model` (caso de borda do plano), sem esperar uma resposta                                    |
| C4  | `/clear` numa sessão nova: nenhum POST em 5 s; o POST seguinte (Shift+Tab) trouxe um `session_id` novo                                                                                                                                                                       | Depois de um `/clear`, o item fica com o valor de antes até o próximo POST (regra 15); responde a medição pedida pelo caso de borda do `/clear`       |
| C5  | `/compact` numa sessão sem conversa: nenhum POST em 5 s                                                                                                                                                                                                                      | O POST do fim de um `/compact` real precisa de uma conversa (API); o roteiro manual o confere (passo 6)                                               |
| C6  | `vim.json.decode` do Neovim 0.12.3: `null` vira `vim.NIL` (`userdata`); `{}` vem com a metatable de `vim.empty_dict()`; `[]` vem sem metatable; inteiros e decimais viram `number`                                                                                           | `used_percentage: null` é inválido pelo tipo; `context_window: null` e `[]` contam como ausentes; `context_window: {}` substitui (regra 15)           |
| C7  | Larguras exibidas (`strdisplaywidth`) dos textos da regra 21, com a fórmula de largura da janela `right` e `left` (`floor(columns * 0.40)`, `ui/window.lua`): ver [seção 4](#4-larguras-medidas)                                                                             | A estimativa de "cerca de 155 colunas" da regra 65 do status-interativo passa a cerca de 205 para o status inteiro                                    |

Ao fim das medições, o modelo foi devolvido com `/model opus` e o primeiro POST de uma sessão nova voltou a ser `claude-opus-5-5`.

## Design

### 0. Módulos

| Arquivo                                  | Mudança                                                                                                                                                                                  |
| ---------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `lua/claudinho/sources/session_data.lua` | Novos `M.context_window(t)`, `M.same_context(a, b)`, `M.MAX_TOKENS`; `from_statusline` ganha `context`; o cabeçalho do módulo cita o contexto                                            |
| `lua/claudinho/session.lua`              | `apply_post`: o `context` de um POST de statusline em `session.data.context` (seção 2); o comentário da função cita a substituição inteira                                               |
| `lua/claudinho/ui/status.lua`            | Novos `M.CONTEXT_LABEL`, `M.format_tokens(n)`, `M.context_item(context, compact)`; `M.layout(left_width, context, usage, width, now)`; `build` passa `data.context`; cabeçalho do módulo |
| `lua/claudinho/types.lua`                | `ClaudinhoContext`; `ClaudinhoSession.data` com `context?`; `ClaudinhoStatuslineData.context`; `ClaudinhoUsageItem` vira `ClaudinhoRightItem`                                            |
| `tests/fixtures/claude/`                 | Sete fixtures de `context_window` (seção 1)                                                                                                                                              |

### 1. Dado (`sources/session_data.lua`)

```lua
---@class ClaudinhoContext
---@field tokens number|nil  -- context_window.total_input_tokens (rule 3)
---@field size number|nil    -- context_window.context_window_size
---@field percent number|nil -- context_window.used_percentage, as it came (not rounded, may be above 100)

M.MAX_TOKENS = 1e9                   -- plausibility limit of tokens and size (rule 9)
function M.context_window(t) end     -- ClaudinhoContext|nil
function M.same_context(a, b) end    -- boolean; nil-safe
```

`M.context_window(t)`:

- `t` não é tabela, é um array (`t[1] ~= nil`), ou é uma tabela vazia sem a metatable de `vim.empty_dict()` (C6, a mesma regra de `rate_limits`): `nil`, ausente; o valor da aba não muda (regra 15, premissa P1). `vim.NIL` (`context_window: null`) não é tabela: ausente.
- Senão devolve `{ tokens = ..., size = ..., percent = ... }`, com cada campo `nil` quando inválido (regra 9), nunca com o valor de antes:

| Campo     | Origem                | Válido quando                                                                |
| --------- | --------------------- | ---------------------------------------------------------------------------- |
| `tokens`  | `total_input_tokens`  | número finito (`finite` de hoje), `>= 0` e `<= M.MAX_TOKENS`                 |
| `size`    | `context_window_size` | número finito, `> 0` e `<= M.MAX_TOKENS`                                     |
| `percent` | `used_percentage`     | número finito, `>= 0` e `<= 1000` (o `MAX_USED` de hoje, dos limites de uso) |

- Nenhum outro campo é lido (regra 3): `total_output_tokens`, `remaining_percentage`, `current_usage` e `exceeds_200k_tokens` ficam fora. Decimais entram como vieram; o arredondamento é do `status` (regras 4 e 5).
- Os limites de plausibilidade são os que a regra 9 e a premissa P4 deixam à spec: `MAX_USED = 1000` já é o dos limites de uso; `MAX_TOKENS = 1e9` (mil vezes a maior janela medida, C2) cabe em `1000M` e recusa um número absurdo sem afetar nada mais.

`from_statusline(t)` ganha `context = M.context_window(t.context_window)`. Um `context_window` inválido nunca afeta `session_id`, `model`, `effort`, `rate_limits` e `vim_mode` (regra 9).

`M.same_context(a, b)`: `true` quando os dois são `nil`, ou os dois são tabelas com `tokens`, `size` e `percent` iguais (`==`, `nil` igual a `nil`).

### 2. Valor por aba (`session.lua`)

No ramo `kind == "statusline"` de `apply_post`, junto com o `vim_mode` e o `rate_limits`:

```lua
if fields.context ~= nil and not session_data.same_context(session.data.context, fields.context) then
  session.data.context = fields.context
  changed = true
end
```

- **Substituição inteira (regra 15).** O valor novo é a tabela inteira de `context_window`: um campo inválido no POST novo fica `nil`, nunca com o de antes (`used_percentage: null` depois de um `/compact` mostra `ctx 200k`).
- **Ausente mantém (premissa P1).** `fields.context == nil` não toca no valor.
- **Por aba (regra 14).** O POST chega ao servidor da própria aba, então só `session.data` dela muda. Abas em segundo plano e com a janela escondida atualizam o próprio valor; `on_change` redesenha, e o `render` mostra só a ativa (regra 16).
- **Sem redraw à toa.** `same_context` evita o `on_change` quando o POST trouxe os mesmos números (o comando de statusline roda a cada troca de modo, C3).
- **Ciclo de vida.** `session.data` nasce vazio em `session.new` (aba nova sem item, regra 17); `handle_exit` e `restart` não o tocam (regras 18 e 19, premissa P2); a sessão sai do registro com `tab-close` e `kill-all` (regra 20). O valor nunca vai para log, lock file, settings ou disco: nenhum `logger` nem escrita novos.
- Um POST de hook nunca traz `context` (`from_hook` não muda).

### 3. Statusline (`ui/status.lua`)

#### Abreviação (`M.format_tokens(n)`, regra 5)

Sobre `r = math.floor(n + 0.5)` (o inteiro mais próximo, meio para cima), só com aritmética inteira e `string.format("%d")`, para o separador ser sempre o ponto, qualquer que seja o locale:

| `r`         | Texto                                                                                                             | Exemplos                                                                                             |
| ----------- | ----------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------- |
| `< 1000`    | `tostring(r)` (`%d`)                                                                                              | `0`, `532`, `999`                                                                                    |
| `< 999500`  | `k = math.floor((r + 500) / 1000)`, `"<k>k"`                                                                      | `1000` -> `1k`, `84499` -> `84k`, `84500` -> `85k`, `200000` -> `200k`, `999499` -> `999k`           |
| `>= 999500` | `t = math.floor((r + 50000) / 100000)` (décimos de milhão); `t % 10 == 0`: `"<t/10>M"`; senão `"<t//10>.<t%10>M"` | `999500` -> `1M`, `1049999` -> `1M`, `1050000` -> `1.1M`, `1200000` -> `1.2M`, `12345678` -> `12.3M` |

`r + 500` e `r + 50000` são inteiros, e as divisões por `1000` e `100000` caem exatamente em `x.5` nas fronteiras, então `floor` nunca erra o meio para cima por ponto flutuante.

#### Item (`M.context_item(context, compact)`, regras 6, 7, 12, 13 e 22)

Devolve `ClaudinhoRightItem|nil` (`{ text, level }`). `M.CONTEXT_LABEL = "ctx"`. `pct = M.percent(context.percent)` quando há percentual.

| `size` | `percent` | `tokens` | `compact = false`              | `compact = true`       | `level`            |
| ------ | --------- | -------- | ------------------------------ | ---------------------- | ------------------ |
| sim    | sim       | sim      | `ctx <tokens>/<size> (<pct>%)` | `ctx <pct>%`           | `M.level(pct)`     |
| sim    | não       | qualquer | `ctx <size>`                   | `ctx <size>` (opção a) | `nil` (cor normal) |
| sim    | sim       | não      | `ctx <pct>%`                   | `ctx <pct>%`           | `M.level(pct)`     |
| não    | sim       | qualquer | `ctx <pct>%`                   | `ctx <pct>%`           | `M.level(pct)`     |
| não    | não       | qualquer | `nil` (item fora)              | `nil`                  | -                  |

- `context` `nil` ou sem campo válido: `nil`.
- `tokens` e `size` passam por `format_tokens`. Nada é calculado nem conferido (regra 8): `ctx 210k/200k (105%)` sai como veio, em `ClaudinhoUsageError`; `tokens > 0` com `percent` inválido é `ctx 200k`.
- A cor vale para o item inteiro, como no uso: o `build` de hoje põe `%$<grupo>$...%*` em volta do texto do item; separador e espaços ficam fora (regra 13).
- Sem região de clique (regra 10): o `build` de hoje só cria regiões para os itens da esquerda.

#### Ordem de corte (`M.layout(left_width, context, usage, width, now)`, regras 21 a 23)

A assinatura ganha `context` em segundo lugar, na ordem em que os itens aparecem (contexto, uso). `C` = `context_item(context, false)`, `c` = `context_item(context, true)`; `U(h)` = os itens de uso de hoje, com (`h`) ou sem as horas; `U1` = só o primeiro item de uso presente (o `only_first` de hoje):

| Passo | Variante (contexto na frente, quando existe) | Lado direito (exemplo)                                     |
| ----- | -------------------------------------------- | ---------------------------------------------------------- |
| 1     | `C` + `U(com horas)`                         | `ctx 84k/200k (42%) · 5h 23% (14:30) · 7d 41% (Fri 09:00)` |
| 2     | `C` + `U(sem horas)`                         | `ctx 84k/200k (42%) · 5h 23% · 7d 41%`                     |
| 3     | `c` + `U(sem horas)`                         | `ctx 42% · 5h 23% · 7d 41%`                                |
| 4     | `c` + `U1`                                   | `ctx 42% · 5h 23%`                                         |
| 5     | `c`                                          | `ctx 42%`                                                  |
| 6     | nada                                         | (vazio)                                                    |

- Devolve a primeira variante não vazia que cabe, com a conta de hoje: `left_width + (left_width > 0 and MIN_GAP or 0) + strdisplaywidth(texto plano) <= width`. Nenhuma cabe: `{}`. O lado esquerdo nunca é cortado por causa do direito.
- Passos sem efeito se repetem e são pulados sozinhos (regra 23): sem contexto, as variantes são as de hoje (horas, `7d`, `5h`, nada); sem uso, contexto completo, compacto, nada; sem os dois, `{}`.
- `M.build(data, usage, width, now, band)` passa `data and data.context` a `layout`; o resto do `build` (escape de `%`, cores, `%=` ou a faixa com `laststatus=3`, regra 24) não muda, porque já trabalha sobre a lista de itens da direita. `M.render()` não muda.

### 4. Larguras medidas

Larguras exibidas dos textos (C7), com o lado esquerdo típico `Opus 5.5 · high · manual` (24 colunas) e o longo `Sonnet 5.5 · xhigh · bypass permissions` (39), mais o `MIN_GAP` de 2. "Tela" é a menor largura de tela em que a janela `right` ou `left` com o padrão `0.40` (`floor(columns * 0.40)`) tem as colunas pedidas.

| Lado direito                                                                     | Largura | Janela (típico) | Tela (típico) | Janela (longo) | Tela (longo) |
| -------------------------------------------------------------------------------- | ------- | --------------- | ------------- | -------------- | ------------ |
| Antes desta feature: `5h 23% (14:30) · 7d 41% (Mon 09:00)`                       | 35      | 61              | 153           | 76             | 190          |
| Passo 1, 200k: `ctx 84k/200k (42%) · 5h 23% (14:30) · 7d 41% (Mon 09:00)`        | 56      | 82              | 205           | 97             | 243          |
| Passo 1, 1M: `ctx 84k/1M (8%) · 5h 23% (14:30) · 7d 41% (Mon 09:00)`             | 53      | 79              | 198           | 94             | 235          |
| Passo 2: `ctx 84k/200k (42%) · 5h 23% · 7d 41%`                                  | 36      | 62              | 155           | 77             | 193          |
| Passo 3: `ctx 42% · 5h 23% · 7d 41%`                                             | 25      | 51              | 128           | 66             | 165          |
| Passo 4: `ctx 42% · 5h 23%`                                                      | 16      | 42              | 105           | 57             | 143          |
| Passo 5: `ctx 42%`                                                               | 7       | 33              | 83            | 48             | 120          |
| Pior caso: `ctx 210k/200k (105%) · 5h 100% (Thu 01:30) · 7d 100% (Nov 26 09:00)` | 67      | 93              | 233           | 108            | 270          |

Para o README (regra 65 do status-interativo, medida de novo): com o padrão `0.40`, o status inteiro cabe a partir de cerca de **205 colunas de tela** (cerca de 198 com uma janela de 1M); de cerca de 155 a 204 colunas, só as horas de reset saem (passo 2). O padrão `0.40` não muda neste plano. As Tasks 4 e 5 confirmam as fronteiras da coluna "Janela (típico)" (82, 62, 51, 42 e 33, e uma coluna a menos em cada) com o código pronto.

### 5. Contratos internos antes e depois

| Função                                        | Antes                                                      | Depois                                                              |
| --------------------------------------------- | ---------------------------------------------------------- | ------------------------------------------------------------------- |
| `session_data.from_statusline(t)`             | `session_id`, `model`, `effort`, `rate_limits`, `vim_mode` | + `context` (`ClaudinhoContext\|nil`)                               |
| `session_data.context_window(t)`              | -                                                          | novo, puro                                                          |
| `session_data.same_context(a, b)`             | -                                                          | novo, puro                                                          |
| `session.data`                                | `session_id`, `model`, `effort`, `mode`                    | + `context`                                                         |
| `status.layout(...)`                          | `(left_width, usage, width, now)`                          | `(left_width, context, usage, width, now)`; único chamador: `build` |
| `status.format_tokens(n)`                     | -                                                          | novo, puro                                                          |
| `status.context_item(context, compact)`       | -                                                          | novo, puro                                                          |
| `status.build(data, usage, width, now, band)` | `data` com `model`, `effort`, `mode`                       | `data.context` também é lido; assinatura igual                      |

### 6. Segurança, privacidade, observabilidade e rollout

- **Segurança.** Nenhuma entrada nova: o dado vem do POST autenticado pelo token da aba, já decodificado; nenhum valor vira comando, caminho ou tecla. O texto do item só tem dígitos, `k`, `M`, `.`, `/`, `%`, parênteses e o rótulo, e o `%` é dobrado pelo `escape` de hoje.
- **Privacidade (regra 20).** O valor fica só em `session.data`, em memória; nenhum `logger`, arquivo ou lock file novo.
- **Observabilidade.** Nenhum log novo: o `render` roda a cada redraw, e o valor não vai para log (regra 20). Diagnóstico pelo próprio status e pelos testes.
- **Desempenho.** `format_tokens` e `context_item` são O(1); `layout` passa de 3 para 5 variantes, cada uma com um `strdisplaywidth` de até ~70 caracteres por redraw.
- **Rollout.** Sem flag (decisão do usuário: nenhuma opção nova). Reverter é reverter os commits da feature; nada persiste. Entra na release `0.5.0`.

### 7. Documentação

| Arquivo                                   | Mudança                                                                                                                                                                                                                                                                           |
| ----------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `README.md`, `README.en.md`               | Ver Task 6                                                                                                                                                                                                                                                                        |
| `CHANGELOG.md`                            | `## [Unreleased]`, em inglês: Added (o item de contexto) e Changed (a ordem de corte do lado direito)                                                                                                                                                                             |
| `ARCHITECTURE.md`                         | Item "Pure data modules": `session_data` lê também o `context_window`; item "Statusline POST flow": `apply_post` substitui `session.data.context` quando o POST traz o objeto                                                                                                     |
| `PROTOCOL.md`                             | Na linha do `POST /claudinho/statusline`: o corpo traz também `context_window`, o contexto da sessão                                                                                                                                                                              |
| `docs/features/status-interativo/plan.md` | Linha de cabeçalho e adendo datado: as regras 39 e 40 (o lado direito começa pelo contexto da aba), 58 e 61 (a ordem de corte passa a ser a da regra 21 deste plano, também com `laststatus=3`) e a estimativa da regra 65 (cerca de 205 colunas, seção 4) mudam por esta feature |
| `docs/features/status-interativo/spec.md` | Linha de cabeçalho datada: a seção 5 "Largura" e a tabela de variantes dão lugar à seção 3 desta spec                                                                                                                                                                             |

`CLAUDE.md` não muda: nenhum módulo novo, e as descrições de `sources/session_data.lua` e `ui/status.lua` continuam certas.

## Alternatives considered

| Ponto                                     | Alternativa                                                            | Por que não                                                                                                                                                                          |
| ----------------------------------------- | ---------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Onde guardar o contexto                   | Fora de `session.data` (`session.context`, como `vim_mode`)            | O contexto é status da aba, como modelo e esforço: o `build` já recebe `data`, a aba encerrada e o `restart` já o mantêm sem código novo. `vim_mode` fica fora porque não é mostrado |
| Onde guardar o contexto                   | Um módulo único como `usage.lua`                                       | O contexto é da sessão, não da conta (regra 14); um módulo à parte só repetiria o registro de abas                                                                                   |
| Mescla do POST                            | Campo a campo, como `model` e `effort` (o que falta mantém o anterior) | Recusada pela regra 15: um `used_percentage` `null` depois de um `/compact` deixaria o percentual velho na tela                                                                      |
| `context_window: {}` no decoder sem marca | Tratar `{}` sem metatable como objeto                                  | `{}` sem marca é indistinguível de `[]` em Lua (C6); a regra de `rate_limits` já decidiu "sem marca, ausente". No Neovim real, `{}` sempre vem marcado                               |
| Assinatura de `layout`                    | `context` como último argumento, para não mexer nos testes atuais      | A ordem dos argumentos segue a ordem dos itens na tela; o único chamador é o `build`, e os testes de `layout` são atualizados na mesma task                                          |
| Ordem de corte                            | Contexto compacto antes de as horas saírem                             | Contra a regra 21 (decisão do usuário): as horas saem primeiro                                                                                                                       |
| Abreviação                                | `string.format("%.1fM", ...)`                                          | O `%f` segue o `LC_NUMERIC` do processo; a regra 5 pede sempre o ponto. A aritmética inteira também evita o erro de arredondamento de `x.x5` em ponto flutuante                      |
| Plausibilidade dos tokens                 | Sem teto, só finito e não negativo                                     | Um número absurdo (ex.: `1e300`) daria um texto enorme e empurraria os limites de uso para fora; `1e9` é mil vezes a maior janela de hoje e ainda cabe em `1000M`                    |
| Cor sem percentual                        | Calcular a cor de `tokens / size`                                      | Proibido pela regra 8 (o plugin nunca calcula)                                                                                                                                       |

## Trade-offs

- **Status inteiro mais largo.** Com o padrão `0.40`, o status inteiro passa de cerca de 155 para cerca de 205 colunas de tela; entre as duas, saem só as horas de reset. Ganha-se o contexto sempre à vista, até a janela mais estreita (passo 5). O padrão não muda neste plano.
- **`ctx 1M` no começo.** Os modelos padrão do 2.1.335 começam sem percentual e com 1M (C1, C2): `ctx 1M` até a primeira resposta. É o que o Claude informa; o plugin não estima (regra 8).
- **Valor parado entre POSTs.** Uma tool longa, um `/clear` (C4) ou uma sessão ociosa deixam o último valor. É o mesmo dado de qualquer `statusLine`; vai para **Limitações**.
- **Grupos compartilhados.** `ClaudinhoUsageWarn` e `ClaudinhoUsageError` colorem contexto e uso juntos (decisão do usuário).
- **`same_context` por igualdade exata.** Um POST com o mesmo valor não redesenha; um com um decimal diferente que arredonda para o mesmo texto redesenha à toa. Custo de um redraw, sem efeito visível.

## Testing

### Suítes

`check`, `unit` e `format` em toda task de código; `integration` no 0.12.3 nas Tasks 5 e 8 (o 0.12.0 sob demanda, na 8); `all` no fim. Todas pelo `test-runner`. De dentro de um shell do Claude Code, sem `CLAUDE_CODE_SSE_PORT`, `CLAUDINHO_PORT` e `CLAUDINHO_TOKEN` (`env -u ...`).

### Fixtures novas (`tests/fixtures/claude/`)

Sem caminhos, `workspace` nem dados da conta; `session_id` no padrão das fixtures de hoje (`123e4567-e89b-12d3-a456-4266141740NN`).

| Arquivo                               | Conteúdo de `context_window` (e o resto)                                                                                                                                                                                               | Leitura esperada                                       |
| ------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------ |
| `statusline_context_start.json`       | A forma medida em C1 (`0`, `0`, `1000000`, `null`, `null`, `null`), com `model` Opus 5.5, `effort` `high`, `version` `2.1.335`, `exceeds_200k_tokens: false`                                                                           | `{ tokens = 0, size = 1000000 }` -> `ctx 1M`           |
| `statusline_context_200k.json`        | `total_input_tokens: 84000`, `total_output_tokens: 1200`, `context_window_size: 200000`, `used_percentage: 42`, `remaining_percentage: 58`, `current_usage` com os quatro campos; `model` Haiku 4.5; `rate_limits` com as duas janelas | `ctx 84k/200k (42%)`                                   |
| `statusline_context_1m.json`          | `612000`, `1000000`, `used_percentage: 61.2`                                                                                                                                                                                           | `ctx 612k/1M (61%)`                                    |
| `statusline_context_compact.json`     | Depois de um `/compact`, pela documentação: `total_input_tokens: 0`, `context_window_size: 200000`, `current_usage: null`, `used_percentage: null`                                                                                     | `ctx 200k`                                             |
| `statusline_context_empty.json`       | `"context_window": {}`                                                                                                                                                                                                                 | Substitui com nada válido (no Neovim real); item fora  |
| `statusline_context_null.json`        | `"context_window": null`                                                                                                                                                                                                               | Ausente                                                |
| `statusline_context_wrong_types.json` | `"total_input_tokens": "84000"`, `"context_window_size": -200000`, `"used_percentage": "42"`, mais `model` e `effort` válidos                                                                                                          | Contexto sem campo válido; `model` e `effort` intactos |

### Testes novos e alterados

| Arquivo                                              | Casos                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| ---------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `tests/unit/sources/session_data_spec.lua`           | `context_window`: cada fixture da tabela acima (o decoder leniente do teste não marca `{}`: a fixture vazia dá `nil` nele e `vim.empty_dict()` em linha dá `{}`, como no teste de `rate_limits`); `nil`, `vim.NIL`, `"x"`, `5`, `true`, `{ 1, 2 }` e `{}` sem marca dão `nil`; cada campo com `NaN`, `math.huge`, `-math.huge`, `-1`, string, booleano e tabela dá `nil` só nele; `size = 0` inválido e `tokens = 0`, `percent = 0` válidos; `percent` `1000` válido e `1000.5` inválido; `tokens` e `size` `1e9` válidos e `1e9 + 1` inválidos; decimais como vieram (`61.2`, `84500.5`); `current_usage`, `remaining_percentage`, `total_output_tokens` e `exceeds_200k_tokens` não aparecem no resultado. `from_statusline`: `context` presente com as fixtures e `nil` sem `context_window`; um `context_window` inválido não muda `session_id`, `model`, `effort`, `rate_limits` e `vim_mode`. `same_context`: `nil`/`nil`, `nil`/tabela, iguais, cada campo diferente, `nil` contra número                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `tests/unit/session_spec.lua`                        | `on_post("statusline", ...)` com `context_window`: `session.data.context` recebe o valor e `on_change` é chamado; o mesmo valor de novo: nenhum `on_change`; um POST sem `context_window`, com `null`, `[]` ou `"x"`: o valor fica; um POST com percentual depois de outro sem: o valor inteiro troca, e `{ tokens, size }` sem `percent` substitui um valor com `percent` (regra 15); POST de hook: o valor fica; o POST com contexto também mescla modelo e uso como hoje; `restart` de uma aba encerrada: `session.data.context` continua o mesmo até o primeiro POST do processo novo, que o substitui; `closing`: nada muda                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `tests/unit/ui/status_spec.lua`                      | `format_tokens`: cada exemplo da regra 5 e do critério "Abreviação" (`0`, `532`, `999`, `1000`, `84499`, `84500`, `200000`, `999499`, `999500`, `1000000`, `1049999`, `1050000`, `1200000`, `12345678`, `1e9`), `999.4` -> `999`, `999.5` -> `1k`; nenhum resultado com `,`. `context_item`: cada linha da tabela da seção 3 nas duas formas; `percent` `41.5` -> `42%`, `79.4` sem cor, `79.5` e `80` em `ClaudinhoUsageWarn`, `94` em aviso, `94.5`, `95` e `100` em `ClaudinhoUsageError`, `105` em erro (`ctx 210k/200k (105%)`); `ctx 200k` sem `level`; `nil` e `{}` dão `nil`. `layout`: com `left_width = 24`, o contexto `{ tokens = 84000, size = 200000, percent = 42 }` e o uso `5h 23%`/`7d 41%` com `resets_at` escolhidos para dar `HH:MM` no `5h` e `Ddd HH:MM` no `7d` (14 e 18 colunas, como na seção 4): larguras 82, 81, 62, 61, 51, 50, 42, 41, 33 e 32 dão os passos 1, 2, 2, 3, 3, 4, 4, 5, 5 e 6; sem contexto, os casos de hoje com `nil` no segundo argumento; sem uso: completo, compacto, nada; `ctx 200k` nos passos 3 a 5 e fora no 6; só `7d` presente: `ctx 42% · 7d 41%` no passo 4. `build`: `ctx` antes de `5h` com `·`; sem contexto, o lado direito começa no `5h` sem separador sobrando; só contexto; `%$ClaudinhoUsageWarn$ctx 84k/200k (84%%)%*` com o separador fora do grupo; nenhum `@v:lua` no lado direito; com `band` (`laststatus=3`), o passo escolhido por `band.width` e o contexto terminando na borda direita da faixa; sem dado, sem contexto e sem uso: `""` |
| `tests/integration/criteria_context_spec.lua` (novo) | Real Neovim, stub de TUI, POSTs reais pelo `tests/helpers/http_post` (decoder real): fixture `200k` + uso: a direita é `ctx 84k/200k (42%) · 5h ... · 7d ...` e o lado esquerdo não muda; em até 1 s depois do POST. Duas abas (`200k` e `1m`): trocar de aba troca `/200k` e `/1M` no mesmo redraw e o uso é o mesmo nas duas. POST na aba em segundo plano: a ativa não muda; ao ativar a outra, o valor novo já está lá. `compact` depois de `200k`: `ctx 200k`. `empty` depois de `200k`: o item sai. `null` e um POST sem `context_window` depois de `200k`: o valor fica. Aba nova antes do POST: sem item, a direita começa no `5h`. Aba encerrada (o stub sai): o último contexto e a cor dele ficam. `tab-close` e `new`: sem item. Cores, por `nvim_eval_statusline(..., { highlights = true })`: `percent` 84 em `ClaudinhoUsageWarn` e 96 em `ClaudinhoUsageError` só nas colunas do item, separador sem grupo. Janela estreita com `laststatus=2`: `nvim_win_set_width` nas larguras da seção 4 dá os seis passos na ordem, e o lado esquerdo nunca é cortado; o mesmo com `laststatus=3` e o foco no Claude, pela largura da janela, com `columns = 220`, e o contexto dentro das colunas da janela                                                                                                                                                                                                                                                                                                   |
| `tests/integration/status_click_spec.lua`            | Clique esquerdo, direito e do meio sobre o item de contexto: nada é enviado à TUI e o modo não muda, como no teste de hoje do uso                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |

`tests/integration/criteria_status_spec.lua` não muda: os POSTs dele não têm `context_window`, então os testes de corte de hoje continuam valendo como a regressão "sem contexto, a ordem de hoje" (regra 23).

### Regras do plano e testes

| Regras  | Testes                                                                                                                           |
| ------- | -------------------------------------------------------------------------------------------------------------------------------- |
| 1, 2    | `status_spec` (`build`: ordem, rótulo, separador, item ausente); `criteria_context_spec` (lado direito completo, esquerdo igual) |
| 3       | `session_data_spec` (campos lidos e ignorados)                                                                                   |
| 4, 5    | `status_spec` (`context_item` com decimais e acima de 100; `format_tokens`)                                                      |
| 6, 7    | `status_spec` (tabela do item); `session_data_spec` (validade por campo); `criteria_context_spec` (`ctx 1M` e `ctx 200k` reais)  |
| 8       | `status_spec` (`210k/200k (105%)`, tokens sem percentual dão só o máximo)                                                        |
| 9       | `session_data_spec` (tipos, negativos, `NaN`, infinito, limites); `from_statusline` com contexto inválido e o resto intacto      |
| 10      | `status_spec` (sem região à direita); `status_click_spec` (clique sobre o item)                                                  |
| 11      | Nenhum teste novo: `config_spec` e `tabbar_spec` passam sem mudança                                                              |
| 12, 13  | `status_spec` (níveis, grupo só no item, `ctx 200k` sem cor); `criteria_context_spec` (grupos por coluna)                        |
| 14, 16  | `session_spec` (só a sessão do POST); `criteria_context_spec` (duas abas, segundo plano, troca no mesmo redraw)                  |
| 15      | `session_spec` (substituição inteira, ausente mantém); `criteria_context_spec` (`compact`, `empty`, `null` com o decoder real)   |
| 17      | `status_spec` (sem contexto); `criteria_context_spec` (aba nova sem POST)                                                        |
| 18      | `criteria_context_spec` (aba encerrada)                                                                                          |
| 19      | `session_spec` (`restart` mantém até o POST)                                                                                     |
| 20      | `criteria_context_spec` (`tab-close` e `new`); comando de critério (nenhuma escrita nem log nos módulos)                         |
| 21 a 23 | `status_spec` (`layout` nas larguras da seção 4, passos pulados); `criteria_context_spec` (janela estreita)                      |
| 24      | `status_spec` (`build` com `band`); `criteria_context_spec` (`laststatus=3`)                                                     |

## Implementation order

Stacks fora da lista do template, como nas features anteriores: `test-runner` para medição e gate, `docs-writer` para docs, `usuário` para o que nenhum agente executa. Nenhuma task faz commit até a Task 9.

### Task 1 - Linha de base de testes e cobertura

- **Stack:** test-runner (sem código)
- **Files:** nenhum arquivo do repo (os números vão para `log.md`, escrito pelo `/implement`)
- **Depends on:** -
- **Done when:** o `log.md` registra, sobre o `HEAD` e com `BUSTED_SEED=12345 CI=true`: totais do `unit` (sucessos, falhas, erros, pendentes) e o tempo; warnings do `check`; cobertura total e por arquivo de `lua/claudinho/`; totais do `integration` no 0.12.3; `claude --version`
- **Status:** done

### Task 2 - `context_window` no JSON da statusline

- **Stack:** lua
- **Files:** `lua/claudinho/sources/session_data.lua`, `lua/claudinho/types.lua`, `tests/unit/sources/session_data_spec.lua`, `tests/fixtures/claude/statusline_context_*.json`
- **Depends on:** Task 1
- **Done when:** a seção 1 está aplicada: `context_window`, `same_context` e `MAX_TOKENS`, `from_statusline` com `context`, `ClaudinhoContext` e o campo em `ClaudinhoStatuslineData`; as sete fixtures existem com o conteúdo da tabela de fixtures, sem travessão nem dado pessoal; os casos de `session_data_spec` da seção Testing passam; `check`, `unit` e `format` verdes
- **Status:** done

### Task 3 - Valor por aba no POST de statusline

- **Stack:** lua
- **Files:** `lua/claudinho/session.lua`, `lua/claudinho/types.lua`, `tests/unit/session_spec.lua`
- **Depends on:** Task 2
- **Done when:** a seção 2 está aplicada: `apply_post` guarda `session.data.context` só num POST de statusline com `context`, substitui o valor inteiro, chama `on_change` só quando `same_context` diz que mudou, e nada mais em `session.lua` muda; `ClaudinhoSession.data` tem `context?`; os casos de `session_spec` da seção Testing passam; `check`, `unit` e `format` verdes
- **Status:** done

### Task 4 - Statusline: item, abreviação, cores e ordem de corte

- **Stack:** lua
- **Files:** `lua/claudinho/ui/status.lua`, `lua/claudinho/types.lua`, `tests/unit/ui/status_spec.lua`
- **Depends on:** Task 2
- **Done when:** a seção 3 está aplicada: `CONTEXT_LABEL`, `format_tokens` (só aritmética inteira e `%d`), `context_item` pela tabela, `layout(left_width, context, usage, width, now)` com os seis passos, `build` lendo `data.context`, `render` sem mudança; `ClaudinhoUsageItem` renomeado para `ClaudinhoRightItem` em todo o código; os testes de `layout` de hoje adaptados à assinatura nova com `nil` no contexto e com o mesmo resultado; as fronteiras da seção 4 (82 a 32) passam; os casos de `status_spec` da seção Testing passam; `check`, `unit` e `format` verdes
- **Status:** done

### Task 5 - Critérios de integração

- **Stack:** lua
- **Files:** `tests/integration/criteria_context_spec.lua`, `tests/integration/status_click_spec.lua`, `tests/helpers/tui_child.lua`
- **Depends on:** Task 3, Task 4
- **Done when:** `criteria_context_spec` cobre os casos da seção Testing com as fixtures da Task 2 enviadas por POST real; o teste do clique sobre o item de contexto está em `status_click_spec`; `criteria_status_spec` passa sem mudança; `tui_child.lua` só muda se um caso precisar de um passo novo do filho (registrado no log); `criteria_context_spec` roda em menos de 40 s; `integration` verde no 0.12.3; `check` e `format` verdes
- **Status:** done

### Task 6 - README.md e README.en.md

- **Stack:** docs-writer
- **Files:** `README.md`, `README.en.md`
- **Depends on:** Task 5
- **Done when:** nas duas línguas, com as mesmas seções: o parágrafo da statusline em "Abas, winbar e statusline" diz que a direita mostra o contexto da aba ativa e os limites de uso da conta; uma subseção do contexto antes de "Limites de uso", com o formato `ctx 84k/200k (42%)`, de onde vem cada número (`total_input_tokens`, `context_window_size`, `used_percentage` do JSON da statusline do Claude), a abreviação (tabela da regra 5, com o ponto como separador), `ctx 1M` ou `ctx 200k` antes da primeira resposta e depois de um `/compact`, `ctx 0/200k (0%)`, que o contexto é por aba e o uso é da conta, que os grupos `ClaudinhoUsageWarn` e `ClaudinhoUsageError` (80% e 95%) colorem também o contexto, que ele não é clicável; o item **Janela estreita** com a ordem nova (horas, contexto compacto `ctx 42%`, `7d`, `5h`, contexto) e "com o padrão de 0.40, o status inteiro cabe a partir de cerca de 205 colunas de tela; de cerca de 155 a 204, só as horas de reset saem"; **Limitações** com: o contexto só muda quando o Claude roda a statusline (mensagem nova, fim de `/compact`, troca de modo ou de modelo), então fica parado durante uma tool longa e depois de um `/clear` até o próximo evento; depois de um `/compact` pode aparecer só o máximo até a próxima resposta; abas sem a statusline do plugin (`disableAllHooks`, `--safe-mode`) não mostram contexto; sem travessão; `format` verde
- **Status:** done

### Task 7 - CHANGELOG, ARCHITECTURE, PROTOCOL e adendo do status-interativo

- **Stack:** docs-writer
- **Files:** `CHANGELOG.md`, `ARCHITECTURE.md`, `PROTOCOL.md`, `docs/features/status-interativo/plan.md`, `docs/features/status-interativo/spec.md`
- **Depends on:** Task 5
- **Done when:** `## [Unreleased]` tem, em inglês, Added (the context window of the active tab at the right of the Claude window statusline, before the usage limits: `ctx 84k/200k (42%)`, per tab, `k`/`M` abbreviation, the maximum alone before the first answer, colored by `ClaudinhoUsageWarn` and `ClaudinhoUsageError`) e Changed (narrow window order: the reset times, then the context goes compact, then `7d`, then `5h`, then the context; the full status now needs about 205 screen columns at the 0.40 default); `ARCHITECTURE.md` e `PROTOCOL.md` como a seção 7; o plano do status-interativo ganha a linha de cabeçalho e o adendo datado que aponta as regras 39, 40, 58, 61 e a estimativa da 65 mudadas por esta feature, como o adendo de 2026-11-18 da base-ui; a spec do status-interativo ganha a linha de cabeçalho datada da seção 7; sem travessão; `format` verde
- **Status:** done

### Task 8 - Verificação final e medição

- **Stack:** test-runner (sem código), com o roteiro manual feito pelo usuário
- **Files:** nenhum arquivo do repo (resultados no `log.md`)
- **Depends on:** Task 6, Task 7
- **Done when:** `all` verde; `integration` verde no 0.12.3 e no 0.12.0 (sob demanda), com o plenary no SHA do CI; o log tem a tabela antes/depois (testes, cobertura total e por arquivo) explicando cada diferença; `claude --version` da entrega registrado e, se for outro que 2.1.335, C1 a C3 refeitas; os comandos de critério da Verification sem achado; o usuário fez o roteiro manual e o resultado de cada passo está no log, inclusive o que o item mostrou depois de uma resposta e de um `/compact`; `git status docs/backlog` sem entrada nova
- **Status:** pending

### Task 9 - Fechamento: release 0.5.0

- **Stack:** usuário (a sessão principal só roda cada comando com autorização explícita no momento)
- **Files:** `docs/features/contexto-no-status/plan.md`, `docs/features/contexto-no-status/spec.md`, `docs/features/README.md`, `VERSION`, `CHANGELOG.md`
- **Depends on:** Task 8
- **Done when:** o trabalho da feature está commitado no `main` com autorização do usuário; plano e spec em `Implemented` e o Index atualizado, também commitados; `mise run release minor --dry-run` mostra `0.5.0`; `mise run release minor` gravou `0.5.0`, fez o commit `chore(release): 0.5.0` e criou a tag local `v0.5.0`; o push fica com o usuário
- **Status:** pending

## Verification

### Suítes ao fim

`check`, `unit`, `format`, `integration` (0.12.3, e 0.12.0 sob demanda: `mise exec neovim@0.12.0 -- ./scripts/run_integration_tests_individually.sh`) e `all`, pelo `test-runner`. De dentro de um shell do Claude Code, sem `CLAUDE_CODE_SSE_PORT`, `CLAUDINHO_PORT` e `CLAUDINHO_TOKEN` (`env -u ...`).

### Comandos de critério (sessão principal, só leitura)

```sh
# O contexto nunca vai para disco nem para log (regra 20)
rg -n "io.open|fs_open|writefile|logger\." lua/claudinho/sources/session_data.lua lua/claudinho/ui/status.lua
rg -n "context" lua/claudinho/session.lua lua/claudinho/sessions.lua lua/claudinho/sources/relay.lua lua/claudinho/lockfile.lua
# A abreviação não depende do locale (sem %f nem %g)
rg -n "%[0-9.]*[fg]" lua/claudinho/ui/status.lua
# Travessão nas docs, no código e nos testes
rg -n "\x{2014}" README.md README.en.md CHANGELOG.md ARCHITECTURE.md PROTOCOL.md lua tests docs/features/contexto-no-status docs/features/status-interativo
```

O segundo comando só pode achar o `apply_post` da seção 2.

### Roteiro manual do usuário

No Neovim 0.12.3 do mise, com o `claude` real e a config de uso diário. Os nomes de modelo são os do 2.1.335 (C2). Cada resultado vai para o log da Task 8.

1. `:Claudinho`: antes do primeiro prompt, a direita mostra `ctx 1M`, na cor normal, antes de `5h` e `7d` (se a conta já tiver o uso); o lado esquerdo é o de sempre.
2. Um prompt curto (ex.: `oi`): em até 1 s depois da resposta, `ctx <n>k/1M (<p>%)`; conferir os números com `/context` (o `/context` pode mostrar um pouco mais, como a documentação avisa). Anotar os números mostrados.
3. `:Claudinho new --model claude-haiku-4-5` e um prompt curto nela: `/200k`. Alternar entre as duas abas: cada uma mostra o seu (`/1M` e `/200k`) no mesmo redraw, e `5h`/`7d` são os mesmos nas duas.
4. Com a aba 1 ativa, um prompt na aba 2 sem ativá-la (ou ativá-la, mandar um prompt longo e voltar à 1 antes do fim): o item da aba 1 não muda; ao ativar a 2, o valor novo já está lá.
5. Na aba de Haiku, `/model opus` na TUI: o máximo passa a `1M` sem outro prompt (C3). No fim, `/model` de volta ao seu modelo padrão.
6. `/compact` numa conversa com algumas respostas: ao terminar, o item mostra `ctx 200k`/`ctx 1M` (percentual `null`) ou os números novos; anotar qual. `/clear`: o item fica com o valor de antes até a próxima resposta ou troca de modo (C4).
7. Cores: com `:hi link ClaudinhoUsageWarn Error` (ou numa conversa acima de 80%), o item `ctx` inteiro muda de cor, o `·` não; `:hi ClaudinhoUsageWarn guifg=#ff00ff` dentro de um `ColorScheme` e `:colorscheme` de novo: a sua cor vale para o contexto e para o uso. Tema claro e escuro.
8. Janela estreita, layout `right`, com `laststatus=2`, na aba de Haiku com uso à vista: `:vertical resize 100` e depois de 2 em 2 colunas até 30. O lado direito passa, na ordem, por: completo; sem as horas; `ctx <p>%` com o uso sem horas; sem `7d`; só `ctx <p>%`; vazio. O lado esquerdo nunca é cortado por causa dele. Anotar a largura de cada troca (a seção 4 dá 82, 62, 51, 42 e 33 para um lado esquerdo de 24 colunas e o item `ctx 84k/200k (42%)`; com outros textos, as fronteiras andam junto). O mesmo com `:set laststatus=3` e o foco no Claude: o status fica nas colunas da janela do Claude.
9. Sem `window.right.width` na config: numa tela de cerca de 205 colunas o status inteiro cabe; anotar a largura da tela.
10. Clique esquerdo, direito e do meio sobre o item `ctx`: nada acontece (com o foco no terminal, o modo terminal sai, como num clique sobre o uso).
11. `/exit` numa aba: `[exited]` com o último contexto e a cor dele. `:Claudinho tab-restart`: o contexto antigo fica até o primeiro status da sessão retomada, que o troca (anotar se o primeiro POST de um resume já traz o percentual).
12. `:Claudinho tab-close` e `:Claudinho new`: a aba nova começa sem o item. `:Claudinho new --safe-mode`: nunca há item de contexto nessa aba.
13. Uma conta sem assinatura, se houver à mão (chave de API): só o contexto à direita; numa janela estreita, ele fica compacto e depois sai.

## Open questions

Nenhuma em aberto. Decidida pelo usuário em 2026-12-03, ao aprovar o plano:

| #   | Pergunta                                                                       | Decisão                                                                            | Onde está nesta spec                                              |
| --- | ------------------------------------------------------------------------------ | ---------------------------------------------------------------------------------- | ----------------------------------------------------------------- |
| 1   | No passo 3 da regra 21, o que acontece com `ctx 200k` (máximo sem percentual)? | Opção (a): fica `ctx 200k`, como está, e só sai no passo 6 (regra 22 como escrita) | Seção 3 (tabela do item, coluna `compact`), `status_spec`, Task 4 |
