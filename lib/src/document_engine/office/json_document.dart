/// Persistência do documento como JSON — com imagens EMBUTIDAS ou SEPARADAS.
///
/// O [OfficeDocumentSnapshot] já é autocontido: reabrir e regravar o `.docx`
/// não precisa dos bytes originais. Esta camada resolve o que sobra para
/// guardá-lo num banco:
///
/// * **[OfficeJsonAssetMode.embedded]** — um JSON único. Imagens (e demais
///   binários do pacote: fontes embutidas, OLE) viajam em base64 dentro do
///   documento. É o modo simples: uma coluna `jsonb`/`text` basta.
/// * **[OfficeJsonAssetMode.separate]** — o JSON leva só REFERÊNCIAS
///   (`dq-asset:sha256:<hex>`) e os bytes saem num mapa à parte
///   ([OfficeJsonDocument.assets]), para a aplicação gravar numa tabela de
///   blobs, num storage de objetos ou num CDN. O mesmo brasão usado em 300
///   despachos é gravado uma vez só (o id é o SHA-256 do conteúdo), e o JSON
///   do documento fica pequeno o bastante para versionar e comparar.
///
/// A mesma imagem costuma existir duas vezes no snapshot — como `data:` URI
/// no nó `image` (o que o editor desenha) e como parte binária do pacote
/// (`word/media/image1.png`, o que o `.docx` exporta). No modo separado as
/// duas viram a MESMA referência, porque o id é o hash do conteúdo.
///
/// ```dart
/// // Gravar
/// final saved = officeSnapshotToJson(snapshot,
///     mode: OfficeJsonAssetMode.separate);
/// await db.salvarDocumento(saved.encode());
/// for (final asset in saved.assets.values) {
///   await db.salvarBlob(asset.id, asset.mediaType, asset.bytes);
/// }
///
/// // Reabrir
/// final snapshot = await officeSnapshotFromJsonAsync(textoDoBanco,
///     loadAsset: (ref) => db.lerBlob(ref.id));
/// ```
library;

import 'dart:convert';
import 'dart:typed_data';

import 'sha256.dart';
import 'snapshot.dart';

/// Como os binários do documento são gravados no JSON.
enum OfficeJsonAssetMode {
  /// Base64 dentro do próprio JSON (um único documento autocontido).
  embedded,

  /// Só referências no JSON; os bytes vão para [OfficeJsonDocument.assets].
  separate,
}

/// Prefixo das referências de asset dentro do JSON no modo separado.
const String officeJsonAssetScheme = 'dq-asset:';

/// Um binário do documento (imagem, fonte embutida, objeto OLE…).
final class OfficeJsonAsset {
  OfficeJsonAsset({
    required this.id,
    required this.mediaType,
    required this.bytes,
  });

  /// `sha256:<hex>` do conteúdo — estável e deduplicável.
  final String id;

  /// MIME quando conhecido (`image/png`); `application/octet-stream` caso
  /// contrário.
  final String mediaType;

  final Uint8List bytes;

  int get size => bytes.length;

  /// `data:` URI equivalente, útil para quem quer desenhar o asset direto.
  String toDataUri() => 'data:$mediaType;base64,${base64Encode(bytes)}';

  @override
  String toString() => 'OfficeJsonAsset($id, $mediaType, $size bytes)';
}

/// Referência a um asset ausente do JSON (modo separado).
final class OfficeJsonAssetRef {
  const OfficeJsonAssetRef({
    required this.id,
    required this.mediaType,
    this.size,
  });

  final String id;
  final String mediaType;
  final int? size;

  /// O hash hexadecimal, sem o prefixo `sha256:` — conveniente como chave
  /// de arquivo/objeto.
  String get hash => id.startsWith('sha256:') ? id.substring(7) : id;

  @override
  bool operator ==(Object other) =>
      other is OfficeJsonAssetRef && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'OfficeJsonAssetRef($id)';
}

/// Busca os bytes de um asset no armazenamento da aplicação.
///
/// Devolver `null` é erro de integridade (o JSON referencia algo que não
/// existe): a importação lança [OfficeSnapshotFormatException] dizendo qual.
typedef OfficeJsonAssetLoader = Future<Uint8List?> Function(
    OfficeJsonAssetRef ref);

/// O resultado de [officeSnapshotToJson].
final class OfficeJsonDocument {
  OfficeJsonDocument({
    required this.json,
    required this.mode,
    Map<String, OfficeJsonAsset>? assets,
  }) : assets = assets ?? const {};

  /// O documento serializável (`jsonEncode` direto).
  final Map<String, dynamic> json;

  final OfficeJsonAssetMode mode;

  /// Os binários extraídos, por id. Vazio no modo embutido.
  final Map<String, OfficeJsonAsset> assets;

  /// O JSON em texto. Sem [pretty], compacto (o que se grava no banco).
  String encode({bool pretty = false}) => pretty
      ? const JsonEncoder.withIndent('  ').convert(json)
      : jsonEncode(json);

  /// As referências que este JSON carrega (vazio no modo embutido).
  List<OfficeJsonAssetRef> get assetRefs => officeJsonAssetRefs(json);
}

/// Serializa o snapshot para JSON, embutindo ou separando os binários.
OfficeJsonDocument officeSnapshotToJson(
  OfficeDocumentSnapshot snapshot, {
  OfficeJsonAssetMode mode = OfficeJsonAssetMode.embedded,
}) {
  final json = snapshot.toJson();
  if (mode == OfficeJsonAssetMode.embedded) {
    return OfficeJsonDocument(json: json, mode: mode);
  }
  final assets = <String, OfficeJsonAsset>{};
  final mediaByAsset = _mediaTypesByAsset(snapshot);

  // 1. Binários do pacote (`resources.assets`): os bytes saem, fica a ficha.
  final resources = (json['resources'] as Map).cast<String, dynamic>();
  final packageAssets = <Map<String, dynamic>>[];
  for (final asset in snapshot.resources.assets) {
    final id = '${asset['id']}';
    final data = asset['data'];
    if (asset['encoding'] != 'base64' || data is! String) {
      // Já externo (snapshot reaproveitado) ou formato desconhecido: passa
      // adiante como está — nunca descartar o que não se entende.
      packageAssets.add(Map<String, dynamic>.from(asset));
      continue;
    }
    final bytes = base64Decode(data);
    final mediaType = mediaByAsset[id] ?? 'application/octet-stream';
    assets.putIfAbsent(
        id, () => OfficeJsonAsset(id: id, mediaType: mediaType, bytes: bytes));
    packageAssets.add({
      'id': id,
      'encoding': 'external',
      'mediaType': mediaType,
      'size': bytes.length,
    });
  }
  resources['assets'] = packageAssets;
  json['resources'] = resources;

  // 2. `data:` URIs dentro das árvores (imagens desenhadas pelo editor).
  json['roots'] = _mapStrings(json['roots'], (value) {
    final parsed = _parseDataUri(value);
    if (parsed == null) return value;
    final id = 'sha256:${sha256Hex(parsed.bytes)}';
    assets.putIfAbsent(
        id,
        () => OfficeJsonAsset(
            id: id, mediaType: parsed.mediaType, bytes: parsed.bytes));
    return '$officeJsonAssetScheme$id;${parsed.mediaType}';
  });

  json['assetMode'] = 'separate';
  return OfficeJsonDocument(json: json, mode: mode, assets: assets);
}

/// Todas as referências externas de um JSON salvo no modo separado — para a
/// aplicação buscar os blobs em lote antes de reabrir.
List<OfficeJsonAssetRef> officeJsonAssetRefs(Object json) {
  final map = _asJsonMap(json);
  final refs = <String, OfficeJsonAssetRef>{};
  final resources = map['resources'];
  if (resources is Map) {
    for (final asset in (resources['assets'] as List?) ?? const []) {
      if (asset is Map && asset['encoding'] == 'external') {
        final id = '${asset['id']}';
        refs[id] = OfficeJsonAssetRef(
          id: id,
          mediaType: '${asset['mediaType'] ?? 'application/octet-stream'}',
          size: (asset['size'] as num?)?.toInt(),
        );
      }
    }
  }
  _visitStrings(map['roots'], (value) {
    final ref = _parseAssetRef(value);
    if (ref != null) refs.putIfAbsent(ref.id, () => ref);
  });
  return refs.values.toList();
}

/// Reabre um JSON (texto ou mapa) com os assets já em memória.
///
/// No modo embutido [assets] é ignorado. No separado, toda referência
/// precisa estar em [assets] (por id `sha256:<hex>`).
OfficeDocumentSnapshot officeSnapshotFromJson(
  Object json, {
  Map<String, Uint8List> assets = const {},
}) {
  final map = _asJsonMap(json);
  if (map['assetMode'] != 'separate') {
    return OfficeDocumentSnapshot.fromJson(map);
  }
  return _rehydrate(map, (ref) {
    final bytes = assets[ref.id] ?? assets[ref.hash];
    if (bytes == null) {
      throw OfficeSnapshotFormatException(
          'asset ausente: ${ref.id} (${ref.mediaType})');
    }
    return bytes;
  });
}

/// Reabre um JSON buscando os assets sob demanda (rede, IndexedDB…).
///
/// Cada id é pedido UMA vez, mesmo que o documento o use em vários lugares.
Future<OfficeDocumentSnapshot> officeSnapshotFromJsonAsync(
  Object json, {
  required OfficeJsonAssetLoader loadAsset,
}) async {
  final map = _asJsonMap(json);
  if (map['assetMode'] != 'separate') {
    return OfficeDocumentSnapshot.fromJson(map);
  }
  final loaded = <String, Uint8List>{};
  for (final ref in officeJsonAssetRefs(map)) {
    final bytes = await loadAsset(ref);
    if (bytes == null) {
      throw OfficeSnapshotFormatException(
          'asset ausente: ${ref.id} (${ref.mediaType})');
    }
    loaded[ref.id] = bytes;
  }
  return officeSnapshotFromJson(map, assets: loaded);
}

// ---------------------------------------------------------------------------

OfficeDocumentSnapshot _rehydrate(
  Map<String, dynamic> map,
  Uint8List Function(OfficeJsonAssetRef ref) bytesOf,
) {
  final copy = Map<String, dynamic>.from(map)..remove('assetMode');
  final resources =
      Map<String, dynamic>.from((copy['resources'] as Map?) ?? const {});
  resources['assets'] = [
    for (final raw in (resources['assets'] as List?) ?? const [])
      if (raw is Map && raw['encoding'] == 'external')
        {
          'id': '${raw['id']}',
          'encoding': 'base64',
          'data': base64Encode(bytesOf(OfficeJsonAssetRef(
            id: '${raw['id']}',
            mediaType: '${raw['mediaType'] ?? 'application/octet-stream'}',
            size: (raw['size'] as num?)?.toInt(),
          ))),
        }
      else
        raw,
  ];
  copy['resources'] = resources;
  copy['roots'] = _mapStrings(copy['roots'], (value) {
    final ref = _parseAssetRef(value);
    if (ref == null) return value;
    return 'data:${ref.mediaType};base64,${base64Encode(bytesOf(ref))}';
  });
  return OfficeDocumentSnapshot.fromJson(copy);
}

Map<String, dynamic> _asJsonMap(Object json) {
  final decoded = json is String ? jsonDecode(json) : json;
  if (decoded is! Map) {
    throw OfficeSnapshotFormatException('o JSON do documento não é um objeto');
  }
  return decoded.cast<String, dynamic>();
}

/// MIME de cada asset do pacote, a partir das partes que o referenciam
/// (`word/media/image1.png` → `image/png`).
Map<String, String> _mediaTypesByAsset(OfficeDocumentSnapshot snapshot) {
  final result = <String, String>{};
  for (final part in snapshot.resources.opaqueParts) {
    if (part['encoding'] != 'assetRef') continue;
    final id = '${part['assetId']}';
    final type = _mediaTypeOfName('${part['uri']}');
    if (type != null) result.putIfAbsent(id, () => type);
  }
  return result;
}

String? _mediaTypeOfName(String name) {
  final dot = name.lastIndexOf('.');
  if (dot < 0) return null;
  return switch (name.substring(dot + 1).toLowerCase()) {
    'png' => 'image/png',
    'jpg' || 'jpeg' => 'image/jpeg',
    'gif' => 'image/gif',
    'bmp' => 'image/bmp',
    'tif' || 'tiff' => 'image/tiff',
    'svg' => 'image/svg+xml',
    'emf' => 'image/x-emf',
    'wmf' => 'image/x-wmf',
    'webp' => 'image/webp',
    'ttf' => 'font/ttf',
    'otf' => 'font/otf',
    'odttf' => 'application/vnd.openxmlformats-officedocument.obfuscatedFont',
    'bin' => 'application/vnd.openxmlformats-officedocument.oleObject',
    _ => null,
  };
}

final RegExp _dataUri =
    RegExp(r'^data:([a-zA-Z0-9.+-]+/[a-zA-Z0-9.+-]+);base64,', caseSensitive: false);

({String mediaType, Uint8List bytes})? _parseDataUri(String value) {
  // Strings curtas nunca são imagens; o teste barato evita o regex no texto
  // corrido de um documento de 500 mil caracteres.
  if (value.length < 32 || !value.startsWith('data:')) return null;
  final match = _dataUri.firstMatch(value);
  if (match == null) return null;
  try {
    final payload = value.substring(match.end).replaceAll(RegExp(r'\s'), '');
    return (
      mediaType: match.group(1)!.toLowerCase(),
      bytes: base64Decode(payload),
    );
  } on FormatException {
    return null; // data URI malformado: fica embutido como veio.
  }
}

OfficeJsonAssetRef? _parseAssetRef(String value) {
  if (!value.startsWith(officeJsonAssetScheme)) return null;
  final body = value.substring(officeJsonAssetScheme.length);
  final semicolon = body.indexOf(';');
  if (semicolon < 0) {
    return OfficeJsonAssetRef(id: body, mediaType: 'application/octet-stream');
  }
  return OfficeJsonAssetRef(
    id: body.substring(0, semicolon),
    mediaType: body.substring(semicolon + 1),
  );
}

Object? _mapStrings(Object? value, String Function(String value) transform) {
  if (value is String) return transform(value);
  if (value is Map) {
    return <String, dynamic>{
      for (final entry in value.entries)
        '${entry.key}': _mapStrings(entry.value, transform),
    };
  }
  if (value is List) {
    return [for (final item in value) _mapStrings(item, transform)];
  }
  return value;
}

void _visitStrings(Object? value, void Function(String value) visit) {
  if (value is String) {
    visit(value);
  } else if (value is Map) {
    for (final item in value.values) {
      _visitStrings(item, visit);
    }
  } else if (value is List) {
    for (final item in value) {
      _visitStrings(item, visit);
    }
  }
}
