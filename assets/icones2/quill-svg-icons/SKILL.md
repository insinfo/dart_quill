---
name: quill-svg-icons
description: Criar, reconstruir, ampliar e revisar a família de ícones SVG do editor avançado Quill, inspirada na referência Word em português. Use para esta biblioteca, seus vetores CDR e sua integração Dart; inclui reconstrução determinística, extração vetorial, renderização e comparação de ferramentas.
---

# Ícones SVG do Quill

Entregue SVGs individuais editáveis e coerentes com a família existente. Use a referência visual e os comandos atuais como ponto de partida, incluindo recursos futuros quando pedidos. O usuário prioriza proximidade ao Word e uma biblioteca extensa. A coleção inicial tem 323 nomes e 305 geometrias distintas, não 323 desenhos exclusivos.

## Revisão atual

A fonte canônica contém 355 nomes (337 geometrias serializadas distintas).
32 desenhos foram acrescentados e quatro foram redesenhados; os números do
baseline abaixo permanecem como histórico. `references/validacao-original.json`
guarda a validação anterior, e `../../validacao.json` descreve a revisão atual.
Para gerar TrueType e PNG sem dependências, use `dart tool/icon_font.dart build`
na raiz do repositório; documentação em `lib/src/icon_font/README.md`.

## Escolha o trabalho necessário

- **Reconstruir os arquivos atuais:** use `assets/library.json` e `scripts/library.py`. A fonte contém os SVGs completos e checksums; não depende do CDR, da fonte Fluent, de aplicativos instalados nem de temporários de um chat.
- **Desenhar, corrigir ou ampliar:** leia [o guia de desenho](references/drawing.md), `assets/icon-style.json` e apenas os ícones vizinhos relevantes. Edite uma cópia da fonte por meio de `library.py update`, desenhando SVG diretamente ou extraindo vetores autorizados.
- **Recuperar do CDR ou de Fluent:** leia [reconstrução e proveniência](references/reconstruction.md). `extract_vectors.py` normaliza paths; não vetoriza screenshots.
- **Usar aplicativos/CLI/MCP:** leia [ferramentas e comandos](references/tools.md). Os caminhos locais e hashes estão em `references/local-tools.json`; redescubra-os se o ambiente mudar.
- **Decidir entre ferramentas e skills:** consulte [a análise comparativa](references/comparison.md). O `generate-icons` é referência metodológica, não dependência desta skill.

## Execução mínima

Defina `SKILL` como esta pasta e execute a partir de uma área de trabalho gravável:

```sh
SKILL="/Volumes/ssd_dock/MyProjectsDart/dart_quill/icones/quill-svg-icons"
python3 "$SKILL/scripts/library.py" validate
python3 "$SKILL/scripts/library.py" build --out work/quill-reconstruido
python3 "$SKILL/scripts/library.py" validate --against work/quill-reconstruido
```

Isso reconstrói os SVGs exatamente. Catálogo, sprite e CSS são regenerados; sua serialização não precisa ser idêntica aos catálogos antigos. Para revisão raster, instale `scripts/requirements.txt` em um venv e execute `scripts/render.py --out work/revisao`. Abra todas as pranchas `contact-*.png`, não apenas a primeira. Detalhes de dependências e edição estão em [reconstruction.md](references/reconstruction.md).

## Decisões que preservam esta família

- Mantenha `viewBox="0 0 24 24"`, fundo transparente e paths/primitivas vetoriais. Letras dos ícones são contornos. Não encapsule PNG/JPEG dentro de SVG. Pranchas podem ter rótulos de texto, mas os ícones finais não dependem de fontes.
- Use a referência em português: N, I e S. Preserve as cores semânticas dos detalhes, especialmente fonte, realce, recorte e área de transferência.
- Preserve os nomes usados por `OfficeDomKit` e pelo CSS `.dq-icon-*`. Os nomes de comandos futuros podem existir sem implementar suas ações. Adapte a integração apenas dentro do escopo solicitado.
- A origem é mista: 37 vetores fornecidos no CDR, 257 derivados de Fluent MIT e 29 desenhos novos no baseline. Mantenha a licença e a origem de cada item. Não declare todos originais nem todos sob MIT.
- Os SVGs coloridos são a referência clara. A fonte tem paletas clara/escura e grades de revisão. Preserve as duas paletas; não use invert() como substituto. O monocromático padrão preserva contornos e oclusão; variantes explícitas em monochrome/ devem permanecer na fonte canônica (monochromeSvg/monochromeSha256) e no manifest (monochromeFile).
- Para trocar só alguns ícones, trabalhe em cópia da fonte, compare os SVGs alterados e preserve os demais. `--overwrite` é uma decisão explícita de destino, não uma exigência de pedir aprovação novamente para trabalho já autorizado.

## Ciclo visual

Em uma família nova ou mudança ampla de estilo, comece com 6–8 símbolos representativos: clipboard, letra, tesoura, lista, tabela, seta, imagem e comentário. Verifique-os no tamanho real e junto de ícones existentes; continue o escopo autorizado sem criar uma aprovação obrigatória adicional. Para correção pontual, revise o ícone e seus vizinhos.

Confira em 16, 20, 24, 32 e 48 px: silhueta, espaços internos, peso, alinhamento óptico, margens, semântica e cor. Use zoom grande para nós e tamanho real para legibilidade. Corrija a causa geométrica do problema, não apenas a aparência em uma captura ampliada.

O validador estrutural não mede beleza. O renderizador detecta imagens vazias e problemas de borda; inspeção visual continua necessária. `compare_tools.py` compara ciclos SVG→SVG em seis símbolos, não mede semelhança com Word. Informe resultados e limites sem prometer perfeição ou uma nota de fidelidade não medida.

## Uso por outro modelo

Um agente com acesso a arquivos e terminal pode ler este `SKILL.md` diretamente. Um modelo com visão também pode avaliar as prévias. A skill não concede ferramentas ao modelo nem requer um modelo específico. Não modifique configurações globais de Codex/Claude ou habilite edição da janela MCP por consequência de um pedido de desenho; use os recursos já disponíveis e o fluxo local por arquivos.

Pedido de exemplo: “Leia esta skill e crie cinco ícones SVG para revisão de documentos, seguindo a família atual; atualize a fonte, gere catálogo e valide em 16–48 px.”
