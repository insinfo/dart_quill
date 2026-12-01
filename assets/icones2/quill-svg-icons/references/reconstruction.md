# Reconstrução, edição e fontes

## Reconstrução exata dos ícones existentes

`assets/library.json` é a fonte canônica autocontida: cada registro guarda `id`, `file`, `label`, `category`, `source`, `svg` e `sha256`. A reconstrução dos SVGs independe de aplicativos e rede. O SHA-256 detecta mudanças no conteúdo, não é uma assinatura de autoria.

```sh
SKILL="/Volumes/ssd_dock/MyProjectsDart/dart_quill/icones/quill-svg-icons"
python3 "$SKILL/scripts/library.py" build --out work/reconstruido
python3 "$SKILL/scripts/library.py" validate --against work/reconstruido
```

`build` entrega SVGs individuais, manifesto, CSS, sprite, catálogo HTML autocontido e licenças. Se houver arquivos diferentes no destino, use uma pasta nova ou `--overwrite` após conferir quais arquivos serão substituídos. Não há remoção automática de arquivos extras antigos. Os ícones são idênticos ao baseline; os catálogos derivados usam o formato do novo gerador.

## Editar ou adicionar

```sh
cp "$SKILL/assets/library.json" work/library-edit.json
# Desenhe work/novo-icone.svg antes de registrar a alteração.
python3 "$SKILL/scripts/library.py" update \
  --source work/library-edit.json --id revisar-documento \
  --svg work/novo-icone.svg --label "Revisar documento" \
  --category "Revisão" --origin "desenho original; criado para esta alteração"
python3 "$SKILL/scripts/library.py" build \
  --source work/library-edit.json --out work/revisado
```

`update` também altera um id existente, recalcula seu hash e preserva label/category quando não fornecidos. Para reconstruir o conjunto modificado no futuro, mantenha a fonte modificada junto da entrega. Só promova a fonte para `assets/library.json` se a alteração estiver destinada a substituir esse baseline.

## Dependências de desenho e revisão

Build/validate/update precisam apenas de Python 3.9+ e biblioteca padrão. Render/extract/compare usam os pacotes declarados:

```sh
python3 -m venv work/icon-venv
work/icon-venv/bin/pip install -r "$SKILL/scripts/requirements.txt"
work/icon-venv/bin/python "$SKILL/scripts/render.py" \
  --source work/library-edit.json --out work/revisao
```

CairoSVG precisa da biblioteca nativa Cairo; a instalação Python não garante que ela exista em outro computador. Se não estiver disponível, use o renderizador VectorCraft e registre a substituição. Não instale pacotes globalmente só para usar a skill. As versões efetivamente testadas constam em `references/test-results.json`.

A saída inclui PNGs em cada tamanho, pranchas de 80 ícones e relatório JSON. PNGs são instrumentos de conferência, não substitutos dos SVGs. Abra todas as pranchas e amplie os símbolos com dúvida. O teste de canvas expandido verifica os 4 pontos ao redor da área original; não é um cálculo exaustivo de limites de toda geometria arbitrária.

## Recuperar a partir do CDR

```sh
"/Applications/TraceDraw.app/Contents/MacOS/tracedraw-cli" info \
  "/Volumes/ssd_dock/MyProjectsDart/dart_quill/assets/icones.cdr"
"/Applications/TraceDraw.app/Contents/MacOS/tracedraw-cli" convert \
  "/Volumes/ssd_dock/MyProjectsDart/dart_quill/assets/icones.cdr" work/cdr-export.svg
work/icon-venv/bin/python "$SKILL/scripts/extract_vectors.py" cdr-svg \
  --input work/cdr-export.svg --object-id 164 --label Recortar \
  --extent 18 --out work/recortar.svg
```

O objeto 164 corresponde à tesoura na versão observada. `assets/cdr-map.json` contém os 37 ids e extensões usadas. IDs podem mudar se o CDR for editado. Confira o hash original em `local-tools.json`; se diferente, remapeie por aparência/estrutura, não assuma que os ids continuam significando a mesma coisa.

A página original contém um bitmap de fundo: não exporte a página inteira como um único “ícone SVG”. Selecione os paths/grupos do ícone. O extrator recusa bitmaps, texto, transforms e strokes não expandidos no objeto selecionado. Essa limitação corresponde à exportação achatada usada aqui; não é um leitor CDR universal.

Normalização: calcule limites das curvas, use escala uniforme `s=extent/max(largura,altura)` e centralize em (12,12). Preserve furos, fill-rule e cores. Não arredonde todos os pontos a inteiros. Há ajustes ópticos adicionais no baseline: fonte/realce são deslocados 1,5 para cima e recebem barras em y=20, altura 3; salvar/desfazer/refazer receberam cinza no lugar de branco quando aplicável. Por isso, para equivalência exata de toda a coleção, use `library.json`, não apenas a extração bruta.

## Extrair os contornos Fluent locais

```sh
work/icon-venv/bin/python "$SKILL/scripts/extract_vectors.py" fluent \
  --font "/Volumes/ssd_dock/MyProjectsDart/dart_ui/assets/fonts/FluentSystemIcons-Resizable.ttf" \
  --mapping "/Volumes/ssd_dock/MyProjectsDart/dart_ui/lib/src/widgets/fluent_icons.dart" \
  --glyph comment --label Comentário --out work/comentario-fluent.svg
```

A fonte observada tem unitsPerEm=500. O processo usa 24/em e inverte o eixo Y. Quando o contorno ultrapassa a área 1,5..22,5, reduz e recentraliza; não estica cada glifo indiscriminadamente. O parâmetro `--extent` é usado no modo CDR, enquanto Fluent conserva a escala da fonte e o limite de 21 unidades. O SVG final não incorpora TTF nem elementos text.

Mantenha a licença MIT da Microsoft e identifique os derivados. Não aplique a MIT de Fluent aos vetores fornecidos pelo usuário. A fonte canônica já inclui a origem por ícone; `assets/licencas/` acompanha os builds.

## Rastreabilidade

O baseline tem 37 itens CDR, 257 Fluent e 29 novos. Há 305 geometrias para 323 nomes porque funções relacionadas compartilham símbolos. A fonte captura o resultado final de 30/11/2026, não a garantia de que todas as imagens de toda versão do Word seriam iguais. Nenhum arquivo temporário do chat é necessário para reconstruir esse resultado.
