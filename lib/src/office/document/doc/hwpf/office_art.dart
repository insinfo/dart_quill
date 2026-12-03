// Port parcial de org.apache.poi.ddf (EscherRecord, EscherContainerRecord,
// EscherBSERecord, EscherBlipRecord, EscherMetafileBlip, EscherOptRecord,
// EscherSpRecord) e de org.apache.poi.hwpf.model.PICF,
// PICFAndOfficeArtData, FSPA, FSPATable e OfficeArtContent
// (Apache POI, Apache-2.0).
//
// Só o que é preciso para tirar as imagens de um `.doc`:
//  * imagens EM LINHA: caractere 0x01 com sprmCPicLocation → PICF no stream
//    Data, seguido do SpContainer e dos FBSE/blips;
//  * imagens FLUTUANTES: caractere 0x08 → FSPA (PlcSpaMom/PlcSpaHdr) →
//    spid → forma no OfficeArtDgContainer (DggInfo) → propriedade pib →
//    FBSE do BStore → blip embutido ou no stream WordDocument (foDelay).
library;

import 'dart:typed_data';

import '../../zip/codecs/zlib/inflate.dart';
import '../poifs/little_endian.dart';

/// Registro OfficeArt (cabeçalho de 8 bytes + dados).
class ArtRecord {
  final int ver;
  final int instance;
  final int type;

  /// Offset do cabeçalho.
  final int offset;

  /// Tamanho dos dados (sem o cabeçalho).
  final int length;
  final List<ArtRecord> children;

  ArtRecord(this.ver, this.instance, this.type, this.offset, this.length,
      this.children);

  int get dataStart => offset + 8;
  int get end => dataStart + length;
  bool get isContainer => ver == 0xF;

  /// Primeiro descendente (busca em profundidade) do tipo [recType].
  ArtRecord? find(int recType) {
    for (final c in children) {
      if (c.type == recType) return c;
      final nested = c.find(recType);
      if (nested != null) return nested;
    }
    return null;
  }

  /// Todos os descendentes do tipo [recType].
  Iterable<ArtRecord> findAll(int recType) sync* {
    for (final c in children) {
      if (c.type == recType) yield c;
      yield* c.findAll(recType);
    }
  }
}

/// Lê um registro em [offset] (e, se for contêiner, seus filhos).
ArtRecord? readArtRecord(Uint8List data, int offset, int limit, [int depth = 0]) {
  if (offset < 0 || offset + 8 > limit || offset + 8 > data.length) return null;
  final verInstance = LittleEndian.getUShort(data, offset);
  final type = LittleEndian.getUShort(data, offset + 2);
  final length = LittleEndian.getUInt(data, offset + 4);
  final ver = verInstance & 0x0F;
  final instance = verInstance >> 4;
  final end = offset + 8 + length;
  final children = <ArtRecord>[];
  if (ver == 0xF && depth < 32) {
    var at = offset + 8;
    final childLimit = end < limit ? end : limit;
    while (at + 8 <= childLimit) {
      final child = readArtRecord(data, at, childLimit, depth + 1);
      if (child == null || child.length < 0) break;
      children.add(child);
      at = child.end;
    }
  }
  return ArtRecord(ver, instance, type, offset, length, children);
}

/// Imagem extraída de um blip.
class BlipImage {
  final Uint8List bytes;

  /// Extensão (png, jpeg, emf, wmf, pict, bmp, tiff).
  final String extension;
  final String contentType;

  const BlipImage(this.bytes, this.extension, this.contentType);

  bool get isRaster =>
      extension == 'png' || extension == 'jpeg' || extension == 'bmp' ||
      extension == 'tiff';
}

/// Tipos de blip ([MS-ODRAW] 2.2.23 e seguintes).
const int _blipEmf = 0xF01A;
const int _blipWmf = 0xF01B;
const int _blipPict = 0xF01C;
const int _blipJpeg = 0xF01D;
const int _blipPng = 0xF01E;
const int _blipDib = 0xF01F;
const int _blipTiff = 0xF029;
const int _blipJpegCmyk = 0xF02A;
const int _recBse = 0xF007;

bool isBlipType(int type) => type >= 0xF018 && type <= 0xF117;

/// Extrai a imagem de um registro de blip (ou de um FBSE com blip
/// embutido). [delayStream] é o stream onde ficam blips "atrasados"
/// (WordDocument), usado quando o FBSE não embute o blip.
BlipImage? blipFromRecord(Uint8List data, ArtRecord record,
    {Uint8List? delayStream}) {
  if (record.type == _recBse) {
    return _blipFromBse(data, record, delayStream: delayStream);
  }
  if (!isBlipType(record.type)) return null;
  final uids = (record.instance & 1) == 1 ? 2 : 1;
  var at = record.dataStart + 16 * uids;
  final end = record.end <= data.length ? record.end : data.length;
  switch (record.type) {
    case _blipEmf:
    case _blipWmf:
    case _blipPict:
      // OfficeArtMetafileHeader (34 bytes): cbSize, rcBounds, ptSize,
      // cbSave, compression (0 = deflate, 0xFE = nenhuma), filter.
      if (at + 34 > end) return null;
      final cbSave = LittleEndian.getUInt(data, at + 28);
      final compression = LittleEndian.getUByte(data, at + 32);
      at += 34;
      final payloadEnd = at + cbSave <= end ? at + cbSave : end;
      var bytes = Uint8List.fromList(Uint8List.sublistView(data, at, payloadEnd));
      if (compression == 0) {
        final inflated = inflateZlib(bytes);
        if (inflated == null) return null;
        bytes = inflated;
      }
      return switch (record.type) {
        _blipEmf => BlipImage(bytes, 'emf', 'image/x-emf'),
        _blipWmf => BlipImage(bytes, 'wmf', 'image/x-wmf'),
        _ => BlipImage(bytes, 'pict', 'image/pict'),
      };
    case _blipJpeg:
    case _blipJpegCmyk:
    case _blipPng:
    case _blipDib:
    case _blipTiff:
      at += 1; // tag
      if (at >= end) return null;
      final bytes = Uint8List.fromList(Uint8List.sublistView(data, at, end));
      return switch (record.type) {
        _blipPng => BlipImage(bytes, 'png', 'image/png'),
        _blipDib => BlipImage(_dibToBmp(bytes), 'bmp', 'image/bmp'),
        _blipTiff => BlipImage(bytes, 'tiff', 'image/tiff'),
        _ => BlipImage(bytes, 'jpeg', 'image/jpeg'),
      };
    default:
      return null;
  }
}

BlipImage? _blipFromBse(Uint8List data, ArtRecord bse, {Uint8List? delayStream}) {
  // FBSE: btWin32, btMacOS, rgbUid(16), tag(2), size(4), cRef(4),
  // foDelay(4), unused1, cbName, unused2, unused3 = 36 bytes + nome.
  if (bse.dataStart + 36 > data.length) return null;
  final size = LittleEndian.getUInt(data, bse.dataStart + 20);
  final foDelay = LittleEndian.getUInt(data, bse.dataStart + 28);
  final cbName = LittleEndian.getUByte(data, bse.dataStart + 33);
  final embeddedAt = bse.dataStart + 36 + cbName;
  if (embeddedAt + 8 <= bse.end) {
    final blip = readArtRecord(data, embeddedAt, bse.end);
    if (blip != null) return blipFromRecord(data, blip);
  }
  final delay = delayStream;
  if (delay != null && size > 0 && foDelay + 8 <= delay.length) {
    final blip = readArtRecord(delay, foDelay, delay.length);
    if (blip != null) return blipFromRecord(delay, blip);
  }
  return null;
}

/// Descomprime um fluxo zlib (cabeçalho de 2 bytes + deflate).
Uint8List? inflateZlib(Uint8List bytes) {
  if (bytes.length < 2) return null;
  try {
    final hasHeader = (bytes[0] & 0x0F) == 8 && ((bytes[0] << 8) | bytes[1]) % 31 == 0;
    final raw = hasHeader ? Uint8List.sublistView(bytes, 2) : bytes;
    return Inflate(raw).getBytes();
  } catch (_) {
    return null;
  }
}

/// DIB → BMP: acrescenta o BITMAPFILEHEADER de 14 bytes.
Uint8List _dibToBmp(Uint8List dib) {
  if (dib.length < 40) return dib;
  final headerSize = LittleEndian.getUInt(dib, 0);
  final bitCount = LittleEndian.getUShort(dib, 14);
  var clrUsed = LittleEndian.getUInt(dib, 32);
  if (clrUsed == 0 && bitCount <= 8) clrUsed = 1 << bitCount;
  final compression = LittleEndian.getUInt(dib, 16);
  final masks = compression == 3 && headerSize == 40 ? 12 : 0;
  final offBits = 14 + headerSize + masks + clrUsed * 4;
  final out = Uint8List(14 + dib.length);
  final view = ByteData.sublistView(out);
  out[0] = 0x42; // B
  out[1] = 0x4D; // M
  view.setUint32(2, out.length, Endian.little);
  view.setUint32(10, offBits, Endian.little);
  out.setRange(14, out.length, dib);
  return out;
}

/// PICF ([MS-DOC] 2.9.193): cabeçalho de uma imagem no stream Data.
class Picf {
  final int lcb;
  final int cbHeader;
  final int mm;
  final int dxaGoal;
  final int dyaGoal;
  final int mx;
  final int my;
  final int dxaCropLeft;
  final int dyaCropTop;
  final int dxaCropRight;
  final int dyaCropBottom;

  const Picf(this.lcb, this.cbHeader, this.mm, this.dxaGoal, this.dyaGoal,
      this.mx, this.my, this.dxaCropLeft, this.dyaCropTop, this.dxaCropRight,
      this.dyaCropBottom);

  static const int size = 68;

  static Picf read(Uint8List data, int offset) => Picf(
        LittleEndian.getInt(data, offset),
        LittleEndian.getUShort(data, offset + 0x4),
        LittleEndian.getShort(data, offset + 0x6),
        LittleEndian.getShort(data, offset + 0x1c),
        LittleEndian.getShort(data, offset + 0x1e),
        LittleEndian.getUShort(data, offset + 0x20),
        LittleEndian.getUShort(data, offset + 0x22),
        LittleEndian.getShort(data, offset + 0x24),
        LittleEndian.getShort(data, offset + 0x26),
        LittleEndian.getShort(data, offset + 0x28),
        LittleEndian.getShort(data, offset + 0x2a),
      );

  /// Largura exibida em twips (`getDxaGoal`, escala mx em milésimos e
  /// recortes).
  int get widthTwips {
    final scale = mx == 0 ? 1000 : mx;
    return ((dxaGoal - dxaCropLeft - dxaCropRight) * scale / 1000).round();
  }

  int get heightTwips {
    final scale = my == 0 ? 1000 : my;
    return ((dyaGoal - dyaCropTop - dyaCropBottom) * scale / 1000).round();
  }
}

/// Imagem em linha lida do stream Data.
class InlinePicture {
  final Picf picf;
  final BlipImage? image;

  /// Descrição alternativa (propriedade wzDescription da forma), se houver.
  final String? description;

  const InlinePicture(this.picf, this.image, this.description);
}

/// `PICFAndOfficeArtData`: PICF + (nome) + SpContainer + FBSE/blips.
InlinePicture? readInlinePicture(Uint8List dataStream, int start) {
  if (start < 0 || start + Picf.size > dataStream.length) return null;
  final picf = Picf.read(dataStream, start);
  if (picf.lcb <= Picf.size || start + picf.lcb > dataStream.length) {
    return InlinePicture(picf, null, null);
  }
  final limit = start + picf.lcb;
  var offset = start + Picf.size;
  if (picf.mm != 0x64 && picf.mm != 0x66) {
    // Imagem antiga (METAFILEPICT): sem OfficeArt.
    return InlinePicture(picf, null, null);
  }
  if (picf.mm == 0x66) {
    final cch = LittleEndian.getUByte(dataStream, offset);
    offset += 1 + cch;
  }
  final shape = readArtRecord(dataStream, offset, limit);
  if (shape == null) return InlinePicture(picf, null, null);
  final description = shape.type == 0xF004 ? shapeDescription(dataStream, shape) : null;
  offset = shape.end;
  BlipImage? image;
  while (offset + 8 <= limit) {
    final record = readArtRecord(dataStream, offset, limit);
    if (record == null) break;
    if (record.type != _recBse && !isBlipType(record.type)) break;
    image ??= blipFromRecord(dataStream, record);
    offset = record.end;
  }
  return InlinePicture(picf, image, description);
}

/// Propriedades OPT (e TertiaryOPT) de um SpContainer: pid → valor.
Map<int, int> shapeProperties(Uint8List data, ArtRecord spContainer) {
  final props = <int, int>{};
  for (final child in spContainer.children) {
    if (child.type != 0xF00B && child.type != 0xF122) continue;
    final count = child.instance;
    for (var i = 0; i < count; i++) {
      final at = child.dataStart + i * 6;
      if (at + 6 > child.end) break;
      final opid = LittleEndian.getUShort(data, at);
      props[opid & 0x3FFF] = LittleEndian.getInt(data, at + 2);
    }
  }
  return props;
}

/// Propriedades de matriz (IMsoArray): o tamanho gravado no FOPTE às vezes
/// exclui o cabeçalho de 6 bytes (`EscherArrayProperty.setArrayData`).
const Set<int> _arrayProperties = {
  0x0145, 0x0146, 0x0151, 0x0152, 0x0153, 0x0156, 0x0157, 0x0197, 0x01CF,
  0x0383, 0x03A0,
};

/// Dados da propriedade complexa [pid] de um SpContainer, ou `null`.
///
/// Os dados complexos vêm logo depois da tabela de FOPTEs, na ordem das
/// propriedades com fComplex ([MS-ODRAW] 2.2.9 OfficeArtFOPT).
Uint8List? complexProperty(Uint8List data, ArtRecord spContainer, int pid) {
  for (final child in spContainer.children) {
    if (child.type != 0xF00B && child.type != 0xF122) continue;
    final count = child.instance;
    final end = child.end <= data.length ? child.end : data.length;
    var complexAt = child.dataStart + count * 6;
    for (var i = 0; i < count; i++) {
      final at = child.dataStart + i * 6;
      if (at + 6 > end) break;
      final opid = LittleEndian.getUShort(data, at);
      if (opid & 0x8000 == 0) continue;
      final id = opid & 0x3FFF;
      var size = LittleEndian.getInt(data, at + 2);
      if (size < 0) return null;
      if (_arrayProperties.contains(id) && size >= 0 && complexAt + 6 <= end) {
        final n = LittleEndian.getUShort(data, complexAt);
        final elementSize = _arrayElementSize(LittleEndian.getShort(data, complexAt + 4));
        if (n * elementSize == size) size += 6;
      }
      if (id == pid) {
        if (complexAt + size > end) return null;
        return Uint8List.sublistView(data, complexAt, complexAt + size);
      }
      complexAt += size;
    }
  }
  return null;
}

/// Tamanho real de um elemento de IMsoArray (cbElem negativo = 0xFFF0 →
/// 4 bytes, como no `getActualSizeOfElements` do POI).
int _arrayElementSize(int cbElem) => cbElem < 0 ? (-cbElem) >> 2 : cbElem;

/// Elementos de uma propriedade de matriz (IMsoArray): nElems, nElemsAlloc,
/// cbElem e os elementos.
List<Uint8List>? arrayElements(Uint8List? bytes) {
  if (bytes == null || bytes.length < 6) return null;
  final n = LittleEndian.getUShort(bytes, 0);
  final size = _arrayElementSize(LittleEndian.getShort(bytes, 4));
  if (size <= 0) return null;
  return [
    for (var i = 0; i < n && 6 + (i + 1) * size <= bytes.length; i++)
      Uint8List.sublistView(bytes, 6 + i * size, 6 + (i + 1) * size),
  ];
}

/// Texto UTF-16LE (terminado em nulo) da propriedade complexa [pid].
String? complexString(Uint8List data, ArtRecord spContainer, int pid) {
  final bytes = complexProperty(data, spContainer, pid);
  if (bytes == null) return null;
  final chars = <int>[
    for (var k = 0; k + 1 < bytes.length; k += 2) LittleEndian.getUShort(bytes, k),
  ];
  final nul = chars.indexOf(0);
  if (nul >= 0) chars.removeRange(nul, chars.length);
  return chars.isEmpty ? null : String.fromCharCodes(chars);
}

/// Texto da propriedade complexa wzDescription (0x0381), se presente.
String? shapeDescription(Uint8List data, ArtRecord spContainer) =>
    complexString(data, spContainer, 0x0381);

/// OfficeArtFSP ([MS-ODRAW] 2.2.40): tipo (instance), spid e flags.
class ShapeHeader {
  /// MSOSPT: tipo de forma predefinida (0 = livre ou grupo).
  final int type;
  final int spid;
  final int flags;

  const ShapeHeader(this.type, this.spid, this.flags);

  bool get isGroup => flags & 0x0001 != 0;
  bool get isChild => flags & 0x0002 != 0;
  bool get isPatriarch => flags & 0x0004 != 0;
  bool get isDeleted => flags & 0x0008 != 0;
  bool get isOle => flags & 0x0010 != 0;
  bool get flipH => flags & 0x0040 != 0;
  bool get flipV => flags & 0x0080 != 0;
  bool get isConnector => flags & 0x0100 != 0;
  bool get isBackground => flags & 0x0400 != 0;
}

/// Cabeçalho FSP de um SpContainer.
ShapeHeader? shapeHeader(Uint8List data, ArtRecord spContainer) {
  for (final c in spContainer.children) {
    if (c.type == 0xF00A && c.dataStart + 8 <= data.length) {
      return ShapeHeader(c.instance, LittleEndian.getInt(data, c.dataStart),
          LittleEndian.getInt(data, c.dataStart + 4));
    }
  }
  return null;
}

/// Retângulo (left, top, right, bottom) de um registro de 16 bytes.
(int, int, int, int)? _rect(Uint8List data, ArtRecord? record) {
  if (record == null || record.length < 16 || record.dataStart + 16 > data.length) {
    return null;
  }
  return (
    LittleEndian.getInt(data, record.dataStart),
    LittleEndian.getInt(data, record.dataStart + 4),
    LittleEndian.getInt(data, record.dataStart + 8),
    LittleEndian.getInt(data, record.dataStart + 12),
  );
}

/// OfficeArtChildAnchor (0xF00F): posição de uma forma filha no sistema de
/// coordenadas do grupo.
(int, int, int, int)? childAnchor(Uint8List data, ArtRecord spContainer) =>
    _rect(data, spContainer.children.where((c) => c.type == 0xF00F).firstOrNull);

/// OfficeArtFSPGR (0xF009): sistema de coordenadas de um grupo.
(int, int, int, int)? groupCoordinates(Uint8List data, ArtRecord spContainer) =>
    _rect(data, spContainer.children.where((c) => c.type == 0xF009).firstOrNull);

/// FSPA ([MS-DOC] 2.9.86): âncora de uma forma flutuante.
class Fspa {
  final int cp;
  final int spid;
  final int xaLeft;
  final int yaTop;
  final int xaRight;
  final int yaBottom;
  final int flags;

  const Fspa(this.cp, this.spid, this.xaLeft, this.yaTop, this.xaRight,
      this.yaBottom, this.flags);

  /// bx: 0 margem, 1 página, 2 coluna.
  int get bx => (flags & 0x0006) >> 1;

  /// by: 0 margem, 1 página, 2 parágrafo.
  int get by => (flags & 0x0018) >> 3;

  /// wr: 0/2 quadrado, 1 em cima e embaixo, 3 nenhum, 4 justo, 5 através.
  int get wr => (flags & 0x01E0) >> 5;
  bool get belowText => flags & 0x4000 != 0;
}

/// Conteúdo OfficeArt do documento (DggInfo): BStore e desenhos.
class OfficeArtContent {
  final Uint8List table;
  final ArtRecord? dgg;
  final List<ArtRecord> bses;

  /// Desenhos por dgglbl (0 = documento principal, 1 = cabeçalhos).
  final Map<int, ArtRecord> drawings;

  OfficeArtContent._(this.table, this.dgg, this.bses, this.drawings);

  factory OfficeArtContent.read(Uint8List table, int fc, int lcb) {
    if (fc <= 0 || lcb <= 0 || fc + lcb > table.length) {
      return OfficeArtContent._(table, null, const [], const {});
    }
    final end = fc + lcb;
    final dgg = readArtRecord(table, fc, end);
    final bses = <ArtRecord>[
      if (dgg != null)
        for (final c in dgg.find(0xF001)?.children ?? const <ArtRecord>[])
          if (c.type == _recBse) c,
    ];
    final drawings = <int, ArtRecord>{};
    var at = dgg?.end ?? end;
    while (at + 9 <= end) {
      final label = table[at];
      final dg = readArtRecord(table, at + 1, end);
      if (dg == null || dg.type != 0xF002) break;
      drawings[label] = dg;
      at = dg.end;
    }
    return OfficeArtContent._(table, dgg, bses, drawings);
  }

  /// SpContainer da forma [spid] no desenho [label].
  ArtRecord? shape(int label, int spid) {
    final dg = drawings[label];
    if (dg == null) return null;
    for (final sp in dg.findAll(0xF004)) {
      final fsp = sp.children.where((c) => c.type == 0xF00A).firstOrNull;
      if (fsp != null &&
          fsp.dataStart + 4 <= table.length &&
          LittleEndian.getInt(table, fsp.dataStart) == spid) {
        return sp;
      }
    }
    return null;
  }

  /// OfficeArtSpgrContainer do grupo cuja forma-grupo é [spid] (a FSPA de
  /// um grupo aponta para a primeira forma do contêiner, a que tem
  /// fGroup e o OfficeArtFSPGR), ou `null` se a forma não for um grupo.
  ArtRecord? groupContainer(int label, int spid) {
    final dg = drawings[label];
    if (dg == null) return null;
    for (final spgr in dg.findAll(0xF003)) {
      final first = spgr.children.firstOrNull;
      if (first == null || first.type != 0xF004) continue;
      final header = shapeHeader(table, first);
      if (header != null && header.spid == spid && header.isGroup) return spgr;
    }
    return null;
  }

  /// Imagem da forma [spid] (propriedade pib → FBSE), ou `null` se a forma
  /// não for uma imagem.
  BlipImage? pictureOf(int label, int spid, Uint8List wordDocument) {
    final sp = shape(label, spid);
    return sp == null ? null : pictureOfShape(sp, wordDocument);
  }

  /// Imagem de um SpContainer (propriedade pib → FBSE), ou `null`.
  BlipImage? pictureOfShape(ArtRecord sp, Uint8List wordDocument) {
    final pib = shapeProperties(table, sp)[0x0104];
    if (pib == null || pib < 1 || pib > bses.length) return null;
    return blipFromRecord(table, bses[pib - 1], delayStream: wordDocument);
  }

  /// Propriedades (FOPT) da forma [spid], ou `null` se ela não existir.
  Map<int, int>? propertiesOf(int label, int spid) {
    final sp = shape(label, spid);
    return sp == null ? null : shapeProperties(table, sp);
  }

  /// `true` quando a forma tem caixa de texto (propriedade lTxid).
  bool hasTextBox(int label, int spid) {
    final sp = shape(label, spid);
    if (sp == null) return false;
    return shapeProperties(table, sp).containsKey(0x0080) ||
        sp.children.any((c) => c.type == 0xF00D);
  }
}
