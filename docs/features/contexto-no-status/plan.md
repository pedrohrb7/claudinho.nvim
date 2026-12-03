# Contexto no status: tamanho e uso da janela de contexto na statusline

- **Date:** 2026-12-03
- **Status:** Approved (2026-12-03, ao pedir a spec, com as premissas P1 a P4 como escritas; a pergunta em aberto 1 foi decidida pela opção (a), ver [Open questions da spec](spec.md#open-questions))
- **Spec:** [spec.md](spec.md)
- **Decisões do usuário (2026-12-03, discovery):** feature pequena e própria, antes dos [Perfis de aba](../perfis-de-aba/plan.md) (que ficam em Draft, parados); a "% de contexto" sai do Painel de informações. Formato `ctx 84k/200k (42%)`, primeiro item à direita, antes dos limites de uso, sem clique, por aba; ordem de corte com o contexto por último; sem os números, só o máximo (`ctx 200k`); cores e grupos dos limites de uso; abreviação `k`/`M`; winbar sem mudança; nenhuma opção nova no `setup`. As decisões estão nas regras 1 a 24; o que os planos anteriores não decidiram segue a convenção existente e está nas [Premissas](#premissas-convenção-existente).

## Goal

Quem trabalha numa aba do Claude vê, sem sair do Neovim e sem rodar `/context`, quanto da janela de contexto daquela sessão já está ocupado e qual é o tamanho máximo dela: `ctx 84k/200k (42%)` na ponta direita da statusline da janela do Claude, antes dos limites de uso, com cor de aviso perto do limite. Com isso o usuário decide a hora de um `/compact` ou de uma aba nova antes de o Claude compactar sozinho.

Critérios de sucesso, todos verificáveis na máquina do usuário (Claude Code na versão instalada na entrega, registrada no log):

| Critério             | Como medir                                                                                                                                                                                                                                         |
| -------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Contexto à vista     | Depois da primeira resposta da sessão: em até 1 s após o POST de statusline, a direita mostra `ctx <usado>/<máximo> (<n>%)` antes de `5h` e `7d`, com os números do `context_window` do JSON (abreviados e arredondados); o lado esquerdo não muda |
| Por aba              | Com 2 abas, uma num modelo de 200k e outra num de 1M (ex.: `:Claudinho new --model opus[1m]`): trocar de aba troca o contexto no mesmo redraw (`/200k` e `/1M`), e os limites de uso continuam iguais nas duas                                     |
| Aba em segundo plano | Um prompt numa aba em segundo plano muda o contexto dela; ao ser ativada, ela já mostra o valor novo, e a aba que estava ativa não muda enquanto isso                                                                                              |
| Início e `/compact`  | Fixtures de JSON: `used_percentage` `null` mostra `ctx 200k`; `0` com `total_input_tokens` `0` mostra `ctx 0/200k (0%)`; JSON sem `context_window` mantém o valor anterior                                                                         |
| Abreviação           | Fixtures: `0`, `532`, `999`, `1000` -> `1k`, `84499` -> `84k`, `84500` -> `85k`, `999499` -> `999k`, `999500` -> `1M`, `1000000` -> `1M`, `1049999` -> `1M`, `1050000` -> `1.1M`, `1200000` -> `1.2M` (regra 5)                                    |
| Cores                | Fixtures: 79% sem cor própria; 79,5% e 80% em `ClaudinhoUsageWarn`; 94% em `ClaudinhoUsageWarn`; 95% e 100% em `ClaudinhoUsageError`; `ctx 200k` (sem percentual) sem cor própria; com o usuário definindo os dois grupos, vale a cor dele         |
| Janela estreita      | Fixtures de largura: o lado direito passa pelos seis passos da regra 21, na ordem, e o lado esquerdo nunca é cortado; o mesmo com `laststatus=3`, pela largura da janela do Claude                                                                 |
| Sem lixo             | JSON com `context_window` ausente, `null`, vazio ou com campos de tipo errado: nenhum erro, nenhum separador sobrando, nada errado no resto do status                                                                                              |
| Entrega fechada      | `mise run all` verde, README (pt e en) e `CHANGELOG.md` atualizados, adendo no [status-interativo](../status-interativo/plan.md), nenhuma entrada nova em `docs/backlog/` e a release da próxima minor (`mise run release minor`)                  |

## Context

O roadmap do [PRD](../../PRD.md) pôs esta feature na ordem 5, antes dos Perfis de aba, como parte da Fase 3 (Painel de informações). A "% de contexto" estava na lista de ideias do Painel; o usuário a tirou de lá para entregá-la sozinha, pequena, porque é o dado que ele mais consulta durante uma sessão longa.

O dado já chega ao plugin. Cada aba roda `claude --settings <arquivo>`, e a `statusLine` desse arquivo é o relay do plugin, que manda o JSON inteiro ao servidor da aba (regras 53 e 55 da [base-ui](../base-ui/plan.md)). Hoje `from_statusline` (`lua/claudinho/sources/session_data.lua`) guarda só `session_id`, modelo, esforço, limites de uso e modo vim; `apply_post` (`lua/claudinho/session.lua`) junta isso à aba; `ui/status.lua` desenha modelo · esforço · modo à esquerda e os limites de uso à direita, com a ordem de corte da regra 58 do [status-interativo](../status-interativo/plan.md).

O que a documentação do Claude Code diz ([Status line](https://code.claude.com/docs/en/statusline), seções "Available data", "Context window fields" e "When the status line updates"):

| Fato                                                                                                                                                                               | Consequência                                                                                  |
| ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------- |
| `context_window.total_input_tokens` é o que está no contexto agora: `input_tokens` + `cache_creation_input_tokens` + `cache_read_input_tokens` da resposta mais recente            | É o "usado" do item; a mesma base do `used_percentage`                                        |
| `context_window.used_percentage` é calculado só com os tokens de entrada, a mesma soma acima                                                                                       | Usado e percentual concordam; o plugin não precisa calcular nada                              |
| `context_window.context_window_size` é o tamanho máximo configurado (200k, ou 1M num modelo de contexto estendido)                                                                 | É o "máximo" do item                                                                          |
| `total_input_tokens` e `total_output_tokens` são `0` antes da primeira resposta; `used_percentage` e `remaining_percentage` podem ser `null` no começo da sessão                   | Sem percentual, o item mostra só o máximo (regra 6)                                           |
| `current_usage` é `null` antes da primeira resposta, e `null` ou zeros depois de um `/compact` até a próxima chamada                                                               | Depois de um `/compact`, o item mostra o que o JSON trouxer; o plugin não usa `current_usage` |
| `exceeds_200k_tokens` (no topo do JSON) é um limite fixo de 200k, qualquer que seja o tamanho da janela                                                                            | Ignorado                                                                                      |
| O comando de statusline roda no início da sessão (inclusive num resume), a cada mensagem nova do assistente, ao fim de um `/compact`, a cada troca de modo; com debounce de 300 ms | O contexto muda nesses momentos; entre eles, fica no último valor (limitação no README)       |

Relação com o roadmap do PRD:

| Fase / área do PRD        | Item                                                                 | Neste plano                               |
| ------------------------- | -------------------------------------------------------------------- | ----------------------------------------- |
| 3 · Painel de informações | Tamanho máximo e uso da janela de contexto da aba ativa              | Dentro, na statusline da janela do Claude |
| 3 · Painel de informações | Estado ao vivo, custo, arquivos editados, aviso quando o Claude para | Fora (feature Painel de informações)      |

## Scope

**In scope:**

- O item de contexto na statusline da janela do Claude: formato, abreviação, percentual, cores, posição à direita antes dos limites de uso, valor por aba e ordem de corte nova do lado direito (regras 1 a 24).
- Ler `context_window.total_input_tokens`, `context_window_size` e `used_percentage` do JSON de statusline que já chega.
- Adendo no [status-interativo](../status-interativo/plan.md) apontando as regras que mudam: 39 e 40 (o lado direito ganha o contexto como primeiro item), 58 e 61 (ordem de corte nova, regra 21 deste plano); e a linha do README sobre "o status inteiro cabe a partir de cerca de 155 colunas" (regra 65 de lá), que a spec mede de novo.
- README (pt e en): a seção da statusline e dos limites de uso, com o item de contexto, os casos `ctx 200k` e `ctx 0/200k (0%)`, a abreviação, as cores e a ordem de corte nova; **Limitações**; `CHANGELOG.md`.
- Testes com fixtures de JSON de statusline com e sem `context_window`, com `used_percentage` `null`, com janela de 1M e com campos de tipo errado.

**Out of scope:**

- `total_output_tokens`, `remaining_percentage`, `current_usage` (e a divisão por cache), `exceeds_200k_tokens`, `prompt_cache`, custo e qualquer outro campo do JSON.
- O contexto na barra de abas (winbar): ela não muda (decisão do usuário).
- Clique no item de contexto, e qualquer tecla para a TUI a partir dele (ex.: `/context`, `/compact`).
- Opção na config para esconder o item, mudar o formato, a abreviação ou os limites de cor (decisão do usuário: o item segue a regra dos outros).
- Grupos de destaque próprios do contexto: ele usa `ClaudinhoUsageWarn` e `ClaudinhoUsageError` (regra 12).
- Avisos ou notificações quando o contexto passa de um limite, e qualquer ação automática (compactar, abrir aba).
- Calcular ou estimar o contexto a partir de outros campos, da TUI ou do `/context`.
- Guardar o contexto em disco ou entre reinícios do Neovim.
- O resto do Painel de informações.

## Business rules

Os textos que o plugin mostra saem em inglês (adendo de idioma da base-ui). As regras 39 a 58 do status-interativo continuam valendo para os limites de uso, exceto onde este plano diz o contrário (regras 1 e 21).

### Onde e como aparece

1. A statusline da janela do Claude ganha, à direita, o contexto da aba ativa como primeiro item, antes dos limites de uso: `ctx <usado>/<máximo> (<n>%)`. A ordem do lado direito passa a ser contexto, `5h`, `7d`, separados por `·`. Exemplo: `Opus 5.5 · high · manual` à esquerda e `ctx 84k/200k (42%) · 5h 23% (14:30) · 7d 41% (Fri 09:00)` à direita. O lado esquerdo não muda (regra 6 do status-interativo).
2. O rótulo é `ctx`, seguido de um espaço. Um item ausente sai sem separador sobrando, como na regra 51 da base-ui e na regra 40 do status-interativo.
3. Usado é `context_window.total_input_tokens` (tokens de entrada, com leitura e escrita de cache, a mesma base do `used_percentage`); máximo é `context_window.context_window_size`; o percentual é `context_window.used_percentage`. Nenhum outro campo entra no item.
4. Percentual: o `used_percentage` arredondado ao inteiro mais próximo, com meio para cima, como os limites de uso (regra 43 do status-interativo): `41.5` vira `42%`, `79.4` vira `79%`. Um valor acima de 100 aparece arredondado, como vem.
5. Usado e máximo saem abreviados pela mesma regra:

| Tokens             | Formato                                                 | Exemplos                                                                      |
| ------------------ | ------------------------------------------------------- | ----------------------------------------------------------------------------- |
| Menos de 1.000     | O número inteiro                                        | `0`, `532`, `999`                                                             |
| De 1.000 a 999.499 | Milhares arredondados ao inteiro, meio para cima, e `k` | `1000` -> `1k`, `84499` -> `84k`, `84500` -> `85k`, `200000` -> `200k`        |
| 999.500 ou mais    | Milhões com uma casa, meio para cima, e `M`; sem `.0`   | `999500` -> `1M`, `1000000` -> `1M`, `1050000` -> `1.1M`, `1200000` -> `1.2M` |

O separador decimal é sempre o ponto, sem depender do idioma do sistema. Exemplos do item inteiro: `ctx 84k/200k (42%)`, `ctx 612k/1M (61%)`.

6. O que o item mostra depende de quais campos são válidos (regra 9). "Com os números" quer dizer `used_percentage` válido:

| Máximo válido | Percentual válido | Usado válido | Mostrado                                          |
| ------------- | ----------------- | ------------ | ------------------------------------------------- |
| Sim           | Sim               | Sim          | `ctx 84k/200k (42%)`, inclusive `ctx 0/200k (0%)` |
| Sim           | Não               | Qualquer     | Só o máximo: `ctx 200k`                           |
| Sim           | Sim               | Não          | Só o percentual: `ctx 42%`                        |
| Não           | Sim               | Qualquer     | Só o percentual: `ctx 42%`                        |
| Não           | Não               | Qualquer     | O item fica fora                                  |

7. Com os números, o formato é sempre o completo, mesmo com tudo em zero (`ctx 0/200k (0%)`).
8. O plugin nunca calcula nem estima contexto: mostra só o que o JSON do Claude trouxe. Ele não calcula o percentual a partir dos tokens, não confere se usado, máximo e percentual concordam, e mostra um usado acima do máximo como veio (ex.: `ctx 210k/200k (105%)`).
9. Um campo vale quando é um número finito e não negativo; o máximo também precisa ser maior que zero. Um valor ausente, `null`, de outro tipo, negativo, `NaN` ou infinito conta como inválido. A spec pode pôr limites de plausibilidade (como o teto de 1000% dos limites de uso); um valor fora deles também conta como inválido. Nada disso gera erro nem afeta o lado esquerdo e os limites de uso (regra 54 da base-ui, regra 56 do status-interativo).
10. O item de contexto não é clicável. Clique esquerdo, direito, do meio e rolagem sobre ele não fazem nada, como nos limites de uso (regra 42 do status-interativo); as regras 1 a 5 de lá continuam valendo só para modelo, esforço e modo.
11. A barra de abas (winbar) não muda, e o `setup` não ganha opção nova: o item aparece quando há dado e encolhe quando falta espaço, como os outros (decisão do usuário).

### Cores

12. A cor do item segue o percentual mostrado, já arredondado, com os mesmos níveis e grupos dos limites de uso (regras 47 e 49 do status-interativo): menos de 80%, a cor normal da statusline; de 80% a 94%, `ClaudinhoUsageWarn`; 95% ou mais, `ClaudinhoUsageError`. Uma definição do usuário desses grupos vale também para o contexto.
13. A cor vale para o item inteiro (rótulo e números), também na forma compacta (regra 22). O separador `·` e o espaço ficam na cor normal, e o contexto e cada limite de uso têm a sua cor (ex.: `ctx` em aviso e `5h` sem cor própria). Sem percentual válido (`ctx 200k`), o item fica na cor normal.

### Um valor por aba

14. O contexto é da sessão, então cada aba guarda o seu, vindo só do POST de statusline da própria sessão (regra 37 da base-ui). Abas em segundo plano e com a janela escondida continuam atualizando o próprio valor.
15. Um POST de statusline com `context_window` (um objeto JSON) substitui o valor inteiro da aba pelo dele: um campo que falta nesse objeto fica inválido (regra 6), nunca com o valor de antes. Exemplo: depois de um `/compact`, um `used_percentage` `null` mostra `ctx 200k`, não o percentual antigo. Um POST sem `context_window`, ou com um `context_window` que não é objeto, não muda o valor (premissa P1).
16. O contexto muda no mesmo redraw da chegada do POST da aba ativa. Trocar de aba troca o contexto no mesmo redraw da troca (regra 52 da base-ui); os limites de uso não mudam com a troca (regra 51 do status-interativo).
17. Aba sem nenhum valor (iniciando antes do primeiro POST, ou sem a statusline do plugin: `disableAllHooks`, `--safe-mode`): o item fica fora e o lado direito começa no `5h`, sem separador sobrando. Sem contexto e sem limites de uso, o lado direito fica vazio; com os dois lados vazios, a statusline fica vazia (regra 54 do status-interativo).
18. Aba encerrada mantém o último contexto que teve, com a cor dele (regra 52 da base-ui).
19. `tab-restart` mantém o último contexto da aba até o primeiro POST do processo novo trazer `context_window`, como acontece hoje com modelo, esforço e modo (premissa P2).
20. O valor vive só na memória do Neovim: nunca vai para disco, log, lock file nem outra aba. Ele sai com a aba (`tab-close`, `kill-all`, saída do Neovim); uma aba nova começa sem valor (regra 17).

### Largura

21. Quando a statusline não cabe tudo, o lado direito encolhe nesta ordem, usando sempre o primeiro passo que cabe; o lado esquerdo nunca é cortado por causa do lado direito (regra 58 do status-interativo). Esta ordem substitui a das regras 58 e 61 de lá:

| Passo | O que muda                                                          | Lado direito (exemplo)                                     |
| ----- | ------------------------------------------------------------------- | ---------------------------------------------------------- |
| 1     | Tudo completo                                                       | `ctx 84k/200k (42%) · 5h 23% (14:30) · 7d 41% (Fri 09:00)` |
| 2     | Os limites de uso perdem as horas de reset                          | `ctx 84k/200k (42%) · 5h 23% · 7d 41%`                     |
| 3     | O contexto fica compacto (regra 22)                                 | `ctx 42% · 5h 23% · 7d 41%`                                |
| 4     | Sai o segundo item de uso (o `7d`); com um item de uso só, ele fica | `ctx 42% · 5h 23%`                                         |
| 5     | Sai o item de uso que sobrou                                        | `ctx 42%`                                                  |
| 6     | Sai o contexto: o lado direito fica vazio                           | (vazio)                                                    |

22. A forma compacta do contexto é `ctx <n>%`, na cor da regra 12. Sem percentual válido, o item `ctx 200k` fica como está no passo 3, por já ser curto (pergunta em aberto 1). As formas que já são só o percentual (regra 6) não mudam.
23. Os passos sem efeito são pulados: sem limites de uso (conta sem assinatura), a ordem fica contexto completo, contexto compacto, nada; sem contexto, fica a ordem de hoje dos limites de uso (horas, `7d`, `5h`).
24. Com `laststatus=3`, a largura é a da janela do Claude, não a da tela (regras 59 e 61 do status-interativo), e o contexto termina na borda direita dela junto com o resto do lado direito.

## Edge cases

| Situação                                                                                   | Comportamento esperado                                                                                                                                       |
| ------------------------------------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Sessão nova, primeiro POST antes da primeira resposta (`used_percentage` `null`)           | `ctx 200k` (regra 6); os números aparecem no POST da primeira resposta                                                                                       |
| Sessão nova com `used_percentage` `0` e `total_input_tokens` `0`                           | `ctx 0/200k (0%)` (regra 7)                                                                                                                                  |
| `/compact` termina                                                                         | O POST de fim de compactação substitui o valor (regra 15): com percentual, os números novos; com `used_percentage` `null`, `ctx 200k` até a próxima resposta |
| `/clear` (sessão nova na mesma aba)                                                        | O item mostra o que o próximo POST trouxer (regra 15); até ele chegar, o valor de antes. A spec mede se o `/clear` dispara a statusline                      |
| Troca para um modelo de janela maior pelo `/model` (ex.: `opus[1m]`)                       | O máximo muda no próximo POST que trouxer o tamanho novo (`ctx 210k/1M (21%)`); até lá, o valor de antes                                                     |
| Aba aberta com `:Claudinho new --model opus[1m]`                                           | `/1M` desde o primeiro POST com `context_window`                                                                                                             |
| Usado acima do máximo, ou percentual acima de 100                                          | Mostrado como veio (`ctx 210k/200k (105%)`), em `ClaudinhoUsageError` (regras 8 e 12)                                                                        |
| Valores nas fronteiras da abreviação                                                       | `999` -> `999`; `1000` -> `1k`; `999499` -> `999k`; `999500` -> `1M`; `1049999` -> `1M`; `1050000` -> `1.1M`; `12345678` -> `12.3M` (regra 5)                |
| Percentual com decimais nas fronteiras de cor                                              | `79.4` -> `79%` sem cor; `79.5` -> `80%` em aviso; `94.5` -> `95%` em erro (regras 4 e 12)                                                                   |
| `context_window` ausente no JSON                                                           | O valor da aba não muda (regra 15)                                                                                                                           |
| `context_window` `null`, lista, texto ou número                                            | Conta como ausente: o valor não muda (regra 15)                                                                                                              |
| `context_window` `{}` (objeto vazio)                                                       | Substitui o valor: nenhum campo válido, o item sai (regras 6 e 15)                                                                                           |
| `context_window_size` `0`, negativo, texto ou `null`, com percentual válido                | `ctx 42%` (regras 6 e 9)                                                                                                                                     |
| `total_input_tokens` inválido, com máximo e percentual válidos                             | `ctx 42%` (regra 6)                                                                                                                                          |
| `total_input_tokens` maior que zero e `used_percentage` `null`                             | `ctx 200k`: sem percentual, só o máximo (regra 6); o plugin não calcula o percentual (regra 8)                                                               |
| Duas abas, contextos diferentes                                                            | Cada uma mostra o seu ao ser ativada, no mesmo redraw da troca; os limites de uso são os mesmos nas duas (regra 16)                                          |
| POST de uma aba em segundo plano                                                           | Só o valor dela muda; a statusline da aba ativa não muda (regra 14)                                                                                          |
| Aba encerrada (`[exited]`)                                                                 | Mantém o último contexto e a cor dele; os limites de uso seguem o valor compartilhado (regra 18)                                                             |
| `tab-restart`                                                                              | O último contexto fica até o primeiro POST do processo novo, que roda no início da sessão retomada (regra 19)                                                |
| `tab-close`, `kill-all` ou Neovim reaberto                                                 | O valor sai com a aba; uma aba nova começa sem o item (regra 20)                                                                                             |
| Aba iniciando, sem POST ainda                                                              | Sem item de contexto; à direita, os limites de uso compartilhados, se houver, sem separador sobrando (regra 17)                                              |
| `disableAllHooks`, `--safe-mode` ou política que bloqueia a statusline do plugin           | Sem POST de statusline: nunca há item de contexto nessa aba (regra 17)                                                                                       |
| Sessão externa conectada pelo `/ide` à aba N                                               | Não roda o relay do plugin: não muda o contexto da aba N                                                                                                     |
| Conta sem assinatura (chave de API, Bedrock, Vertex)                                       | O contexto aparece sozinho à direita (o `context_window` vem para qualquer conta); a ordem de corte pula os limites de uso (regra 23)                        |
| Janela estreita                                                                            | A ordem da regra 21; o contexto é o último a sair do lado direito; o esquerdo nunca é cortado por ele                                                        |
| Janela estreita e item `ctx 200k` (sem percentual)                                         | No passo 3, `ctx 200k` fica como está (regra 22, pergunta em aberto 1)                                                                                       |
| `laststatus=3` com o foco no Claude                                                        | O contexto fica dentro das colunas da janela do Claude e a ordem de corte usa a largura dela (regra 24)                                                      |
| `laststatus=0`, `laststatus=1` sem statusline, ou `laststatus=3` com o foco fora do Claude | Nenhum contexto à vista; o valor da aba continua sendo atualizado e aparece quando a statusline do Claude volta                                              |
| Clique sobre o item de contexto                                                            | Nada acontece (regra 10)                                                                                                                                     |
| Usuário define `ClaudinhoUsageWarn` ou `ClaudinhoUsageError`                               | A cor dele vale para o contexto e para os limites de uso (regra 12)                                                                                          |
| Claude trabalhando muito tempo numa tool, sem mensagem nova                                | O contexto fica no último POST; muda na próxima mensagem do assistente (limitação no README)                                                                 |
| Subagentes rodando                                                                         | O item mostra o contexto da sessão principal da aba, o que o JSON da statusline traz                                                                         |

## Approach

### A janela

```text
 1 Fix login bug │ 2 Claude 2 │ +                                                 <- winbar (sem mudança)
 ┌──────────────────────────────────────────────────────────────────────────┐
 │ TUI do Claude da aba ativa                                               │
 └──────────────────────────────────────────────────────────────────────────┘
 Opus 5.5 · high · manual     ctx 84k/200k (42%) · 5h 23% (14:30) · 7d 82% (Fri 09:00)   <- statusline
                              '-- contexto da aba ativa, primeiro à direita, sem clique (regras 1 a 11)
                                                   '-- limites de uso da conta, como hoje (`7d` em aviso)
```

### Estados

| Estado                                     | O que o usuário vê à direita                                                                  |
| ------------------------------------------ | --------------------------------------------------------------------------------------------- |
| Carregando (aba iniciando, sem POST)       | Sem contexto; os limites de uso compartilhados, se houver                                     |
| Vazio (sem percentual: início, `/compact`) | `ctx 200k`, na cor normal, seguido dos limites de uso                                         |
| Sucesso                                    | `ctx 84k/200k (42%) · 5h 23% (14:30) · 7d 41% (Fri 09:00)`                                    |
| Perto do limite                            | O contexto em `ClaudinhoUsageWarn` a partir de 80% e em `ClaudinhoUsageError` a partir de 95% |
| Erro (JSON com campos inválidos)           | O que puder ser lido (regra 6); nenhum erro, nenhum separador sobrando                        |
| Aba encerrada                              | O último contexto, com a cor dele                                                             |
| Permissão negada (statusline bloqueada)    | Sem contexto nessa aba; os limites de uso de outras abas, se houver                           |
| Offline                                    | O último valor recebido; a TUI mostra os próprios erros                                       |
| Sem assinatura                             | Só o contexto à direita                                                                       |
| Janela estreita                            | Um dos passos da regra 21                                                                     |

### Fluxos

| Fluxo               | Passos                                                                                                                                                          |
| ------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Contexto atualizado | Resposta da API na aba -> o Claude roda a statusline -> POST com `context_window` -> o valor da aba é substituído -> a statusline redesenha, se a aba é a ativa |
| Trocar de aba       | `tab-next`, clique na winbar ou `tab <n>` -> a statusline mostra o contexto da aba nova no mesmo redraw; os limites de uso ficam                                |
| Compactar           | `/compact` na TUI -> o Claude roda a statusline ao terminar -> POST -> `ctx 200k` ou os números novos                                                           |
| Reiniciar           | `tab-restart` -> o último contexto fica -> o Claude retoma a sessão e roda a statusline -> POST -> o valor da sessão retomada                                   |
| Janela encolhe      | Redimensionar a janela ou a tela -> no próximo redraw, o primeiro passo da regra 21 que cabe                                                                    |

### O que as fontes fazem (nível de produto)

- O servidor da aba, o relay, os hooks e o arquivo de settings da sessão não mudam: o `context_window` já vem no JSON que o relay manda.
- O POST de statusline passa a entregar também o contexto da sessão, guardado por aba, só em memória, ao lado de modelo, esforço e modo.
- A statusline passa a montar o lado direito com o contexto da aba ativa e os limites de uso da conta, com a ordem de corte da regra 21.

### Documentação

- README (pt e en): na tabela da statusline, a linha do contexto (de onde vem cada número, a abreviação, `ctx 200k` sem percentual, `ctx 0/200k (0%)`); que o contexto é por aba e os limites de uso são da conta; que os grupos `ClaudinhoUsageWarn` e `ClaudinhoUsageError` colorem também o contexto; a ordem nova de **Janela estreita**, e o número de colunas em que o status inteiro cabe, medido de novo pela spec.
- **Limitações**: o contexto só muda quando o Claude roda a statusline (mensagem nova, fim de `/compact`, troca de modo), então fica parado durante uma tool longa; depois de um `/compact` pode aparecer só o máximo até a próxima resposta; abas sem a statusline do plugin (`disableAllHooks`, `--safe-mode`) não mostram contexto.
- `CHANGELOG.md`, em Unreleased.
- Adendo no [status-interativo](../status-interativo/plan.md) (regras 39, 40, 58, 61 e a estimativa de colunas da 65).

## Risks & mitigations

| Risco                                                                                                    | Impacto                                                                                                                                            | Mitigação                                                                                                                                                                                         |
| -------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| O lado direito fica mais largo (até `ctx 999k/1M (100%) · 5h 100% (Thu 01:30) · 7d 100% (Nov 26 09:00)`) | Nas janelas `right` e `left` o lado direito encolhe mais cedo; a estimativa de 155 colunas de tela da regra 65 do status-interativo deixa de valer | Ordem de corte da regra 21 (horas saem primeiro, o contexto vira `ctx 42%` antes de qualquer limite sair); a spec mede a largura nova e o README a atualiza; o padrão `0.40` não muda neste plano |
| O Claude muda os nomes ou o significado dos campos de `context_window`                                   | O item some ou mostra um número errado                                                                                                             | Regra 9: o que não pode ser lido fica fora, sem erro; fixtures de JSON reais nos testes; a spec registra a versão medida                                                                          |
| O contexto fica parado entre execuções da statusline (tool longa, sessão ociosa)                         | O usuário vê um número atrás do real                                                                                                               | É o mesmo dado que qualquer `statusLine` do Claude recebe; limitação no README; o plugin não estima (regra 8)                                                                                     |
| Depois de um `/compact`, o percentual vem `null` e o usado pode vir `0` até a próxima chamada            | `ctx 200k` parece "contexto vazio"                                                                                                                 | Regra 6: sem percentual, só o máximo, sem número de usado enganoso; limitação no README                                                                                                           |
| Os grupos `ClaudinhoUsage*` colorem contexto e limites de uso juntos                                     | Quem quiser cores diferentes para os dois não consegue                                                                                             | Decisão do usuário (mesmos grupos); grupos próprios ficam para uma feature futura, se pedidos                                                                                                     |
| A forma compacta `ctx 42%` esconde o tamanho máximo                                                      | Em janelas estreitas o usuário não vê se a aba é de 200k ou 1M                                                                                     | Só acontece depois de as horas de reset saírem; a forma completa volta quando a janela alarga                                                                                                     |
| `tab-restart` mostra o contexto antigo por um instante                                                   | Número da sessão anterior até o primeiro POST                                                                                                      | O Claude roda a statusline ao retomar a sessão; o valor é trocado no primeiro POST (regra 19, premissa P2)                                                                                        |

## Open questions

1. **Forma compacta sem percentual.** No passo 3 da regra 21, o que acontece com `ctx 200k` (máximo sem percentual)? Opções:
   - (a) fica `ctx 200k`, como está: é tão curto quanto `ctx 42%`, e o passo 6 o tira quando nada cabe;
   - (b) sai já no passo 3, deixando só os limites de uso.

   Recomendação: (a), já escrita na regra 22. O item só sai quando nem ele cabe, coerente com "o contexto é o último a sair". Falta a confirmação do usuário ao aprovar o plano.

### Premissas (convenção existente)

Regras que o usuário não decidiu nesta feature e que seguem o que os planos anteriores e o código já fazem. Valem como escritas, salvo mudança do usuário ao aprovar o plano.

- **P1. Campo ausente mantém o valor (regra 15).** Um POST sem `context_window` não muda o valor da aba, como um POST sem modelo ou esforço mantém o de antes (regra 52 da base-ui, como `apply_post` aplica) e um POST sem `rate_limits` mantém o uso (regra 50 do status-interativo). Um `context_window` presente substitui o valor inteiro, também como o `rate_limits` (regra 50 de lá), para um `used_percentage` `null` depois de um `/compact` nunca deixar um percentual velho na tela.
- **P2. `tab-restart` mantém o último valor (regra 19).** Os planos não têm regra explícita sobre o status no restart; o código mantém modelo, esforço e modo da aba até o primeiro POST do processo novo. O contexto segue o mesmo.
- **P3. Formas parciais (regra 6).** Sem usado válido, ou sem máximo válido, mas com percentual, o item mostra só `ctx 42%`, como um limite de uso sem `resets_at` válido mostra só o percentual (regra 46 do status-interativo). Pela documentação, `total_input_tokens` e `context_window_size` sempre vêm, então essas formas só aparecem com um JSON fora do esperado.
- **P4. Validade dos números (regra 9).** Os mesmos critérios dos limites de uso: número finito e não negativo, com limites de plausibilidade definidos pela spec.
