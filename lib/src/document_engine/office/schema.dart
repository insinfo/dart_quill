/// O schema Office do PERFIL QUILL (Fase 3) — os nós e marcas necessários
/// para representar sem perda qualquer Delta do Quill 2.0.3 + table-better.
///
/// Não é o schema Word completo (seções, headers/footers, fields entram na
/// Fase 4/6); é a base que faz a alternância Quill↔Office funcionar desde
/// já. Duas decisões de desenho:
///
/// * todo nó de BLOCO declara o atributo `id` (nullable com default) — o
///   [officeIdsPlugin] cunha os valores; specs sem default tornariam o nó
///   não-gerável ("dead end" no content expression);
/// * o desconhecido tem rota de escape TOTAL: atributos de linha não
///   mapeados viajam em `extra`, embeds desconhecidos viram o nó `opaque` e
///   atributos inline não mapeados viram a marca `opaque` — importar nunca
///   perde dado, e cada uso das rotas gera entrada no compatibility report.
library;

import '../model/index.dart';
import 'ids.dart';

AttributeSpec _id() => AttributeSpec(defaultValue: null, hasDefault: true);
AttributeSpec _opt() => AttributeSpec(defaultValue: null, hasDefault: true);

/// `style` carrega a apresentação JÁ RESOLVIDA do bloco —
/// `{'sizePt': 14.0, 'bold': true, 'family': 'Arial', 'spaceBeforeTwips': …}`.
///
/// É diferente de `extra`, que preserva atributos que não sabemos ler:
/// `style` é consumido pelo LAYOUT. Ele existe porque a cascata do Word
/// (docDefaults → basedOn → estilo → formatação direta) precisa ser
/// resolvida uma vez, na importação, e não reinterpretada a cada
/// recomposição. Sem ele o composer usaria uma escala fixa por nível de
/// heading, e um documento cujo "Título 1" tem 14 pt sairia com 24.

/// Constrói o schema do perfil Quill.
Schema officeQuillSchema() {
  return Schema(SchemaSpec(
    nodes: {
      'doc': NodeSpec(content: 'block+', attrs: {
        // Document-wide setting, needed even when an imported document has
        // no tables yet. New Quill documents use current Word layout.
        'compatibilityMode': AttributeSpec(defaultValue: 15, hasDefault: true),
      }),
      'paragraph': NodeSpec(
        content: 'inline*',
        group: 'block',
        attrs: {
          officeIdAttribute: _id(),
          'align': _opt(),
          'indent': _opt(),
          'direction': _opt(),
          // Atributos de linha não mapeados (mapa), preservados verbatim.
          'style': _opt(),
          // Propriedades Word estruturais necessárias para regenerar apenas
          // um bloco editado sem achatar estilo, numeração ou espaçamento.
          'word': _opt(),
          'extra': _opt(),
        },
      ),
      'heading': NodeSpec(
        content: 'inline*',
        group: 'block',
        defining: true,
        attrs: {
          officeIdAttribute: _id(),
          'level': AttributeSpec(defaultValue: 1),
          'align': _opt(),
          'style': _opt(),
          'word': _opt(),
          'extra': _opt(),
        },
      ),
      'blockquote': NodeSpec(
        content: 'inline*',
        group: 'block',
        defining: true,
        attrs: {officeIdAttribute: _id(), 'extra': _opt()},
      ),
      'codeBlock': NodeSpec(
        content: 'text*',
        group: 'block',
        code: true,
        defining: true,
        marks: '',
        attrs: {
          officeIdAttribute: _id(),
          'language': _opt(),
          'style': _opt(),
          'extra': _opt(),
        },
      ),
      'listItem': NodeSpec(
        content: 'inline*',
        group: 'block',
        attrs: {
          officeIdAttribute: _id(),
          // 'ordered' | 'bullet' | 'checked' | 'unchecked' — o modelo do
          // Quill 2 (formato no item, não no container) é mantido: casa com
          // o Delta e evita re-agrupar containers na importação.
          'kind': AttributeSpec(defaultValue: 'bullet'),
          'indent': _opt(),
          'align': _opt(),
          'style': _opt(),
          'word': _opt(),
          'extra': _opt(),
        },
      ),
      'table': NodeSpec(
        content: 'tableRow+',
        group: 'block',
        isolating: true,
        attrs: {
          officeIdAttribute: _id(),
          // Atributos da âncora table-temporary, verbatim (data-class,
          // style, border, cellspacing...).
          'anchor': _opt(),
          // Larguras de coluna (lista, dos ops table-col), verbatim.
          'colWidths': _opt(),
          'word': _opt(),
        },
      ),
      'tableRow': NodeSpec(
        content: 'tableCell+',
        attrs: {
          officeIdAttribute: _id(),
          'rowId': _opt(),
          'word': _opt(),
        },
      ),
      'tableCell': NodeSpec(
        content: 'block+',
        isolating: true,
        attrs: {
          officeIdAttribute: _id(),
          'cellId': _opt(),
          // Mapa table-cell/table-th verbatim (data-row, width, style,
          // rowspan, colspan...).
          'cell': _opt(),
          // 'td' | 'th'
          'tag': AttributeSpec(defaultValue: 'td'),
          'word': _opt(),
        },
      ),
      'image': NodeSpec(
        inline: true,
        group: 'inline',
        draggable: true,
        attrs: {
          'src': AttributeSpec(),
          'width': _opt(),
          'height': _opt(),
          'style': _opt(),
          'extra': _opt(),
        },
      ),
      'hardBreak': NodeSpec(
        inline: true,
        group: 'inline',
        atom: true,
        attrs: {'breakType': _opt()},
      ),
      'textBox': NodeSpec(
        inline: true,
        group: 'inline',
        atom: true,
        attrs: {
          'textBoxId': _opt(),
          'text': AttributeSpec(defaultValue: ''),
          'textBoxDoc': _opt(),
          'textBoxSourceSignature': _opt(),
          'width': _opt(),
          'height': _opt(),
          'insetLeft': _opt(),
          'insetTop': _opt(),
          'insetRight': _opt(),
          'insetBottom': _opt(),
          'offsetX': _opt(),
          'offsetY': _opt(),
          'positionHAlign': _opt(),
          'positionVRelativeFrom': _opt(),
          'borderWidth': _opt(),
          'borderColor': _opt(),
          'background': _opt(),
          // Disposição do texto (DrawingML `wp:wrap*` + `@behindDoc`).
          // Fica FORA de `word` porque o usuário a edita: `word` é XML bruto
          // preservado, e uma troca de modo precisa de um lugar que o
          // compositor leia e a exportação saiba reescrever.
          'wrapMode': _opt(),
          'wrapSide': _opt(),
          'wrapDistLeft': _opt(),
          'wrapDistTop': _opt(),
          'wrapDistRight': _opt(),
          'wrapDistBottom': _opt(),
          // Âncora relativa à página/margem (`wp:positionH/@relativeFrom`,
          // `wp:positionV/wp:align`).
          'positionHRelativeFrom': _opt(),
          'positionVAlign': _opt(),
          // Autoforma: geometria preset (`rect`, `ellipse`, `rightArrow`…)
          // ou caminho livre (`shapePath`, JSON de `customGeometryJson`).
          // Ausente = o retângulo da caixa de texto clássica.
          'shape': _opt(),
          'shapePath': _opt(),
          // `false` = forma sem `w:txbxContent` de origem.
          'hasText': _opt(),
          'rotation': _opt(),
          'flipH': _opt(),
          'flipV': _opt(),
          'lineDash': _opt(),
          'headEnd': _opt(),
          'tailEnd': _opt(),
          'backgroundAlpha': _opt(),
          // Cor padrão do texto dentro da forma (branco numa forma cheia).
          'fontColor': _opt(),
          // `t` | `ctr` | `b` — alinhamento vertical do texto na forma.
          'verticalAnchor': _opt(),
          // WordArt: `a:prstTxWarp` (Transformar) e `a:spAutoFit`.
          'textWarp': _opt(),
          'autoFit': _opt(),
          'shapeSourceSignature': _opt(),
          'word': _opt(),
        },
      ),
      'video': NodeSpec(
        inline: true,
        group: 'inline',
        attrs: {'src': AttributeSpec(), 'extra': _opt()},
      ),
      'formula': NodeSpec(
        inline: true,
        group: 'inline',
        attrs: {'value': AttributeSpec(), 'extra': _opt()},
      ),
      'headerImage': NodeSpec(
        group: 'block',
        atom: true,
        attrs: {officeIdAttribute: _id(), 'src': AttributeSpec()},
      ),
      // Embed de BLOCO desconhecido: o insert inteiro, verbatim.
      'opaque': NodeSpec(
        group: 'block',
        atom: true,
        attrs: {officeIdAttribute: _id(), 'insert': AttributeSpec()},
      ),
      // Embed INLINE desconhecido.
      'opaqueInline': NodeSpec(
        inline: true,
        group: 'inline',
        atom: true,
        attrs: {'insert': AttributeSpec()},
      ),
      // Nota de rodapé (`w:footnoteReference` + a nota em `footnotes.xml`).
      // O CONTEÚDO da nota viaja no próprio átomo (`noteDoc`, um `doc` PM em
      // JSON), como o `textBoxDoc` da caixa de texto: apagar, mover, colar
      // e desfazer a chamada levam a nota junto, e o número é sempre a
      // POSIÇÃO da chamada no documento — nunca um valor gravado.
      'footnote': NodeSpec(
        inline: true,
        group: 'inline',
        atom: true,
        attrs: {
          'noteId': _opt(),
          'noteDoc': _opt(),
          // null = nota de rodapé; 'endnote' = nota de fim
          // (`w:endnoteReference`, texto no fim do documento).
          'kind': _opt(),
          // `w:customMarkFollows`: o símbolo é o texto que segue a chamada
          // (ex.: "*") e a nota não consome número.
          'customMark': _opt(),
          // rPr original da chamada, para o round-trip.
          'refRun': _opt(),
          // `<w:footnote>` original e a assinatura do `noteDoc` importado:
          // nota intocada volta byte a byte.
          'word': _opt(),
          'noteSignature': _opt(),
        },
      ),
      // Comentário (`w:commentReference` + o `w:comment` de comments.xml).
      // O intervalo comentado é delimitado por `opaqueInline`s
      // `w:commentRangeStart`/`w:commentRangeEnd` com o mesmo id; o TEXTO do
      // comentário viaja no átomo (`noteDoc`), como na nota de rodapé.
      'comment': NodeSpec(
        inline: true,
        group: 'inline',
        atom: true,
        attrs: {
          'commentId': _opt(),
          'author': _opt(),
          'initials': _opt(),
          // ISO-8601 (`w:date`).
          'date': _opt(),
          'noteDoc': _opt(),
          'refRun': _opt(),
          // `<w:comment>` original e a assinatura do conteúdo importado.
          'word': _opt(),
          'noteSignature': _opt(),
        },
      ),
      'text': NodeSpec(group: 'inline'),
    },
    marks: {
      'bold': MarkSpec(),
      'italic': MarkSpec(),
      'underline': MarkSpec(),
      'strike': MarkSpec(),
      'code': MarkSpec(code: true),
      'script': MarkSpec(attrs: {'value': AttributeSpec()}), // sub | super
      'color': MarkSpec(attrs: {'value': AttributeSpec()}),
      'background': MarkSpec(attrs: {'value': AttributeSpec()}),
      'font': MarkSpec(attrs: {'value': AttributeSpec()}),
      'size': MarkSpec(attrs: {'value': AttributeSpec()}),
      // `w:rPr/w:spacing` preservado em twips assinados. CSS/DOM pode
      // converter na borda, mas o modelo editável não perde precisão OOXML.
      'letterSpacing': MarkSpec(attrs: {'twips': AttributeSpec()}),
      'link': MarkSpec(
        attrs: {'href': AttributeSpec()},
        inclusive: false,
      ),
      // Efeitos de texto do WordArt (`w14:*`): `xml` é o verbatim que volta
      // ao arquivo; as demais chaves são o desenho JÁ resolvido (`fill`,
      // `outline`, `outlineWidthPt`, `shadow`…, ver `resolveTextEffects`).
      'textEffect': MarkSpec(attrs: {'value': AttributeSpec()}),
      // Atributos inline não mapeados: `{nome: valor, ...}` verbatim.
      'opaqueAttrs': MarkSpec(attrs: {'attrs': AttributeSpec()}),
    },
  ));
}
