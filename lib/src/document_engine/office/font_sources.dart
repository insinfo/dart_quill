/// Peças prontas para a APLICAÇÃO fornecer fontes ao editor e ao PDF.
///
/// O pacote não carrega nenhuma fonte de texto: um TTF de Arial/Calibri pesa
/// centenas de KB por variante e cada sistema tem a sua política (licença,
/// CDN, fontes metricamente compatíveis). Quem incorpora o editor diz ONDE
/// estão os arquivos e QUAIS famílias o documento pode usar; o pacote cuida
/// de pedir só o que o documento usa, uma vez por arquivo, e de entregar as
/// faces ao compositor, ao browser e ao PDF.
///
/// O desenho segue o que o new_sali já faz no PDF do Quill
/// (`PdfFontSources` + `normalizeSaliPdfFontFamily`): um catálogo de
/// arquivos por família/variante e uma política de famílias permitidas com
/// apelidos (`Arimo` → `arial`, `Calibri Light` → `calibri`).
///
/// ```dart
/// final loader = officeFontLoaderFromSources(
///   {
///     'Arial': const OfficeFontSources(
///       regular: 'fonts/LiberationSans-Regular.ttf',
///       bold: 'fonts/LiberationSans-Bold.ttf',
///       italic: 'fonts/LiberationSans-Italic.ttf',
///       boldItalic: 'fonts/LiberationSans-BoldItalic.ttf',
///     ),
///     'Calibri': const OfficeFontSources(regular: 'fonts/Carlito-Regular.ttf',
///         bold: 'fonts/Carlito-Bold.ttf'),
///   },
///   fetch: (path) => http.readBytes(Uri.parse('/assets/$path')),
///   policy: const OfficeFontPolicy(
///     aliases: {'arimo': 'Arial', 'helvetica': 'Arial'},
///     fallbackFamily: 'Arial', // família fora do catálogo desenha em Arial
///   ),
/// );
/// // no editor
/// OfficeWordEditorOptions(fontLoader: loader);
/// // no backend
/// final pdf = await officeSnapshotToPdf(snapshot, fontLoader: loader);
/// ```
library;

import 'dart:async';
import 'dart:typed_data';

import '../layout/fonts.dart';
import '../model/index.dart';
import 'docx_codec.dart';
import 'font_library.dart';
import 'pdf_service.dart';
import 'schema.dart';
import 'snapshot.dart';

/// Como a aplicação lê os bytes de um arquivo de fonte (rede, asset,
/// sistema de arquivos). `null` = não existe.
typedef OfficeFontBytesFetcher = FutureOr<Uint8List?> Function(String source);

/// Os arquivos de UMA família, por variante. Variantes ausentes caem na
/// mais próxima (negrito-itálico → negrito → regular), como o Word faz com
/// negrito sintético.
final class OfficeFontSources {
  const OfficeFontSources({
    required this.regular,
    this.bold,
    this.italic,
    this.boldItalic,
  });

  final String regular;
  final String? bold;
  final String? italic;
  final String? boldItalic;

  /// O arquivo para a variante pedida, com a escada de substituição.
  String sourceFor({bool bold = false, bool italic = false}) {
    if (bold && italic) {
      return boldItalic ?? this.bold ?? this.italic ?? regular;
    }
    if (bold) return this.bold ?? regular;
    if (italic) return this.italic ?? regular;
    return regular;
  }
}

/// Quais famílias o documento pode usar e como nomes estranhos se resolvem.
final class OfficeFontPolicy {
  const OfficeFontPolicy({
    this.allowedFamilies,
    this.aliases = const {},
    this.fallbackFamily,
  });

  /// Famílias aceitas (comparação sem caixa). `null` = qualquer uma.
  final Set<String>? allowedFamilies;

  /// Apelidos → família canônica (`'arimo': 'Arial'`). Chaves sem caixa.
  final Map<String, String> aliases;

  /// Para onde vai uma família não permitida/desconhecida. `null` = deixa o
  /// editor seguir com a métrica compatível (nenhuma face é carregada).
  final String? fallbackFamily;

  /// Normaliza um nome vindo do documento ou do CSS
  /// (`"Arial", sans-serif` → `Arial`) e aplica apelidos e permissões.
  ///
  /// Devolve `null` quando a família não é permitida e não há fallback.
  String? resolve(String family) {
    final name = officeCleanFontFamily(family);
    if (name.isEmpty) return fallbackFamily;
    final aliased = _lookup(aliases, name) ?? name;
    final allowed = allowedFamilies;
    if (allowed == null ||
        allowed.any((item) => item.toLowerCase() == aliased.toLowerCase())) {
      return aliased;
    }
    return fallbackFamily;
  }

  static String? _lookup(Map<String, String> map, String key) {
    final lower = key.toLowerCase();
    for (final entry in map.entries) {
      if (entry.key.toLowerCase() == lower) return entry.value;
    }
    return null;
  }
}

/// `"Arial", sans-serif` → `Arial`; `'Times New Roman'` → `Times New Roman`.
String officeCleanFontFamily(String family) {
  final first = family.split(',').first.trim();
  if (first.length >= 2 &&
      (first.startsWith('"') && first.endsWith('"') ||
          first.startsWith("'") && first.endsWith("'"))) {
    return first.substring(1, first.length - 1).trim();
  }
  return first;
}

/// Um [OfficeFontLoader] a partir de um catálogo de arquivos.
///
/// Resolução de cada pedido: família do documento → [policy] → família do
/// catálogo; se não houver, tenta os apelidos METRICAMENTE compatíveis do
/// registro (`Calibri` → `Carlito`) quando [useMetricAliases]. Cada arquivo
/// é buscado UMA vez, mesmo que duas famílias apontem para ele.
OfficeFontLoader officeFontLoaderFromSources(
  Map<String, OfficeFontSources> families, {
  required OfficeFontBytesFetcher fetch,
  OfficeFontPolicy? policy,
  bool useMetricAliases = true,
}) {
  final catalog = {
    for (final entry in families.entries) entry.key.toLowerCase(): entry.value
  };
  final cache = <String, Future<Uint8List?>>{};
  Future<Uint8List?> fetchOnce(String source) => cache.putIfAbsent(
      source, () => Future<Uint8List?>.sync(() => fetch(source)));

  return (request) async {
    final candidates = <String>[];
    final resolved = policy == null ? request.family : policy.resolve(request.family);
    if (resolved == null) return null;
    candidates.add(resolved);
    if (useMetricAliases) candidates.addAll(request.aliases);
    if (policy?.fallbackFamily != null) candidates.add(policy!.fallbackFamily!);
    for (final family in candidates) {
      final sources = catalog[officeCleanFontFamily(family).toLowerCase()];
      if (sources == null) continue;
      final bytes = await fetchOnce(
          sources.sourceFor(bold: request.bold, italic: request.italic));
      if (bytes != null && bytes.isNotEmpty) return bytes;
    }
    return null;
  };
}

/// Tenta cada loader em ordem até um responder com bytes (ex.: cache local
/// do browser primeiro, servidor depois).
OfficeFontLoader officeFontLoaderChain(List<OfficeFontLoader> loaders) =>
    (request) async {
      for (final loader in loaders) {
        try {
          final bytes = await loader(request);
          if (bytes != null && bytes.isNotEmpty) return bytes;
        } catch (_) {
          // Um elo quebrado não derruba os demais.
        }
      }
      return null;
    };

/// Um loader de faces já em memória, por família/variante (testes, apps que
/// empacotam as fontes no próprio bundle).
OfficeFontLoader officeFontLoaderFromFaces(Iterable<LayoutFontFace> faces) {
  final set = LayoutFontSet(List.of(faces));
  return (request) async {
    for (final family in [request.family, ...request.aliases]) {
      final face =
          set.faceFor(family, bold: request.bold, italic: request.italic);
      if (face != null) return face.bytes;
    }
    return null;
  };
}

/// As faces de que [doc] (e as raízes [extra]: cabeçalhos, rodapés) precisa,
/// buscadas por [loader]. É a ponte do caminho SEM editor.
Future<LayoutFontSet> officeLoadDocumentFonts(
  PMNode doc, {
  Iterable<PMNode> extra = const [],
  required OfficeFontLoader loader,
}) async {
  final library = OfficeFontLibrary(loader: loader);
  await library.ensureForDocument(doc, extraDocuments: extra);
  return library.fontSet;
}

/// Snapshot → PDF no backend, com as fontes que o documento usa.
///
/// É a versão "uma chamada" de: decodificar as raízes, pedir as faces ao
/// [fontLoader], compor e renderizar. Sem loader, sai com as métricas
/// compatíveis e as fontes padrão do PDF.
Future<OfficePdfResult> officeSnapshotToPdf(
  OfficeDocumentSnapshot snapshot, {
  OfficeFontLoader? fontLoader,
  String title = 'Documento',
  Schema? schema,
}) async {
  final resolved = schema ?? officeQuillSchema();
  var fonts = const LayoutFontSet([]);
  if (fontLoader != null) {
    fonts = await officeLoadDocumentFonts(
      PMNode.fromJSON(resolved, snapshot.body),
      extra: [
        ...OfficeDocxCodec.regionVariantsOf(snapshot.headers, resolved).values,
        ...OfficeDocxCodec.regionVariantsOf(snapshot.footers, resolved).values,
      ],
      loader: fontLoader,
    );
  }
  return OfficePdfService(title: title, fonts: fonts, schema: resolved)
      .fromSnapshot(snapshot);
}
