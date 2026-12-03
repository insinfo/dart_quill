// Port of org.apache.poi.poifs.property.Property / PropertyTable
// (Apache POI, Apache-2.0).
//
// Copiado do port `poe` (lib/src/poifs/property/property.dart e
// property_table.dart), reduzido à leitura. O nome da entrada é decodificado
// como UTF-16LE, que é o que o formato CFB grava (o POI usa
// `StringUtil.getFromUnicodeLE`).
library;

import 'dart:typed_data';

import 'little_endian.dart';

/// Tipo da entrada do diretório CFB.
enum PropertyType {
  empty(0),
  directory(1),
  document(2),
  root(5);

  final int value;
  const PropertyType(this.value);

  static PropertyType fromValue(int v) => PropertyType.values
      .firstWhere((t) => t.value == v, orElse: () => PropertyType.empty);
}

/// Uma entrada (128 bytes) da tabela de propriedades.
class Property {
  static const int propertySize = 128;

  final String name;
  final PropertyType type;
  final int previousChildIndex;
  final int nextChildIndex;
  final int childPropertyIndex;
  final int startBlock;
  final int size;

  /// Filhos (só para diretórios/raiz), preenchidos por [PropertyTable].
  final List<Property> children = [];

  Property._(this.name, this.type, this.previousChildIndex,
      this.nextChildIndex, this.childPropertyIndex, this.startBlock, this.size);

  bool get isDirectory =>
      type == PropertyType.directory || type == PropertyType.root;
  bool get isDocument => type == PropertyType.document;

  factory Property.parse(Uint8List data, int offset) {
    final nameLen = LittleEndian.getUShort(data, offset + 64);
    final chars = <int>[];
    // nameLen inclui o terminador nulo; no máximo 64 bytes (32 unidades).
    final limit = nameLen.clamp(0, 64);
    for (var i = 0; i + 1 < limit; i += 2) {
      final ch = LittleEndian.getUShort(data, offset + i);
      if (ch == 0) break;
      chars.add(ch);
    }
    return Property._(
      String.fromCharCodes(chars),
      PropertyType.fromValue(LittleEndian.getUByte(data, offset + 66)),
      LittleEndian.getInt(data, offset + 68),
      LittleEndian.getInt(data, offset + 72),
      LittleEndian.getInt(data, offset + 76),
      LittleEndian.getInt(data, offset + 116),
      // O tamanho é de 32 bits na versão 3; a parte alta (v4) é ignorada,
      // como no POI.
      LittleEndian.getUInt(data, offset + 120),
    );
  }

  /// Filho com [name] (comparação sem diferenciar maiúsculas, como o
  /// `hasEntryCaseInsensitive` do POI).
  Property? child(String name) {
    final upper = name.toUpperCase();
    for (final c in children) {
      if (c.name.toUpperCase() == upper) return c;
    }
    return null;
  }
}

/// Tabela de propriedades: a raiz e a árvore de diretórios.
class PropertyTable {
  final Property root;
  final List<Property> properties;

  PropertyTable._(this.root, this.properties);

  static PropertyTable parse(Uint8List propertyData) {
    final count = propertyData.length ~/ Property.propertySize;
    final props = <Property>[
      for (var i = 0; i < count; i++)
        Property.parse(propertyData, i * Property.propertySize),
    ];
    if (props.isEmpty || props[0].type != PropertyType.root) {
      throw const FormatException(
          'Tabela de propriedades OLE2 inválida (entrada raiz ausente).');
    }
    final root = props[0];
    _populateChildren(props, root, <int>{0});
    return PropertyTable._(root, props);
  }

  static void _populateChildren(
      List<Property> all, Property dir, Set<int> ancestors) {
    final startIdx = dir.childPropertyIndex;
    if (startIdx < 0 || startIdx >= all.length) return;
    final visited = <int>{};
    // Percurso iterativo da árvore vermelho-preta de irmãos: um arquivo
    // malformado com ciclo não pode estourar a pilha.
    final stack = <int>[startIdx];
    while (stack.isNotEmpty) {
      final idx = stack.removeLast();
      if (idx < 0 || idx >= all.length || !visited.add(idx)) continue;
      final node = all[idx];
      if (node.type != PropertyType.empty) {
        dir.children.add(node);
        if (node.isDirectory && !ancestors.contains(idx)) {
          _populateChildren(all, node, {...ancestors, idx});
        }
      }
      stack
        ..add(node.nextChildIndex)
        ..add(node.previousChildIndex);
    }
  }
}
