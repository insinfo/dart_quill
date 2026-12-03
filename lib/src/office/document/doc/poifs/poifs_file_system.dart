// Port of org.apache.poi.poifs.filesystem.POIFSFileSystem
// (Apache POI, Apache-2.0).
//
// Copiado do port `poe` (lib/src/poifs/filesystem/poifs_file_system.dart,
// mesmo autor) e reduzido ao caminho de LEITURA: o conversor de `.doc` só
// precisa abrir o contêiner e ler os streams `WordDocument`, `0Table`/`1Table`
// e `Data`. A escrita (`createPackage`), cripto e macros VBA do `poe` ficaram
// de fora para não inchar o pacote.
library;

import 'dart:typed_data';

import 'header_block.dart';
import 'little_endian.dart';
import 'property.dart';

/// Sistema de arquivos OLE2/CFB somente leitura.
class POIFSFileSystem {
  final Uint8List rawData;
  late final HeaderBlock header;
  late final List<int> _fat;
  late final List<int> _miniFat;
  late final Uint8List _miniStream;
  late final PropertyTable propertyTable;

  POIFSFileSystem._(this.rawData) {
    _parse();
  }

  /// Abre um contêiner OLE2 a partir de bytes. Lança [FormatException] se
  /// a assinatura ou a estrutura forem inválidas.
  factory POIFSFileSystem.open(Uint8List bytes) {
    if (!hasOle2Magic(bytes)) {
      throw const FormatException(
          'Formato inválido: não é um arquivo OLE2/CFB.');
    }
    return POIFSFileSystem._(bytes);
  }

  Property get root => propertyTable.root;

  void _parse() {
    header = HeaderBlock.parse(rawData);
    final sectorSize = header.bigBlockSize;
    _fat = _readFat(sectorSize);
    propertyTable =
        PropertyTable.parse(readSectorChain(header.propertyStart, sectorSize));
    _miniFat = _readMiniFat(sectorSize);
    final root = propertyTable.root;
    if (root.startBlock >= 0 && root.size > 0) {
      final fullMini = readSectorChain(root.startBlock, sectorSize);
      _miniStream = fullMini.length > root.size
          ? Uint8List.sublistView(fullMini, 0, root.size)
          : fullMini;
    } else {
      _miniStream = Uint8List(0);
    }
  }

  List<int> _readFat(int sectorSize) {
    final fat = <int>[];
    final intsPerSector = sectorSize ~/ 4;
    final fatSectorIndices = <int>[
      for (final idx in header.bATArray)
        if (idx >= 0) idx,
    ];
    // DIFAT: setores extras com índices de FAT, encadeados pelo último int.
    if (header.xbatCount > 0 && header.xbatStart >= 0) {
      var current = header.xbatStart;
      final visited = <int>{};
      while (current >= 0 && visited.add(current)) {
        final offset = (current + 1) * sectorSize;
        if (offset + sectorSize > rawData.length) break;
        for (var i = 0; i < intsPerSector - 1; i++) {
          final idx = LittleEndian.getInt(rawData, offset + i * 4);
          if (idx >= 0) fatSectorIndices.add(idx);
        }
        current = LittleEndian.getInt(
            rawData, offset + (intsPerSector - 1) * 4);
      }
    }
    for (final fatSectorIdx in fatSectorIndices) {
      final offset = (fatSectorIdx + 1) * sectorSize;
      if (offset + sectorSize > rawData.length) break;
      for (var i = 0; i < intsPerSector; i++) {
        fat.add(LittleEndian.getInt(rawData, offset + i * 4));
      }
    }
    return fat;
  }

  List<int> _readMiniFat(int sectorSize) {
    if (header.sbatCount == 0 || header.sbatStart < 0) return const [];
    final data = readSectorChain(header.sbatStart, sectorSize);
    return <int>[
      for (var i = 0; i < data.length ~/ 4; i++)
        LittleEndian.getInt(data, i * 4),
    ];
  }

  /// Lê uma cadeia inteira de setores principais.
  Uint8List readSectorChain(int startSector, int sectorSize) {
    if (startSector < 0) return Uint8List(0);
    final builder = BytesBuilder(copy: false);
    var current = startSector;
    final visited = <int>{};
    while (current >= 0 && visited.add(current)) {
      final offset = (current + 1) * sectorSize;
      if (offset >= rawData.length) break;
      final end = offset + sectorSize <= rawData.length
          ? offset + sectorSize
          : rawData.length;
      builder.add(Uint8List.sublistView(rawData, offset, end));
      if (current >= _fat.length) break;
      // Sentinelas do CFB (ENDOFCHAIN=-2, FREESECT=-1, FATSECT=-3,
      // DIFSECT=-4) são negativas; ponteiros válidos são >= 0.
      current = _fat[current];
    }
    return builder.toBytes();
  }

  /// Lê uma cadeia de mini setores (64 bytes) do mini stream.
  Uint8List readMiniSectorChain(int startMiniSector, int size) {
    if (startMiniSector < 0 || _miniStream.isEmpty) return Uint8List(0);
    const miniSectorSize = 64;
    final builder = BytesBuilder(copy: false);
    var current = startMiniSector;
    final visited = <int>{};
    while (current >= 0 && visited.add(current)) {
      final offset = current * miniSectorSize;
      if (offset >= _miniStream.length) break;
      final end = offset + miniSectorSize <= _miniStream.length
          ? offset + miniSectorSize
          : _miniStream.length;
      builder.add(Uint8List.sublistView(_miniStream, offset, end));
      if (current >= _miniFat.length) break;
      current = _miniFat[current];
    }
    final result = builder.toBytes();
    return result.length > size
        ? Uint8List.sublistView(result, 0, size)
        : result;
  }

  /// Entrada de documento (stream) com [name] na raiz, ou `null`.
  Property? getDocumentEntry(String name) {
    final entry = root.child(name);
    return entry != null && entry.isDocument ? entry : null;
  }

  /// `true` quando existe uma entrada (stream ou storage) [name] na raiz.
  bool hasEntry(String name) => root.child(name) != null;

  /// Bytes de um stream da raiz, ou `null` se não existir.
  Uint8List? readStream(String name) {
    final entry = getDocumentEntry(name);
    return entry == null ? null : getPropertyData(entry);
  }

  /// Bytes brutos de uma entrada de documento.
  Uint8List getPropertyData(Property entry) {
    if (entry.size < header.miniStreamCutoff) {
      return readMiniSectorChain(entry.startBlock, entry.size);
    }
    final full = readSectorChain(entry.startBlock, header.bigBlockSize);
    return full.length > entry.size
        ? Uint8List.sublistView(full, 0, entry.size)
        : full;
  }
}
