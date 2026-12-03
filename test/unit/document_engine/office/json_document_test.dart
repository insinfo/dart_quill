import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_quill/dart_quill_office.dart';
import 'package:test/test.dart';

File? _corpus(String prefix) {
  final dir = Directory('resources');
  if (!dir.existsSync()) return null;
  for (final entity in dir.listSync()) {
    if (entity is File &&
        entity.uri.pathSegments.last.startsWith(prefix) &&
        entity.path.endsWith('.docx')) {
      return entity;
    }
  }
  return null;
}

void main() {
  final etp = _corpus('PGCTIC1_-_ETP_-');
  late OfficeDocumentSnapshot snapshot;

  setUpAll(() {
    if (etp == null) return;
    snapshot = OfficeDocxCodec(schema: officeQuillSchema())
        .import(Uint8List.fromList(etp.readAsBytesSync()), documentId: 'etp')
        .snapshot;
  });

  group('JSON embutido', () {
    test('round-trip textual preserva o envelope inteiro', () {
      final saved = officeSnapshotToJson(snapshot);
      expect(saved.mode, OfficeJsonAssetMode.embedded);
      expect(saved.assets, isEmpty);
      final reopened = officeSnapshotFromJson(saved.encode());
      expect(reopened.contentHash(), snapshot.contentHash());
    }, skip: etp == null ? 'corpus ausente' : false);
  });

  group('JSON com imagens separadas', () {
    test('o JSON não carrega base64 e os assets são deduplicados', () {
      final saved =
          officeSnapshotToJson(snapshot, mode: OfficeJsonAssetMode.separate);
      final text = saved.encode();
      expect(text.contains(';base64,'), isFalse,
          reason: 'nenhuma imagem pode ficar embutida');
      expect(saved.assets, isNotEmpty);
      // ids são SHA-256 do conteúdo: imagem do nó e parte do pacote com os
      // mesmos bytes colapsam numa entrada só.
      for (final asset in saved.assets.values) {
        expect(asset.id, startsWith('sha256:'));
        expect(asset.id.substring(7), sha256Hex(asset.bytes));
      }
      final refs = saved.assetRefs.map((r) => r.id).toSet();
      expect(refs, saved.assets.keys.toSet());
      final images =
          saved.assets.values.where((a) => a.mediaType.startsWith('image/'));
      expect(images, isNotEmpty, reason: 'o ETP tem logotipos');
      // O JSON separado é menor que o embutido.
      expect(text.length,
          lessThan(officeSnapshotToJson(snapshot).encode().length));
    }, skip: etp == null ? 'corpus ausente' : false);

    test('reabrir com os assets devolve o snapshot idêntico', () {
      final saved =
          officeSnapshotToJson(snapshot, mode: OfficeJsonAssetMode.separate);
      final reopened = officeSnapshotFromJson(saved.encode(), assets: {
        for (final asset in saved.assets.values) asset.id: asset.bytes,
      });
      expect(reopened.contentHash(), snapshot.contentHash());
    }, skip: etp == null ? 'corpus ausente' : false);

    test('loader assíncrono é chamado uma vez por asset', () async {
      final saved =
          officeSnapshotToJson(snapshot, mode: OfficeJsonAssetMode.separate);
      final calls = <String>[];
      final reopened = await officeSnapshotFromJsonAsync(
        jsonDecode(saved.encode()) as Map<String, dynamic>,
        loadAsset: (ref) async {
          calls.add(ref.id);
          return saved.assets[ref.id]?.bytes;
        },
      );
      expect(calls.toSet().length, calls.length);
      expect(calls.toSet(), saved.assets.keys.toSet());
      expect(reopened.contentHash(), snapshot.contentHash());
    }, skip: etp == null ? 'corpus ausente' : false);

    test('asset ausente é erro explícito, nunca imagem sumindo', () {
      final saved =
          officeSnapshotToJson(snapshot, mode: OfficeJsonAssetMode.separate);
      expect(() => officeSnapshotFromJson(saved.encode()),
          throwsA(isA<OfficeSnapshotFormatException>()));
    }, skip: etp == null ? 'corpus ausente' : false);

    test('DOCX reconstruído do JSON separado reimporta com o mesmo corpo', () {
      final saved =
          officeSnapshotToJson(snapshot, mode: OfficeJsonAssetMode.separate);
      final reopened = officeSnapshotFromJson(saved.encode(), assets: {
        for (final asset in saved.assets.values) asset.id: asset.bytes,
      });
      final codec = OfficeDocxCodec(schema: officeQuillSchema());
      final docx = codec.export(reopened);
      final again = codec.import(docx, documentId: 'etp').snapshot;
      expect(jsonEncode(again.body), jsonEncode(snapshot.body));
    }, skip: etp == null ? 'corpus ausente' : false);
  });

  test('documento sem binários sai igual nos dois modos', () {
    final schema = officeQuillSchema();
    final doc = schema.node('doc', null, Fragment.from([
      schema.node('paragraph', null, Fragment.from([schema.text('Ofício')])),
    ]));
    final plain = OfficeDocumentSnapshot.fromDocument(doc, documentId: 'x');
    final separate =
        officeSnapshotToJson(plain, mode: OfficeJsonAssetMode.separate);
    expect(separate.assets, isEmpty);
    expect(officeSnapshotFromJson(separate.json).contentHash(),
        plain.contentHash());
  });
}
