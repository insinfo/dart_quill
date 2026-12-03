@TestOn('vm')
library;

import 'dart:convert';
import 'package:dart_quill/src/document_engine/office/table_style.dart';
import 'package:dart_quill/dart_quill_office.dart';
import 'package:dart_quill/src/office/document/zip/zip_archive.dart';
import 'package:test/test.dart';
import '../../../support/conditional_table_fixture.dart';

void main() {
  test('table run and paragraph styles cascade before direct formatting',
      () async {
    final schema = officeQuillSchema();
    final codec = OfficeDocxCodec(schema: schema);
    final bytes = conditionalTableTextFixture();
    final snapshot = codec.import(bytes).snapshot;
    final doc = PMNode.fromJSON(schema, snapshot.body);
    final table = doc.firstChild!;
    PMNode paragraph(int r, int c) => table.child(r).child(c).firstChild!;
    dynamic mark(PMNode p, String name) => p.firstChild!.marks
        .where((m) => m.type.name == name)
        .firstOrNull
        ?.attrs['value'];
    expect(paragraph(0, 0).attrs['style']['align'], 'center');
    expect(mark(paragraph(0, 0), 'font'), 'Courier New');
    expect(mark(paragraph(0, 0), 'size'), '18.0pt');
    expect(mark(paragraph(0, 0), 'color'), '#002060');
    expect(paragraph(0, 0).firstChild!.marks.any((m) => m.type.name == 'bold'),
        true);
    expect(
        paragraph(0, 0).firstChild!.marks.any((m) => m.type.name == 'italic'),
        false);
    expect(mark(paragraph(0, 1), 'font'), 'Arial');
    expect(mark(paragraph(0, 1), 'size'), '10.0pt');
    expect(paragraph(0, 1).firstChild!.marks.any((m) => m.type.name == 'bold'),
        false);
    expect(paragraph(1, 0).attrs['style']['align'], 'right');
    expect(mark(paragraph(1, 0), 'size'), '14.0pt');
    expect(
        paragraph(1, 0).firstChild!.marks.any((m) => m.type.name == 'italic'),
        true);
    expect(
        PMNode.fromJSON(schema, (await codec.importAsync(bytes)).snapshot.body)
            .toJSON(),
        doc.toJSON());
    expect(codec.exportEdited(snapshot, doc), orderedEquals(bytes));
    final edited = (EditorState.create(EditorStateConfig(doc: doc)).tr
          ..insertText('!', 4))
        .doc;
    for (final saved in [
      codec.exportEdited(snapshot, edited),
      await codec.exportEditedFromDocxAsync(bytes, snapshot.sourceMap, edited)
    ]) {
      final zip = ZipArchive.decodeBytes(saved);
      final xml = zip.readString('word/document.xml')!;
      // Only the deliberately direct exception carries typography in the body.
      expect(RegExp('<w:rFonts').allMatches(xml), hasLength(1));
      expect(RegExp('<w:sz ').allMatches(xml), hasLength(1));
      expect(RegExp('<w:jc ').allMatches(xml), isEmpty);
      expect(
          zip.readBytes('word/styles.xml'),
          orderedEquals(
              ZipArchive.decodeBytes(bytes).readBytes('word/styles.xml')!));
      final reopened =
          PMNode.fromJSON(schema, codec.import(saved).snapshot.body);
      expect(
          reopened.firstChild!.firstChild!.firstChild!.firstChild!
              .attrs['style']['align'],
          'center');
      expect(reopened.textContent, edited.textContent);
    }
  });
  test(
      'paragraph and character styles override the table; text-only regions are parsed',
      () {
    final zip = ZipArchive.decodeBytes(conditionalTableTextFixture());
    zip.setFile(
        'word/styles.xml',
        utf8.encode(zip
            .readString('word/styles.xml')!
            .replaceFirst(
                '</w:styles>',
                '<w:style w:type="paragraph" w:styleId="Override"><w:pPr><w:jc w:val="left"/></w:pPr><w:rPr><w:sz w:val="30"/></w:rPr></w:style>'
                    '<w:style w:type="character" w:styleId="Accent"><w:rPr><w:i/><w:color w:val="008000"/></w:rPr></w:style></w:styles>')
            .replaceFirst('<w:tblStylePr w:type="band1Horz">',
                '<w:tblStylePr w:type="lastRow"><w:rPr><w:b/><w:sz w:val="40"/></w:rPr></w:tblStylePr><w:tblStylePr w:type="band1Horz">')));
    var body =
        zip.readString('word/document.xml')!.replaceFirst('04A0', '04E0');
    body = body
        .replaceFirst(
            '<w:p>', '<w:p><w:pPr><w:pStyle w:val="Override"/></w:pPr>')
        .replaceFirst('<w:r><w:t>Linha 1, coluna 1',
            '<w:r><w:rPr><w:rStyle w:val="Accent"/></w:rPr><w:t>Linha 1, coluna 1');
    zip.setFile('word/document.xml', utf8.encode(body));
    final schema = officeQuillSchema();
    final doc = PMNode.fromJSON(schema,
        OfficeDocxCodec(schema: schema).import(zip.encode()).snapshot.body);
    final p = doc.firstChild!.firstChild!.firstChild!.firstChild!;
    expect(p.attrs['style']['align'], 'left');
    expect(
        p.firstChild!.marks
            .firstWhere((m) => m.type.name == 'size')
            .attrs['value'],
        '15.0pt');
    expect(
        p.firstChild!.marks
            .firstWhere((m) => m.type.name == 'color')
            .attrs['value'],
        '#008000');
    expect(p.firstChild!.marks.any((m) => m.type.name == 'italic'), true);
    final last = doc.firstChild!.lastChild!.firstChild!.firstChild!;
    expect(
        last.firstChild!.marks
            .firstWhere((m) => m.type.name == 'size')
            .attrs['value'],
        '20.0pt');
    expect(last.firstChild!.marks.any((m) => m.type.name == 'bold'), true);
  });

  test(
      'direct edits override inherited typography and persist without flattening other runs',
      () {
    final schema = officeQuillSchema();
    final codec = OfficeDocxCodec(schema: schema);
    final bytes = conditionalTableTextFixture();
    final snapshot = codec.import(bytes).snapshot;
    final doc = PMNode.fromJSON(schema, snapshot.body);
    final tr = EditorState.create(EditorStateConfig(doc: doc)).tr;
    tr.removeMark(4, 9, schema.marks['bold']!);
    tr.addMark(4, 9, schema.marks['size']!.create({'value': '22pt'}));
    final p = tr.doc.firstChild!.firstChild!.firstChild!.firstChild!;
    tr.setNodeMarkup(3, null, {
      ...p.attrs,
      'style': {...p.attrs['style'] as Map, 'align': 'left'}
    });
    final saved = codec.exportEdited(snapshot, tr.doc);
    final reopened = PMNode.fromJSON(schema, codec.import(saved).snapshot.body);
    final result = reopened.firstChild!.firstChild!.firstChild!.firstChild!;
    expect(result.attrs['style']['align'], 'left');
    expect(result.firstChild!.marks.any((m) => m.type.name == 'bold'), false);
    expect(
        result.firstChild!.marks
            .firstWhere((m) => m.type.name == 'size')
            .attrs['value'],
        '22.0pt');
    expect(result.lastChild!.marks.any((m) => m.type.name == 'bold'), true);
    final xml = ZipArchive.decodeBytes(saved).readString('word/document.xml')!;
    expect(RegExp('<w:rFonts').allMatches(xml), hasLength(1));
    expect(RegExp('<w:jc ').allMatches(xml), hasLength(1));
  });

  test('conditional paragraph indentation merges sides but replaces hanging',
      () {
    final result = mergeTableStyleProperties({
      'paragraph': {
        'indent': {'leftTwips': 100, 'hangingTwips': 300},
        'spacing': {'beforeTwips': 60, 'afterTwips': 80}
      },
      'run': {'bold': true, 'italic': true},
    }, {
      'paragraph': {
        'indent': {'firstLineTwips': 0},
        'spacing': {'afterTwips': 0}
      },
      'run': {'bold': false},
    });
    expect(
        result['paragraph']['indent'], {'leftTwips': 100, 'firstLineTwips': 0});
    expect(
        result['paragraph']['spacing'], {'beforeTwips': 60, 'afterTwips': 0});
    expect(result['run'], {'bold': false, 'italic': true});
  });
  test(
      'copying a styled paragraph out of its table materializes its appearance',
      () {
    final schema = officeQuillSchema();
    final codec = OfficeDocxCodec(schema: schema);
    final bytes = conditionalTableTextFixture();
    final snapshot = codec.import(bytes).snapshot;
    final doc = PMNode.fromJSON(schema, snapshot.body);
    final p = doc.firstChild!.firstChild!.firstChild!.firstChild!;
    final tr = EditorState.create(EditorStateConfig(doc: doc)).tr
      ..insert(doc.content.size, p);
    final saved = codec.exportEdited(snapshot, tr.doc);
    final reopened = PMNode.fromJSON(schema, codec.import(saved).snapshot.body);
    final copied = reopened.lastChild!;
    expect(copied.attrs['style']['align'], 'center');
    expect(
        copied.firstChild!.marks
            .firstWhere((m) => m.type.name == 'font')
            .attrs['value'],
        'Courier New');
    expect(copied.firstChild!.marks.any((m) => m.type.name == 'bold'), true);
    final standalone = codec.exportDocument(doc);
    final standaloneDoc =
        PMNode.fromJSON(schema, codec.import(standalone).snapshot.body);
    expect(
        standaloneDoc
            .firstChild!.firstChild!.firstChild!.firstChild!.firstChild!.marks
            .firstWhere((m) => m.type.name == 'font')
            .attrs['value'],
        'Courier New');
  });
}
