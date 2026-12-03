/// Comentários — utilitários compartilhados pelo compositor, pelo codec DOCX
/// e pelo editor.
///
/// O modelo segue o do Word: o trecho comentado fica entre dois marcadores
/// `opaqueInline` (`w:commentRangeStart`/`w:commentRangeEnd`, mesmo `w:id`)
/// e o comentário em si é um átomo `comment` (o `w:commentReference`) logo
/// depois do fim do trecho, com o texto dentro (`attrs.noteDoc`). Apagar o
/// átomo apaga o comentário; desfazer o traz de volta com o texto.
library;

import '../model/index.dart';

/// Nome do nó no schema.
const String officeCommentNodeName = 'comment';

final Expando<List<PMNode>> _commentsCache = Expando('officeComments');

/// Os átomos de comentário dentro de [node], em ordem de documento
/// (memorizado por instância, como as notas de rodapé).
List<PMNode> officeCommentsIn(PMNode node) {
  final cached = _commentsCache[node];
  if (cached != null) return cached;
  final List<PMNode> result;
  if (node.type.name == officeCommentNodeName) {
    result = [node];
  } else if (node.isLeaf || node.isText) {
    result = const [];
  } else {
    final found = <PMNode>[];
    for (var i = 0; i < node.childCount; i++) {
      found.addAll(officeCommentsIn(node.child(i)));
    }
    result = found.isEmpty ? const [] : List.unmodifiable(found);
  }
  _commentsCache[node] = result;
  return result;
}

final RegExp _idAttr = RegExp(r'w:id="(-?\d+)"');

/// Marcador de intervalo de comentário: `(start, id)`; null para qualquer
/// outro nó.
({bool start, String id})? officeCommentMarkerOf(PMNode node) {
  if (node.type.name != 'opaqueInline') return null;
  final insert = node.attrs['insert'];
  if (insert is! Map) return null;
  final qname = insert['qname'];
  final start = qname == 'w:commentRangeStart';
  if (!start && qname != 'w:commentRangeEnd') return null;
  final id = _idAttr.firstMatch('${insert['officeXml'] ?? ''}')?.group(1);
  return id == null ? null : (start: start, id: id);
}

/// Um marcador `w:commentRangeStart`/`w:commentRangeEnd` novo.
PMNode officeCommentRangeMarker(Schema schema, String id,
    {required bool start}) {
  final qname = start ? 'w:commentRangeStart' : 'w:commentRangeEnd';
  return schema.node('opaqueInline', {
    'insert': {'qname': qname, 'officeXml': '<$qname w:id="$id"/>'},
  });
}

/// O `w:annotationRef` do início do texto do comentário.
bool officeIsAnnotationRef(PMNode node) {
  if (node.type.name != 'opaqueInline') return false;
  final insert = node.attrs['insert'];
  return insert is Map && insert['qname'] == 'w:annotationRef';
}

/// O conteúdo do comentário como documento PM; ausente/corrompido vira um
/// comentário vazio.
PMNode officeCommentContent(PMNode comment) {
  final schema = comment.type.schema;
  final raw = comment.attrs['noteDoc'];
  if (raw is Map) {
    try {
      final doc = PMNode.fromJSON(schema, Map<String, dynamic>.from(raw));
      if (doc.type.name == 'doc' && doc.childCount > 0) return doc;
    } catch (_) {
      // cai no documento vazio abaixo
    }
  }
  return officeNewCommentContent(schema);
}

/// O texto de um comentário novo: um parágrafo "Texto de comentário" que
/// começa com o `w:annotationRef`, como o Word grava. Cada linha de [text]
/// vira um parágrafo.
PMNode officeNewCommentContent(Schema schema, {String text = ''}) {
  final lines = text.split('\n');
  return schema.node('doc', null, Fragment.fromArray([
    for (var i = 0; i < lines.length; i++)
      schema.node(
        'paragraph',
        {
          'word': {'styleId': 'CommentText'},
        },
        Fragment.fromArray([
          if (i == 0)
            schema.node('opaqueInline', {
              'insert': {
                'qname': 'w:annotationRef',
                'officeXml': '<w:annotationRef/>',
                'runContent': true,
              }
            }),
          if (lines[i].isNotEmpty) schema.text(lines[i]),
        ]),
      ),
  ]));
}

/// Texto plano do comentário.
String officeCommentText(PMNode comment) {
  final doc = officeCommentContent(comment);
  return [
    for (var i = 0; i < doc.childCount; i++) doc.child(i).textContent,
  ].join('\n').trim();
}

/// Um `w:id` livre para um comentário novo (maior entre átomos e marcadores,
/// mais um).
String officeNextCommentId(PMNode doc) {
  var max = -1;
  doc.descendants((node, pos, parent, index) {
    String? id;
    if (node.type.name == officeCommentNodeName) {
      id = '${node.attrs['commentId']}';
    } else if (officeCommentMarkerOf(node) case final marker?) {
      id = marker.id;
    }
    final value = int.tryParse(id ?? '');
    if (value != null && value > max) max = value;
    return true;
  });
  return '${max + 1}';
}

/// Comentários ABERTOS no início de cada bloco de texto (por identidade),
/// para o compositor realçar trechos que atravessam parágrafos. Null quando
/// o documento não tem marcador de comentário nenhum.
Map<PMNode, Set<String>>? officeCommentOpenRanges(PMNode doc) {
  var any = false;
  final result = Map<PMNode, Set<String>>.identity();
  var open = <String>{};
  doc.descendants((node, pos, parent, index) {
    if (node.type.name == 'textBox' || node.type.name == 'footnote') {
      return false;
    }
    if (!node.isTextblock) return true;
    result[node] = open.isEmpty ? const {} : Set.unmodifiable(open);
    for (var i = 0; i < node.childCount; i++) {
      final marker = officeCommentMarkerOf(node.child(i));
      if (marker == null) continue;
      any = true;
      open = {...open};
      if (marker.start) {
        open.add(marker.id);
      } else {
        open.remove(marker.id);
      }
    }
    return false;
  });
  return any ? result : null;
}
