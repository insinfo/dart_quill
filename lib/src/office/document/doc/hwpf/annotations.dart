// Comentários (anotações) de um documento Word 97–2003.
//
// O POI não tem um modelo de comentários no HWPF; a leitura segue o
// [MS-DOC] diretamente:
//
//  * PlcfandRef (2.8.4): PLC com o CP de cada caractere de referência 0x05
//    no texto principal e uma ATRDPre10 de 30 bytes por comentário
//    (iniciais, índice do autor, lTagBkmk da faixa comentada);
//  * PlcfandTxt (2.8.5): CPs do início de cada história no subdocumento de
//    anotações (ccpAtn), com a guarda no fim;
//  * GrpXstAtnOwners (2.2.3): nomes dos autores (Xst em sequência);
//  * SttbfAtnBkmk (2.8.?) + PlcfAtnBkf/PlcfAtnBkl: a faixa comentada é um
//    "marcador de anotação" cujo ATNBE.lTag casa com o lTagBkmk da ATRD;
//  * fcAtrdExtra (FibRgFcLcb2002): ATRDPost10 com o DTTM do comentário.
library;

import 'dart:typed_data';

import '../poifs/little_endian.dart';
import 'fib.dart';
import 'plex.dart';

/// Um comentário: referência no texto principal, autoria e faixa.
class DocAnnotation {
  /// CP (no texto principal) do caractere de referência 0x05.
  final int refCp;

  /// Iniciais do autor (xstUsrInitl, até 9 caracteres).
  final String initials;

  /// Nome do autor (GrpXstAtnOwners[ibst]), se houver.
  final String? author;

  /// Faixa comentada [rangeStart, rangeEnd) em CP, quando o comentário
  /// marca um trecho (e não só um ponto).
  final int? rangeStart;
  final int? rangeEnd;

  /// Data (DTTM do ATRDPost10), quando gravada.
  final DateTime? date;

  const DocAnnotation(this.refCp, this.initials, this.author, this.rangeStart,
      this.rangeEnd, this.date);
}

/// Tabela de comentários: [annotations] em ordem de CP e as histórias.
class AnnotationTable {
  final List<DocAnnotation> annotations;

  /// CPs (relativos ao subdocumento de anotações) das histórias; a
  /// história i é [textCps[i], textCps[i + 1]).
  final List<int> textCps;

  const AnnotationTable(this.annotations, this.textCps);

  static const AnnotationTable empty = AnnotationTable([], []);

  static AnnotationTable read(Uint8List table, FileInformationBlock fib) {
    if (fib.ccpAtn <= 0) return empty;
    final refs = PlexOfCps.read(
        table, fib.fc(FibField.plcfandRef), fib.lcb(FibField.plcfandRef), 30);
    if (refs.length == 0) return empty;
    final textCps = PlexOfCps.readCps(
        table, fib.fc(FibField.plcfandTxt), fib.lcb(FibField.plcfandTxt));
    final owners = _readOwners(table, fib.fc(FibField.grpXstAtnOwners),
        fib.lcb(FibField.grpXstAtnOwners));
    final ranges = _readRanges(table, fib);
    final dates = _readDates(table, fib, refs.length);
    final result = <DocAnnotation>[];
    for (var i = 0; i < refs.length; i++) {
      final node = refs.nodes[i];
      final b = node.bytes;
      // ATRDPre10: xstUsrInitl (Xst de 20 bytes: cch + 9 caracteres), ibst,
      // bitsNotUsed, grfNotUsed, lTagBkmk.
      final cch = LittleEndian.getUShort(b, 0).clamp(0, 9);
      final initials = String.fromCharCodes(
          [for (var k = 0; k < cch; k++) LittleEndian.getUShort(b, 2 + k * 2)]);
      final ibst = LittleEndian.getUShort(b, 20);
      final tag = LittleEndian.getInt(b, 26);
      final range = tag == -1 ? null : ranges[tag];
      result.add(DocAnnotation(
        node.start,
        initials,
        ibst < owners.length ? owners[ibst] : null,
        range?.$1,
        range?.$2,
        i < dates.length ? dates[i] : null,
      ));
    }
    return AnnotationTable(result, textCps);
  }

  /// GrpXstAtnOwners: Xst (cch de 16 bits + UTF-16) em sequência.
  static List<String> _readOwners(Uint8List table, int fc, int lcb) {
    if (lcb <= 0 || fc < 0 || fc + lcb > table.length) return const [];
    final result = <String>[];
    var at = fc;
    final end = fc + lcb;
    while (at + 2 <= end) {
      final cch = LittleEndian.getUShort(table, at);
      at += 2;
      if (at + cch * 2 > end) break;
      result.add(String.fromCharCodes(
          [for (var k = 0; k < cch; k++) LittleEndian.getUShort(table, at + k * 2)]));
      at += cch * 2;
    }
    return result;
  }

  /// lTag → [início, fim) da faixa comentada.
  ///
  /// SttbfAtnBkmk é uma STTB estendida de cadeias vazias cujo dado extra
  /// (cbExtra = 10) é um ATNBE: bmc (2), lTag (4), lTagOld (4). A entrada i
  /// corresponde à entrada i do PlcfAtnBkf (FBKF: ibkl, bkc), e ibkl indexa
  /// o PlcfAtnBkl (só CPs) com o fim.
  static Map<int, (int, int)> _readRanges(Uint8List table, FileInformationBlock fib) {
    final fc = fib.fc(FibField.sttbfAtnBkmk);
    final lcb = fib.lcb(FibField.sttbfAtnBkmk);
    if (lcb < 6 || fc < 0 || fc + lcb > table.length) return const {};
    var at = fc;
    final extended = LittleEndian.getUShort(table, at) == 0xFFFF;
    if (extended) at += 2;
    final count = LittleEndian.getUShort(table, at);
    final cbExtra = LittleEndian.getUShort(table, at + 2);
    at += 4;
    final tags = <int>[];
    final end = fc + lcb;
    for (var i = 0; i < count; i++) {
      if (extended) {
        if (at + 2 > end) break;
        at += 2 + LittleEndian.getUShort(table, at) * 2;
      } else {
        if (at + 1 > end) break;
        at += 1 + table[at];
      }
      if (cbExtra < 6 || at + cbExtra > end) break;
      tags.add(LittleEndian.getInt(table, at + 2));
      at += cbExtra;
    }
    final starts = PlexOfCps.read(
        table, fib.fc(FibField.plcfAtnBkf), fib.lcb(FibField.plcfAtnBkf), 4);
    final ends = PlexOfCps.readCps(
        table, fib.fc(FibField.plcfAtnBkl), fib.lcb(FibField.plcfAtnBkl));
    final result = <int, (int, int)>{};
    for (var i = 0; i < tags.length && i < starts.length; i++) {
      final node = starts.nodes[i];
      final ibkl = LittleEndian.getUShort(node.bytes, 0);
      final end = ibkl < ends.length ? ends[ibkl] : node.start;
      result[tags[i]] = (node.start, end < node.start ? node.start : end);
    }
    return result;
  }

  /// ATRDPost10 (18 bytes): o DTTM fica nos 4 primeiros.
  static List<DateTime?> _readDates(
      Uint8List table, FileInformationBlock fib, int count) {
    final fc = fib.fc(FibField.atrdExtra);
    final lcb = fib.lcb(FibField.atrdExtra);
    if (fib.cbRgFcLcb <= FibField.atrdExtra || lcb < 18 || fc < 0 ||
        fc + lcb > table.length) {
      return const [];
    }
    return [
      for (var i = 0; i < count && (i + 1) * 18 <= lcb; i++)
        dttmToDate(LittleEndian.getInt(table, fc + i * 18)),
    ];
  }
}

/// DTTM ([MS-DOC] 2.9.68): mint (6 bits), hr (5), dom (5), mon (4), yr (9,
/// desde 1900), wdy (3). Zero ou campos inválidos → `null`.
DateTime? dttmToDate(int dttm) {
  final minute = dttm & 0x3F;
  final hour = (dttm >> 6) & 0x1F;
  final day = (dttm >> 11) & 0x1F;
  final month = (dttm >> 16) & 0x0F;
  final year = 1900 + ((dttm >> 20) & 0x1FF);
  if (month < 1 || month > 12 || day < 1 || hour > 23 || minute > 59) {
    return null;
  }
  return DateTime.utc(year, month, day, hour, minute);
}
