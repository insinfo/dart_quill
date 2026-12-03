/// Basic built-in table styles, checked against a blank table saved by Word
/// for macOS. Definitions are standalone so they do not depend on localized
/// Normal Table IDs or on the reserved TableNormal style's ignored children.
/// Theme references retain Word's RGB fallback. Plain Table 5 and the coloured
/// families require theme-font/colour resolution and are not in this set yet.
library;

/// Localize Word's built-in names without overriding a user's renamed style.
String officeTableStyleDisplayName(String name) => switch (name) {
      'Table Grid' => 'Tabela com grade',
      'Grid Table Light' => 'Tabela de Grade Clara',
      'Plain Table 1' => 'Simples Tabela 1',
      'Plain Table 2' => 'Simples Tabela 2',
      'Plain Table 3' => 'Simples Tabela 3',
      'Plain Table 4' => 'Tabela Simples 4',
      _ => name,
    };

const officeBuiltinTableStylesXml = r'''
<w:style w:type="table" w:styleId="TableGrid">
  <w:name w:val="Table Grid" />
  <w:uiPriority w:val="39" />
  <w:pPr>
    <w:spacing w:after="0" w:line="240" w:lineRule="auto" />
  </w:pPr>
  <w:tblPr>
    <w:tblBorders>
      <w:top w:val="single" w:sz="4" w:space="0" w:color="auto" />
      <w:left w:val="single" w:sz="4" w:space="0" w:color="auto" />
      <w:bottom w:val="single" w:sz="4" w:space="0" w:color="auto" />
      <w:right w:val="single" w:sz="4" w:space="0" w:color="auto" />
      <w:insideH w:val="single" w:sz="4" w:space="0" w:color="auto" />
      <w:insideV w:val="single" w:sz="4" w:space="0" w:color="auto" />
    </w:tblBorders>
    <w:tblInd w:w="0" w:type="dxa" />
    <w:tblCellMar>
      <w:top w:w="0" w:type="dxa" />
      <w:left w:w="108" w:type="dxa" />
      <w:bottom w:w="0" w:type="dxa" />
      <w:right w:w="108" w:type="dxa" />
    </w:tblCellMar>
  </w:tblPr>
</w:style>
<w:style w:type="table" w:styleId="TableGridLight">
  <w:name w:val="Grid Table Light" />
  <w:uiPriority w:val="40" />
  <w:pPr>
    <w:spacing w:after="0" w:line="240" w:lineRule="auto" />
  </w:pPr>
  <w:tblPr>
    <w:tblBorders>
      <w:top w:val="single" w:sz="4" w:space="0" w:color="BFBFBF" w:themeColor="background1" w:themeShade="BF" />
      <w:left w:val="single" w:sz="4" w:space="0" w:color="BFBFBF" w:themeColor="background1" w:themeShade="BF" />
      <w:bottom w:val="single" w:sz="4" w:space="0" w:color="BFBFBF" w:themeColor="background1" w:themeShade="BF" />
      <w:right w:val="single" w:sz="4" w:space="0" w:color="BFBFBF" w:themeColor="background1" w:themeShade="BF" />
      <w:insideH w:val="single" w:sz="4" w:space="0" w:color="BFBFBF" w:themeColor="background1" w:themeShade="BF" />
      <w:insideV w:val="single" w:sz="4" w:space="0" w:color="BFBFBF" w:themeColor="background1" w:themeShade="BF" />
    </w:tblBorders>
    <w:tblInd w:w="0" w:type="dxa" />
    <w:tblCellMar>
      <w:top w:w="0" w:type="dxa" />
      <w:left w:w="108" w:type="dxa" />
      <w:bottom w:w="0" w:type="dxa" />
      <w:right w:w="108" w:type="dxa" />
    </w:tblCellMar>
  </w:tblPr>
</w:style>
<w:style w:type="table" w:styleId="PlainTable1">
  <w:name w:val="Plain Table 1" />
  <w:uiPriority w:val="41" />
  <w:pPr>
    <w:spacing w:after="0" w:line="240" w:lineRule="auto" />
  </w:pPr>
  <w:tblPr>
    <w:tblStyleRowBandSize w:val="1" />
    <w:tblStyleColBandSize w:val="1" />
    <w:tblBorders>
      <w:top w:val="single" w:sz="4" w:space="0" w:color="BFBFBF" w:themeColor="background1" w:themeShade="BF" />
      <w:left w:val="single" w:sz="4" w:space="0" w:color="BFBFBF" w:themeColor="background1" w:themeShade="BF" />
      <w:bottom w:val="single" w:sz="4" w:space="0" w:color="BFBFBF" w:themeColor="background1" w:themeShade="BF" />
      <w:right w:val="single" w:sz="4" w:space="0" w:color="BFBFBF" w:themeColor="background1" w:themeShade="BF" />
      <w:insideH w:val="single" w:sz="4" w:space="0" w:color="BFBFBF" w:themeColor="background1" w:themeShade="BF" />
      <w:insideV w:val="single" w:sz="4" w:space="0" w:color="BFBFBF" w:themeColor="background1" w:themeShade="BF" />
    </w:tblBorders>
    <w:tblInd w:w="0" w:type="dxa" />
    <w:tblCellMar>
      <w:top w:w="0" w:type="dxa" />
      <w:left w:w="108" w:type="dxa" />
      <w:bottom w:w="0" w:type="dxa" />
      <w:right w:w="108" w:type="dxa" />
    </w:tblCellMar>
  </w:tblPr>
  <w:tblStylePr w:type="firstRow">
    <w:rPr>
      <w:b />
      <w:bCs />
    </w:rPr>
  </w:tblStylePr>
  <w:tblStylePr w:type="lastRow">
    <w:rPr>
      <w:b />
      <w:bCs />
    </w:rPr>
    <w:tblPr />
    <w:tcPr>
      <w:tcBorders>
        <w:top w:val="double" w:sz="4" w:space="0" w:color="BFBFBF" w:themeColor="background1" w:themeShade="BF" />
      </w:tcBorders>
    </w:tcPr>
  </w:tblStylePr>
  <w:tblStylePr w:type="firstCol">
    <w:rPr>
      <w:b />
      <w:bCs />
    </w:rPr>
  </w:tblStylePr>
  <w:tblStylePr w:type="lastCol">
    <w:rPr>
      <w:b />
      <w:bCs />
    </w:rPr>
  </w:tblStylePr>
  <w:tblStylePr w:type="band1Vert">
    <w:tblPr />
    <w:tcPr>
      <w:shd w:val="clear" w:color="auto" w:fill="F2F2F2" w:themeFill="background1" w:themeFillShade="F2" />
    </w:tcPr>
  </w:tblStylePr>
  <w:tblStylePr w:type="band1Horz">
    <w:tblPr />
    <w:tcPr>
      <w:shd w:val="clear" w:color="auto" w:fill="F2F2F2" w:themeFill="background1" w:themeFillShade="F2" />
    </w:tcPr>
  </w:tblStylePr>
</w:style>
<w:style w:type="table" w:styleId="PlainTable2">
  <w:name w:val="Plain Table 2" />
  <w:uiPriority w:val="42" />
  <w:pPr>
    <w:spacing w:after="0" w:line="240" w:lineRule="auto" />
  </w:pPr>
  <w:tblPr>
    <w:tblStyleRowBandSize w:val="1" />
    <w:tblStyleColBandSize w:val="1" />
    <w:tblBorders>
      <w:top w:val="single" w:sz="4" w:space="0" w:color="7F7F7F" w:themeColor="text1" w:themeTint="80" />
      <w:bottom w:val="single" w:sz="4" w:space="0" w:color="7F7F7F" w:themeColor="text1" w:themeTint="80" />
    </w:tblBorders>
    <w:tblInd w:w="0" w:type="dxa" />
    <w:tblCellMar>
      <w:top w:w="0" w:type="dxa" />
      <w:left w:w="108" w:type="dxa" />
      <w:bottom w:w="0" w:type="dxa" />
      <w:right w:w="108" w:type="dxa" />
    </w:tblCellMar>
  </w:tblPr>
  <w:tblStylePr w:type="firstRow">
    <w:rPr>
      <w:b />
      <w:bCs />
    </w:rPr>
    <w:tblPr />
    <w:tcPr>
      <w:tcBorders>
        <w:bottom w:val="single" w:sz="4" w:space="0" w:color="7F7F7F" w:themeColor="text1" w:themeTint="80" />
      </w:tcBorders>
    </w:tcPr>
  </w:tblStylePr>
  <w:tblStylePr w:type="lastRow">
    <w:rPr>
      <w:b />
      <w:bCs />
    </w:rPr>
    <w:tblPr />
    <w:tcPr>
      <w:tcBorders>
        <w:top w:val="single" w:sz="4" w:space="0" w:color="7F7F7F" w:themeColor="text1" w:themeTint="80" />
      </w:tcBorders>
    </w:tcPr>
  </w:tblStylePr>
  <w:tblStylePr w:type="firstCol">
    <w:rPr>
      <w:b />
      <w:bCs />
    </w:rPr>
  </w:tblStylePr>
  <w:tblStylePr w:type="lastCol">
    <w:rPr>
      <w:b />
      <w:bCs />
    </w:rPr>
  </w:tblStylePr>
  <w:tblStylePr w:type="band1Vert">
    <w:tblPr />
    <w:tcPr>
      <w:tcBorders>
        <w:left w:val="single" w:sz="4" w:space="0" w:color="7F7F7F" w:themeColor="text1" w:themeTint="80" />
        <w:right w:val="single" w:sz="4" w:space="0" w:color="7F7F7F" w:themeColor="text1" w:themeTint="80" />
      </w:tcBorders>
    </w:tcPr>
  </w:tblStylePr>
  <w:tblStylePr w:type="band2Vert">
    <w:tblPr />
    <w:tcPr>
      <w:tcBorders>
        <w:left w:val="single" w:sz="4" w:space="0" w:color="7F7F7F" w:themeColor="text1" w:themeTint="80" />
        <w:right w:val="single" w:sz="4" w:space="0" w:color="7F7F7F" w:themeColor="text1" w:themeTint="80" />
      </w:tcBorders>
    </w:tcPr>
  </w:tblStylePr>
  <w:tblStylePr w:type="band1Horz">
    <w:tblPr />
    <w:tcPr>
      <w:tcBorders>
        <w:top w:val="single" w:sz="4" w:space="0" w:color="7F7F7F" w:themeColor="text1" w:themeTint="80" />
        <w:bottom w:val="single" w:sz="4" w:space="0" w:color="7F7F7F" w:themeColor="text1" w:themeTint="80" />
      </w:tcBorders>
    </w:tcPr>
  </w:tblStylePr>
</w:style>
<w:style w:type="table" w:styleId="PlainTable3">
  <w:name w:val="Plain Table 3" />
  <w:uiPriority w:val="43" />
  <w:pPr>
    <w:spacing w:after="0" w:line="240" w:lineRule="auto" />
  </w:pPr>
  <w:tblPr>
    <w:tblStyleRowBandSize w:val="1" />
    <w:tblStyleColBandSize w:val="1" />
    <w:tblInd w:w="0" w:type="dxa" />
    <w:tblCellMar>
      <w:top w:w="0" w:type="dxa" />
      <w:left w:w="108" w:type="dxa" />
      <w:bottom w:w="0" w:type="dxa" />
      <w:right w:w="108" w:type="dxa" />
    </w:tblCellMar>
  </w:tblPr>
  <w:tblStylePr w:type="firstRow">
    <w:rPr>
      <w:b />
      <w:bCs />
      <w:caps />
    </w:rPr>
    <w:tblPr />
    <w:tcPr>
      <w:tcBorders>
        <w:bottom w:val="single" w:sz="4" w:space="0" w:color="7F7F7F" w:themeColor="text1" w:themeTint="80" />
      </w:tcBorders>
    </w:tcPr>
  </w:tblStylePr>
  <w:tblStylePr w:type="lastRow">
    <w:rPr>
      <w:b />
      <w:bCs />
      <w:caps />
    </w:rPr>
    <w:tblPr />
    <w:tcPr>
      <w:tcBorders>
        <w:top w:val="nil" />
      </w:tcBorders>
    </w:tcPr>
  </w:tblStylePr>
  <w:tblStylePr w:type="firstCol">
    <w:rPr>
      <w:b />
      <w:bCs />
      <w:caps />
    </w:rPr>
    <w:tblPr />
    <w:tcPr>
      <w:tcBorders>
        <w:right w:val="single" w:sz="4" w:space="0" w:color="7F7F7F" w:themeColor="text1" w:themeTint="80" />
      </w:tcBorders>
    </w:tcPr>
  </w:tblStylePr>
  <w:tblStylePr w:type="lastCol">
    <w:rPr>
      <w:b />
      <w:bCs />
      <w:caps />
    </w:rPr>
    <w:tblPr />
    <w:tcPr>
      <w:tcBorders>
        <w:left w:val="nil" />
      </w:tcBorders>
    </w:tcPr>
  </w:tblStylePr>
  <w:tblStylePr w:type="band1Vert">
    <w:tblPr />
    <w:tcPr>
      <w:shd w:val="clear" w:color="auto" w:fill="F2F2F2" w:themeFill="background1" w:themeFillShade="F2" />
    </w:tcPr>
  </w:tblStylePr>
  <w:tblStylePr w:type="band1Horz">
    <w:tblPr />
    <w:tcPr>
      <w:shd w:val="clear" w:color="auto" w:fill="F2F2F2" w:themeFill="background1" w:themeFillShade="F2" />
    </w:tcPr>
  </w:tblStylePr>
  <w:tblStylePr w:type="neCell">
    <w:tblPr />
    <w:tcPr>
      <w:tcBorders>
        <w:left w:val="nil" />
      </w:tcBorders>
    </w:tcPr>
  </w:tblStylePr>
  <w:tblStylePr w:type="nwCell">
    <w:tblPr />
    <w:tcPr>
      <w:tcBorders>
        <w:right w:val="nil" />
      </w:tcBorders>
    </w:tcPr>
  </w:tblStylePr>
</w:style>
<w:style w:type="table" w:styleId="PlainTable4">
  <w:name w:val="Plain Table 4" />
  <w:uiPriority w:val="44" />
  <w:pPr>
    <w:spacing w:after="0" w:line="240" w:lineRule="auto" />
  </w:pPr>
  <w:tblPr>
    <w:tblStyleRowBandSize w:val="1" />
    <w:tblStyleColBandSize w:val="1" />
    <w:tblInd w:w="0" w:type="dxa" />
    <w:tblCellMar>
      <w:top w:w="0" w:type="dxa" />
      <w:left w:w="108" w:type="dxa" />
      <w:bottom w:w="0" w:type="dxa" />
      <w:right w:w="108" w:type="dxa" />
    </w:tblCellMar>
  </w:tblPr>
  <w:tblStylePr w:type="firstRow">
    <w:rPr>
      <w:b />
      <w:bCs />
    </w:rPr>
  </w:tblStylePr>
  <w:tblStylePr w:type="lastRow">
    <w:rPr>
      <w:b />
      <w:bCs />
    </w:rPr>
  </w:tblStylePr>
  <w:tblStylePr w:type="firstCol">
    <w:rPr>
      <w:b />
      <w:bCs />
    </w:rPr>
  </w:tblStylePr>
  <w:tblStylePr w:type="lastCol">
    <w:rPr>
      <w:b />
      <w:bCs />
    </w:rPr>
  </w:tblStylePr>
  <w:tblStylePr w:type="band1Vert">
    <w:tblPr />
    <w:tcPr>
      <w:shd w:val="clear" w:color="auto" w:fill="F2F2F2" w:themeFill="background1" w:themeFillShade="F2" />
    </w:tcPr>
  </w:tblStylePr>
  <w:tblStylePr w:type="band1Horz">
    <w:tblPr />
    <w:tcPr>
      <w:shd w:val="clear" w:color="auto" w:fill="F2F2F2" w:themeFill="background1" w:themeFillShade="F2" />
    </w:tcPr>
  </w:tblStylePr>
</w:style>
''';
