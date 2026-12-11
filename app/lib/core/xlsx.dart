import 'dart:typed_data';

import 'package:archive/archive.dart';

/// 极简 Excel（.xlsx）生成：多张表、表头样式、列宽、冻结窗格、自动换行、百分比格式、隐藏表。
class XlsxColumn {
  const XlsxColumn(this.header, {this.width = 14, this.wrap = false, this.percent = false});

  final String header;
  final double width;
  final bool wrap;
  final bool percent;
}

class XlsxSheet {
  XlsxSheet(this.name, this.columns, this.rows, {this.freeze = 'B2', this.hidden = false, this.plain = false});

  final String name;
  final List<XlsxColumn> columns;

  /// 单元格：String、num、bool 或 null。
  final List<List<Object?>> rows;
  final String freeze;
  final bool hidden;

  /// 不画表头样式（说明页）。
  final bool plain;
}

String _x(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');

String colName(int i) {
  var n = i + 1;
  var s = '';
  while (n > 0) {
    final r = (n - 1) % 26;
    s = String.fromCharCode(65 + r) + s;
    n = (n - 1) ~/ 26;
  }
  return s;
}

// 样式：0 默认；1 表头；2 正文；3 正文换行；4 百分比；5 说明页标题
const _styles =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
    '<numFmts count="1"><numFmt numFmtId="164" formatCode="0%"/></numFmts>'
    '<fonts count="3">'
    '<font><sz val="10"/><color rgb="FF1E2A2F"/><name val="Arial"/></font>'
    '<font><b/><sz val="10"/><color rgb="FF1E2A2F"/><name val="Arial"/></font>'
    '<font><b/><sz val="12"/><color rgb="FF1E2A2F"/><name val="Arial"/></font>'
    '</fonts>'
    '<fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>'
    '<fill><patternFill patternType="solid"><fgColor rgb="FFD6E6EE"/><bgColor indexed="64"/></patternFill></fill></fills>'
    '<borders count="2"><border><left/><right/><top/><bottom/><diagonal/></border>'
    '<border><left/><right/><top/><bottom style="thin"><color rgb="FFCBD3D2"/></bottom><diagonal/></border></borders>'
    '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
    '<cellXfs count="6">'
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
    '<xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf>'
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment horizontal="left" vertical="top"/></xf>'
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment horizontal="left" vertical="top" wrapText="1"/></xf>'
    '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyAlignment="1"><alignment horizontal="left" vertical="top"/></xf>'
    '<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
    '</cellXfs>'
    '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
    '</styleSheet>';

String _cell(String ref, Object? v, int style) {
  if (v == null || (v is String && v.isEmpty)) return style == 0 ? '' : '<c r="$ref" s="$style"/>';
  if (v is bool) return '<c r="$ref" s="$style" t="b"><v>${v ? 1 : 0}</v></c>';
  if (v is num) {
    if (v.isNaN || v.isInfinite) return '';
    return '<c r="$ref" s="$style"><v>$v</v></c>';
  }
  return '<c r="$ref" s="$style" t="inlineStr"><is><t xml:space="preserve">${_x('$v')}</t></is></c>';
}

String _sheetXml(XlsxSheet sh) {
  final b = StringBuffer(
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">',
  );
  if (!sh.plain && sh.freeze.isNotEmpty) {
    final m = RegExp(r'^([A-Z]+)(\d+)$').firstMatch(sh.freeze)!;
    final col = m[1]!.codeUnits.fold<int>(0, (a, c) => a * 26 + (c - 64)) - 1;
    final row = int.parse(m[2]!) - 1;
    b.write('<sheetViews><sheetView workbookViewId="0"><pane ');
    if (col > 0) b.write('xSplit="$col" ');
    if (row > 0) b.write('ySplit="$row" ');
    b.write('topLeftCell="${sh.freeze}" activePane="bottomRight" state="frozen"/></sheetView></sheetViews>');
  }
  b.write('<sheetFormatPr defaultRowHeight="15"/>');
  if (sh.columns.isNotEmpty) {
    b.write('<cols>');
    for (var i = 0; i < sh.columns.length; i++) {
      b.write('<col min="${i + 1}" max="${i + 1}" width="${sh.columns[i].width}" customWidth="1"/>');
    }
    b.write('</cols>');
  }
  b.write('<sheetData>');
  var r = 1;
  if (!sh.plain) {
    b.write('<row r="1" ht="32" customHeight="1">');
    for (var j = 0; j < sh.columns.length; j++) {
      b.write(_cell('${colName(j)}1', sh.columns[j].header, 1));
    }
    b.write('</row>');
    r = 2;
  }
  for (final row in sh.rows) {
    b.write('<row r="$r">');
    for (var j = 0; j < row.length; j++) {
      final c = j < sh.columns.length ? sh.columns[j] : const XlsxColumn('');
      final style = sh.plain ? (r == 1 ? 5 : 0) : (c.percent && row[j] is num ? 4 : (c.wrap ? 3 : 2));
      b.write(_cell('${colName(j)}$r', row[j], style));
    }
    b.write('</row>');
    r++;
  }
  b.write('</sheetData>');
  if (!sh.plain && sh.columns.isNotEmpty) {
    b.write('<autoFilter ref="A1:${colName(sh.columns.length - 1)}${sh.rows.length + 1}"/>');
  }
  b.write('<pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" header="0.3" footer="0.3"/></worksheet>');
  return b.toString();
}

/// Excel 的表名：最长 31 个字符，不能有 []:*?/\ 。
String safeSheetName(String s) {
  final t = s.replaceAll(RegExp(r'[\[\]:*?/\\]'), ' ').trim();
  return t.length > 31 ? t.substring(0, 31) : t;
}

Uint8List buildXlsx(List<XlsxSheet> sheets) {
  final a = Archive();
  void add(String name, String text) => a.addFile(ArchiveFile.string(name, text));
  final ct = StringBuffer(
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
    '<Default Extension="xml" ContentType="application/xml"/>'
    '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
    '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>',
  );
  final wbRels = StringBuffer(
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">',
  );
  final wbSheets = StringBuffer();
  for (var i = 0; i < sheets.length; i++) {
    final n = i + 1;
    ct.write(
      '<Override PartName="/xl/worksheets/sheet$n.xml" '
      'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>',
    );
    wbRels.write(
      '<Relationship Id="rId$n" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" '
      'Target="worksheets/sheet$n.xml"/>',
    );
    wbSheets.write(
      '<sheet name="${_x(safeSheetName(sheets[i].name))}" sheetId="$n" ${sheets[i].hidden ? 'state="hidden" ' : ''}r:id="rId$n"/>',
    );
    add('xl/worksheets/sheet$n.xml', _sheetXml(sheets[i]));
  }
  ct.write('</Types>');
  wbRels.write(
    '<Relationship Id="rId${sheets.length + 1}" '
    'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
    '</Relationships>',
  );
  add('[Content_Types].xml', ct.toString());
  add(
    '_rels/.rels',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" '
        'Target="xl/workbook.xml"/></Relationships>',
  );
  add(
    'xl/workbook.xml',
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<bookViews><workbookView activeTab="0"/></bookViews><sheets>$wbSheets</sheets></workbook>',
  );
  add('xl/_rels/workbook.xml.rels', wbRels.toString());
  add('xl/styles.xml', _styles);
  return Uint8List.fromList(ZipEncoder().encodeBytes(a));
}
