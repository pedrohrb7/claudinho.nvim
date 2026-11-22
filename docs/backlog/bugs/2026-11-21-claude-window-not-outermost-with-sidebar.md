# Janela do Claude deixa de ser a mais externa quando uma sidebar abre do mesmo lado

- **Status:** Fixed (2026-11-21)
- **Reported:** 2026-11-21
- **Severity:** medium
- **Environment:** local
- **Source:** user report
- **Related:** nenhum (não é da feature status-interativo)

## Evidence

Reportado pelo usuário. Pelo código, a janela do Claude abre como split de nível superior na borda esquerda ou direita, altura total (`lua/claudinho/ui/window.lua:269`, `win = -1`). Nada em `window.lua` a mantém na borda depois que outra janela abre do mesmo lado: não há `wincmd L`/`H` nem tratamento de sidebar vizinha.

Reproduzido em 2026-11-21 (sessão principal): Neovim 0.12.3 headless (`--clean`) com o plugin do repositório, `terminal_cmd = "sh"` e `window.layout = "right"`, em 200 colunas. Ordem das janelas da esquerda para a direita, com as larguras:

- Após `:Claudinho open`: `editor(119) : claude(80)`.
- Após `botright 30vsplit` (o que o neo-tree faz com `position = "right"`): `editor(88) : claude(80) : tree(30)`. Este é o bug.
- Após `:Claudinho toggle` duas vezes (o contorno do usuário): `editor(99) : tree(19) : claude(80)`. A ordem fica certa, mas a largura da árvore cai de 30 para 19.

## Steps to reproduce

1. Configurar o neo-tree com `window.position = "right"` e o claudinho com `window.layout = "right"`.
2. `:Claudinho open` (layout right).
3. `:Neotree toggle`.
4. A árvore abre à direita do Claude: editor : claudinho : neo-tree.

Provavelmente o mesmo vale para nvim-tree e outras sidebars que abrem na borda, e para o layout `left` com árvore à esquerda (não verificado).

## Expected behavior

Com os layouts `right`/`left`, a janela do Claude continua sendo a coluna mais externa do seu lado quando outra sidebar de altura total abre nesse lado, mantendo a largura configurada. Ordem desejada: editor : neo-tree : claudinho.

## Actual behavior

A sidebar fica na borda externa (editor : claudinho : neo-tree). Contorno atual: alternar o claudinho (fechar e abrir) após cada toggle da árvore.

## Root cause

`lua/claudinho/ui/window.lua` posicionava o split do Claude na borda uma única vez, na abertura (`nvim_open_win` com `win = -1`). Nada o mantinha na borda depois: um `botright vsplit` ou `topleft vsplit` posterior (neo-tree, nvim-tree) abria por fora dele.

## Fix

Corrigido em 2026-11-21 (alterações ainda sem commit, sobre d40ef78).

- `ensure_edge()` e `move_to_edge()` em `lua/claudinho/ui/window.lua`, agendadas a partir de `WinNew` para janelas novas que não são flutuantes (`seen_wins`), só nos layouts `right` e `left` e só na aba do Claude.
- O Claude só é movido quando é uma folha de nível superior que não está na sua borda nem na borda oposta. A borda oposta conta como movimento do usuário e é respeitada. Também não é movido quando está numa coluna com split próprio (`:split`, `:help`, diff horizontal).
- O movimento usa `nvim_win_set_config({ win = -1, split = side })`, define primeiro a largura do Claude, restaura as demais janelas da esquerda para a direita (id da janela como desempate) e restaura foco e modo do terminal pelo seam `M._mode`. A guarda `moving_edge` é sempre zerada (pcall), inclusive no teardown.
- Duas rodadas de revisão corrigiram: o split da janela do Claude virando uma faixa de 1 coluna; janelas flutuantes desfazendo um movimento manual; a guarda que ficava ligada após um erro; a ordem de larguras da direita para a esquerda quebrando o layout `left`.
- Resultado do repro: `editor(88) : tree(30) : claude(80)`.
- Limites aceitos: trocar de aba antes da checagem agendada deixa a janela fora do lugar até a próxima janela nova nessa aba; um quickfix seguido de sidebar puxa o Claude para a altura total; uma segunda sidebar do mesmo lado é espremida pelo próprio Neovim antes de o plugin agir; alternar o claudinho com a sidebar aberta ainda encolhe a sidebar (30 para 19), efeito separado que não faz parte desta correção.

Arquivos alterados: `lua/claudinho/ui/window.lua`, `tests/integration/window_sidebar_edge_spec.lua` (novo), `tests/integration/window_spec.lua`, `README.md`, `README.en.md` (cerca da linha 176), `CHANGELOG.md` (Fixed), `ARCHITECTURE.md` (checagem de borda).

Teste de regressão: `tests/integration/window_sidebar_edge_spec.lua` (5 casos) e 9 casos em `tests/integration/window_spec.lua`, "the edge of the right layout".

Gate: check 0 avisos; format limpo; unit 2365 ok, 0 falhas; integração no 0.12.3 707 ok, 0 falhas, tanto de `/mnt/data/workspaces/claudinho.nvim` quanto do link `/home/user/workspaces/claudinho.nvim`.
