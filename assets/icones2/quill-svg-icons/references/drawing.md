# Desenho e consistência

## Referência concreta

A biblioteca foi orientada pela captura do Word em português e pelos vetores em `dart_quill/assets/icones.cdr`. O código do editor usa uma ribbon com Fonte, Parágrafo, Inserir, Layout e Tabelas, além de outras áreas. A decisão de criar uma família extensa inclui recursos ainda não implementados.

Inspecione `paste`, `cut`, `copystyle`, `bold`, `fontcolor`, `align-left`, `inserttable` e `comment` para calibrar o desenho. CDR e Fluent apresentam pequenas diferenças de espessura; preserve a intenção e faça ajuste óptico, sem substituir indiscriminadamente o conjunto.

## Parâmetros para símbolos novos

| Propriedade | Ponto de partida | Aplicação |
|---|---|---|
| Grade | 24 × 24 | Um ícone por SVG |
| Área desenhada | 18–20 unidades | Até 21 para Fluent; manter respiro |
| Letras | 14–16 de altura | N não deve parecer tão grande quanto clipboard |
| Traço | 1,35; faixa 1,2–1,65 | Ajuste no tamanho real; não imponha aos contornos fornecidos |
| Cantos e terminações | Levemente arredondados | Evitar aparência de ícone infantil |
| Cinza | #3B3B3B; referência #373736 | Estrutura principal |
| Azul | #0078D4 | Indicadores, setas, funções |
| Âmbar | #D98A00 | Área de transferência/pincel |
| Barras de cor | Vermelho #D13438; amarelo #FFF100 | Cor da fonte e realce |

Esses parâmetros são uma convenção derivada do trabalho existente, não tokens oficiais da Microsoft. O CDR conserva nuances próprias. `assets/icon-style.json` registra preferências e exceções.

## Do significado ao contorno

1. Identifique o comando: excluir uma célula deve mostrar uma célula com remoção, não apenas uma cruz de grade. Nota de rodapé e rodapé de página precisam ser distinguíveis.
2. Escolha silhueta simples: folha, tesoura, pincel, tabela, lupa. Acrescente só o indicador necessário.
3. Construa com retângulos/círculos/paths. Uma forma de 24 unidades não deve ter centenas de pontos se meia dúzia de Béziers produz o mesmo contorno.
4. Corrija o centro óptico. Uma seta diagonal e um N não devem ser centralizados apenas por números sem observação.
5. Confira detalhes em 16/20 px. Uma melhoria a 800% pode piorar o uso real. Evite empilhar três badges em uma área de poucos pixels.
6. Compare o ícone com os vizinhos do grupo. Faça uma alteração focalizada e renderize novamente.

## SVG aceito pelo pacote

Paths, retângulos, círculos, elipses, linhas, polígonos, polylines e grupos simples. Declare fill/stroke explicitamente. Evite transforms, CSS interno, defs, filtros, máscaras, fontes e referências externas no formato canônico. O validador rejeita essas construções para manter a biblioteca portátil; isso é uma restrição deste pacote, não do padrão SVG.

```xml
<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">
  <title>Comentário</title>
  <path d="M5 4.5H19A1.5 1.5 0 0 1 20.5 6V15A1.5 1.5 0 0 1 19 16.5H10L5 20V16.5H5A1.5 1.5 0 0 1 3.5 15V6A1.5 1.5 0 0 1 5 4.5Z" fill="none" stroke="#3B3B3B" stroke-width="1.35" stroke-linejoin="round"/>
</svg>
```

O exemplo é um ponto de construção, não uma substituição automática do comentário existente. Para curvas complexas, preserve winding/fill-rule e furos. Evite otimizações que removam um detalhe útil ou mudem a cor.

## Estados e acessibilidade

A ribbon existente usa title/aria-label no botão e o SVG como decoração. Não dependa apenas da cor para distinguir ações. O adaptador CSS usa background-image para manter as cores; mask-image/currentColor é adequado apenas a variantes monocromáticas deliberadas.

Hover/active podem ser indicados pelo fundo/borda do botão. Disabled usa opacidade 0,38 no adaptador atual. Para uma superfície escura, crie e revise uma variante própria. A coleção inicial não entrega tema escuro validado.

## Critério de entrega

Confira estrutura, hashes, renderização e semântica separadamente. Registre nome, rótulo, categoria e origem. Informe quais arquivos mudaram e quais tamanhos foram observados. Nunca use “1.615 renderizações passaram” como prova de identidade ao Word: o teste verifica o arquivo e seus limites, não a referência proprietária completa.
