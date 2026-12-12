/// A read quote written out: tab-separated for the clipboard, CSV, plain
/// text and an Excel sheet. No Flutter imports, so the agent API and the
/// tests use it too.
library;

import 'cost_estimate.dart' show formatMoney;
import 'quote_lines.dart';
import 'xlsx_writer.dart';

/// The columns every export uses, in order.
const List<String> kQuoteLineColumns = [
  'Part number',
  'Description',
  'Qty',
  'Unit price',
  'Extended',
  'Kind',
];

String _num(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

String _price(double v) => v.toStringAsFixed(2);

String _kind(QuotedLine l) => switch (l.kind) {
  QuotedLineKind.part => 'part',
  QuotedLineKind.freight => 'freight',
  QuotedLineKind.fee => 'fee',
};

/// One line's cells as text, in [kQuoteLineColumns] order. Prices are bare
/// numbers so a spreadsheet can add them.
List<String> quoteLineCells(QuotedLine l) => [
  l.partNumber,
  l.description,
  _num(l.qty),
  _price(l.unitPrice),
  _price(l.extended),
  _kind(l),
];

/// No tabs or line breaks inside a cell: either would split it.
String _tsvCell(String s) => s.replaceAll(RegExp(r'[\t\r\n]+'), ' ').trim();

/// One line as a tab-separated row: pastes into a single spreadsheet row.
String quoteLineTsv(QuotedLine l) => quoteLineCells(l).map(_tsvCell).join('\t');

/// Every line, tab-separated, with a header row. Pastes into Excel as a
/// table.
String quoteLinesTsv(QuoteReading r, {bool header = true}) => [
  if (header) kQuoteLineColumns.join('\t'),
  for (final l in r.lines) quoteLineTsv(l),
].join('\n');

/// The quote's own figures, label first. Only the ones it printed.
List<(String, double)> quoteTotals(QuoteReading r) => [
  if (r.subtotal != null) ('Subtotal', r.subtotal!),
  if (r.freight != null) ('Freight', r.freight!),
  if (r.tax != null) ('Tax', r.tax!),
  if (r.total != null) ('Total', r.total!),
];

String _csvCell(String s) =>
    RegExp(r'[",\r\n]').hasMatch(s) ? '"${s.replaceAll('"', '""')}"' : s;

/// The quote as CSV: the lines under a header row, then its totals.
String quoteLinesCsv(QuoteReading r) {
  final out = StringBuffer()
    ..writeln(kQuoteLineColumns.map(_csvCell).join(','));
  for (final l in r.lines) {
    out.writeln(quoteLineCells(l).map(_csvCell).join(','));
  }
  final totals = quoteTotals(r);
  if (totals.isNotEmpty) out.writeln();
  for (final (label, v) in totals) {
    out.writeln(['', label, '', '', _price(v), ''].join(','));
  }
  return out.toString();
}

/// The quote as plain text, columns lined up.
String quoteReadingText(QuoteReading r, {String currency = r'$'}) {
  String money(double v) => formatMoney(v, currency);
  final rows = [
    for (final l in r.lines)
      [
        l.partNumber,
        l.description,
        _num(l.qty),
        money(l.unitPrice),
        money(l.extended),
        l.kind == QuotedLineKind.part ? '' : _kind(l),
      ],
  ];
  final head = ['Part number', 'Description', 'Qty', 'Unit', 'Extended', ''];
  final widths = [
    for (var c = 0; c < head.length; c++)
      [head[c], for (final row in rows) row[c]]
          .map((s) => s.length)
          .fold(0, (a, b) => a > b ? a : b),
  ];
  // Long descriptions are not padded past this; the row just runs on.
  if (widths[1] > 60) widths[1] = 60;
  String line(List<String> cells) {
    final b = StringBuffer();
    for (var c = 0; c < cells.length; c++) {
      final right = c >= 2 && c <= 4;
      final s = cells[c];
      b.write(right ? s.padLeft(widths[c]) : s.padRight(widths[c]));
      if (c < cells.length - 1) b.write('  ');
    }
    return b.toString().trimRight();
  }

  final out = StringBuffer();
  if (r.fileName.isNotEmpty) out.writeln(r.fileName);
  if (r.quoteNumber.isNotEmpty) out.writeln('Quote ${r.quoteNumber}');
  if (out.isNotEmpty) out.writeln();
  out.writeln(line(head));
  for (final row in rows) {
    out.writeln(line(row));
  }
  final totals = quoteTotals(r);
  if (totals.isNotEmpty) out.writeln();
  for (final (label, v) in totals) {
    out.writeln('${label.padRight(10)} ${money(v)}');
  }
  return out.toString();
}

/// The quote as one Excel sheet: a title, the lines with money columns
/// Excel can sum, then the quote's own totals.
XlsxSheet quoteReadingSheet(
  QuoteReading r, {
  String? name,
  String currency = r'$',
}) {
  XlsxMoney money(double v) =>
      XlsxMoney(value: v, text: formatMoney(v, currency), symbol: currency);
  final title = [
    if (r.fileName.isNotEmpty) r.fileName,
    if (r.quoteNumber.isNotEmpty) 'Quote ${r.quoteNumber}',
  ].join('  -  ');
  final rows = <List<dynamic>>[];
  final styles = <int, int>{};
  final overflow = <int>{};
  if (title.isNotEmpty) {
    styles[rows.length] = XlsxRowStyle.title;
    overflow.add(rows.length);
    rows.add([title]);
    rows.add([]);
  }
  styles[rows.length] = XlsxRowStyle.header;
  rows.add([...kQuoteLineColumns]);
  for (final l in r.lines) {
    rows.add([
      l.partNumber,
      l.description,
      l.qty,
      money(l.unitPrice),
      money(l.extended),
      _kind(l),
    ]);
  }
  final totals = quoteTotals(r);
  if (totals.isNotEmpty) rows.add([]);
  for (final (label, v) in totals) {
    if (label == 'Total') styles[rows.length] = XlsxRowStyle.bold;
    rows.add([null, label, null, null, money(v), null]);
  }
  return XlsxSheet(
    name: name ?? quoteSheetName(r, const {}),
    rows: rows,
    rowStyles: styles,
    overflowRows: overflow,
  );
}

/// A sheet name for [r] that Excel takes and that is not in [taken]: the
/// file's name without its extension, at most 31 characters.
String quoteSheetName(QuoteReading r, Set<String> taken) {
  var base = r.fileName.replaceAll(RegExp(r'\.[A-Za-z0-9]{1,5}$'), '');
  base = base.replaceAll(RegExp(r'[:\\/?*\[\]]'), ' ').trim();
  if (base.isEmpty) base = 'Quote';
  String clip(String s, int n) => s.length > n ? s.substring(0, n).trim() : s;
  var name = clip(base, 31);
  var i = 2;
  while (taken.map((t) => t.toLowerCase()).contains(name.toLowerCase())) {
    final suffix = ' ($i)';
    name = '${clip(base, 31 - suffix.length)}$suffix';
    i++;
  }
  return name;
}

/// Several quotes as one workbook's sheets, one each, names kept apart.
List<XlsxSheet> quoteReadingSheets(
  List<QuoteReading> readings, {
  String currency = r'$',
}) {
  final taken = <String>{};
  return [
    for (final r in readings)
      () {
        final name = quoteSheetName(r, taken);
        taken.add(name);
        return quoteReadingSheet(r, name: name, currency: currency);
      }(),
  ];
}
