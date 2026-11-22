# Janela do Claude deixa de ser a mais externa quando uma sidebar abre do mesmo lado

- **Status:** Open
- **Reported:** 2026-11-21
- **Severity:** medium
- **Environment:** local
- **Source:** user report
- **Related:** nenhum (não é da feature status-interativo)

## Evidence

Reportado pelo usuário. Pelo código, a janela do Claude abre como split de nível superior na borda esquerda ou direita, altura total (`lua/claudinho/ui/window.lua:269`, `win = -1`). Nada em `window.lua` a mantém na borda depois que outra janela abre do mesmo lado: não há `wincmd L`/`H` nem tratamento de sidebar vizinha.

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

Não diagnosticado ainda.

## Fix

Não diagnosticado ainda.
