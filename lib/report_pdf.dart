import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'estimate_pdf.dart';
import 'report_tools.dart';
import 'xlsx_writer.dart';

/// The header and footer dress of a report PDF, like the estimate's: logo,
/// subtitle, accent and who prepared it on the first page; a line of text
/// in the footer.
class ReportPdfDress {
  final String subtitle;
  final Uint8List? logo;
  final bool logoOnLeft;
  final PdfColor? accent;
  final String preparedBy;
  final String preparerContact;

  /// Printed bottom left of every page.
  final String footer;

  const ReportPdfDress({
    this.subtitle = '',
    this.logo,
    this.logoOnLeft = false,
    this.accent,
    this.preparedBy = '',
    this.preparerContact = '',
    this.footer = '',
  });
}

/// [section] without the columns that are blank on every row.
///
/// A PAGE HAS NO WIDTH TO SPARE. On a spreadsheet an empty Length column costs
/// nothing - it scrolls - but on paper three empty columns took a quarter of
/// the cable schedule and squeezed "Switcher - DTP CrossPoint 84" onto five
/// lines. The first column always stays: it names the row. A section with no
/// rows keeps all of its headings, which say what would be there.
ReportSection dropBlankColumns(ReportSection section) {
  final rows = [
    for (final r in section.rows)
      if (!(r.length == 1 && r.first is ReportParagraph)) r,
  ];
  if (rows.isEmpty) return section;
  bool blank(dynamic v) => v == null || v.toString().trim().isEmpty;
  final keep = [
    for (var c = 0; c < section.header.length; c++)
      if (c == 0 || rows.any((r) => c < r.length && !blank(r[c]))) c,
  ];
  if (keep.length == section.header.length) return section;
  return (
    title: section.title,
    header: [for (final c in keep) section.header[c]],
    rows: [
      for (final r in section.rows)
        if (r.length == 1 && r.first is ReportParagraph)
          r
        else
          [for (final c in keep) c < r.length ? r[c] : ''],
    ],
  );
}

/// Report sections as a PDF: a title, then each section as a table. A
/// section whose header is all blank prints as label/value pairs.
///
/// [theme] null uses the built-in Helvetica (Latin-1 only). [compress] is off
/// in tests so the text can be read back. [images] - the drawing a report is
/// about, as PNGs - follow the tables, a page each.
Future<Uint8List> buildReportSectionsPdf({
  required String title,
  required List<ReportSection> sections,
  DateTime? generated,
  pw.ThemeData? theme,
  bool landscape = true,
  bool compress = true,
  ReportPdfDress dress = const ReportPdfDress(),
  List<Uint8List> images = const [],
}) async {
  final String Function(String) t = theme != null
      ? (s) => s
      : (s) => String.fromCharCodes(
          s
              .replaceAll(RegExp('[\u2013\u2014]'), '-')
              .replaceAll(RegExp('[‘’]'), "'")
              .replaceAll(RegExp('[“”]'), '"')
              .replaceAll('×', 'x')
              .replaceAll('…', '...')
              .runes
              .map((r) => r < 256 ? r : 0x3F),
        );

  const ink = PdfColor.fromInt(0xFF1F2933);
  const muted = PdfColor.fromInt(0xFF616E7C);
  const rule = PdfColor.fromInt(0xFFCBD2D9);
  const band = PdfColor.fromInt(0xFFF0F3F7);
  final accent = dress.accent ?? defaultEstimateAccent;
  final accentInk = accentInkOnPaper(accent);
  pw.ImageProvider? logo;
  if (dress.logo != null) {
    try {
      logo = pw.MemoryImage(dress.logo!);
    } catch (_) {
      logo = null; // not an image the PDF can embed
    }
  }
  const body = pw.TextStyle(fontSize: 9, color: ink);
  final bold = body.copyWith(fontWeight: pw.FontWeight.bold);

  String cell(dynamic v) {
    if (v == null) return '';
    if (v is double) {
      return v == v.roundToDouble() ? v.toInt().toString() : v.toString();
    }
    return v.toString();
  }

  bool numeric(dynamic v) =>
      v is num || v is XlsxMoney || v is XlsxFormula || v is XlsxNumberFormula;

  pw.Widget heading(String text) => pw.Container(
    margin: const pw.EdgeInsets.only(top: 14, bottom: 6),
    padding: const pw.EdgeInsets.only(bottom: 3),
    decoration: pw.BoxDecoration(
      border: pw.Border(bottom: pw.BorderSide(color: accent, width: 1.2)),
    ),
    child: pw.Text(
      t(text.toUpperCase()),
      style: pw.TextStyle(
        fontSize: 10.5,
        color: accentInk,
        fontWeight: pw.FontWeight.bold,
        letterSpacing: 0.6,
      ),
    ),
  );

  pw.Widget pairs(ReportSection s) => pw.Table(
    columnWidths: const {
      0: pw.IntrinsicColumnWidth(),
      1: pw.FlexColumnWidth(),
    },
    children: [
      for (final r in s.rows)
        pw.TableRow(
          children: [
            pw.Padding(
              padding: const pw.EdgeInsets.only(right: 14, bottom: 3),
              child: pw.Text(t(cell(r.isNotEmpty ? r[0] : '')), style: bold),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 3),
              child: pw.Text(
                t(r.length > 1 ? r.skip(1).map(cell).join(' ') : ''),
                style: body,
              ),
            ),
          ],
        ),
    ],
  );

  // FACTS READ ACROSS. A section that is a list of things about the room -
  // Item / Value - was drawn as a two-column spreadsheet: a heading saying
  // "Value", the names down the left and the answers squeezed into a sliver
  // down the right, "Behavioral And Social Science 109" over five lines. On
  // paper it is a block of labelled facts, four to a line, the way the date
  // and preparer are at the top of the page; a long answer takes two places.
  pw.Widget facts(ReportSection s) => pw.LayoutBuilder(
    builder: (context, constraints) {
      const gap = 14.0;
      final room = constraints?.maxWidth ?? 700;
      final one = (room - gap * 3) / 4;
      return pw.Wrap(
        spacing: gap,
        runSpacing: 8,
        children: [
          for (final r in s.rows)
            if (r.length == 1)
              // A paragraph row: the whole width.
              pw.SizedBox(
                width: room,
                child: pw.Text(t(cell(r.first)), style: body),
              )
            else
              () {
                final label = cell(r.isNotEmpty ? r[0] : '');
                final value = r
                    .skip(1)
                    .map(cell)
                    .join(' ')
                    .trim()
                    // A list kept one to a line for the spreadsheet reads
                    // across here.
                    .replaceAll(RegExp(r'\s*\n\s*'), ', ');
                return pw.SizedBox(
                  width: value.length > 34 ? one * 2 + gap : one,
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        t(label.toUpperCase()),
                        style: pw.TextStyle(
                          fontSize: 7,
                          color: muted,
                          fontWeight: pw.FontWeight.bold,
                          letterSpacing: 0.5,
                        ),
                      ),
                      pw.SizedBox(height: 1.5),
                      pw.Text(
                        t(value.isEmpty ? '-' : value),
                        style: body,
                      ),
                    ],
                  ),
                );
              }(),
        ],
      );
    },
  );

  /// True for a section that is a list of labelled facts rather than a table.
  bool isFacts(ReportSection s) =>
      s.header.length == 2 &&
      s.header[1].trim().toLowerCase() == 'value';

  pw.Widget table(ReportSection s) {
    final cols = s.header.length;
    final right = <int>{
      for (var c = 0; c < cols; c++)
        if (s.rows.any((r) => c < r.length && numeric(r[c]))) c,
    };
    pw.Widget box(String text, pw.TextStyle style, int c) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      child: pw.Text(
        t(text),
        style: style,
        textAlign: right.contains(c) ? pw.TextAlign.right : pw.TextAlign.left,
      ),
    );
    // WIDTHS THAT HOLD. Left to their natural widths, one long column (the
    // rooms) squeezed the rest until their headings broke apart. Figures get
    // a fixed width their heading fits in; text columns share what is left,
    // the rooms the most, and anything long wraps onto more lines.
    final widths = <int, pw.TableColumnWidth>{
      for (var c = 0; c < cols; c++)
        c: right.contains(c)
            ? pw.FixedColumnWidth(
                (s.header[c].length * 5.6 + 14).clamp(40.0, 110.0),
              )
            : pw.FlexColumnWidth(s.header[c] == 'Rooms' ? 4 : 2),
    };
    return pw.Table(
      columnWidths: widths,
      border: const pw.TableBorder(
        horizontalInside: pw.BorderSide(color: rule, width: 0.5),
        bottom: pw.BorderSide(color: rule, width: 0.5),
      ),
      children: [
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: band),
          repeat: true,
          children: [
            for (var c = 0; c < cols; c++) box(s.header[c], bold, c),
          ],
        ),
        for (final r in s.rows)
          pw.TableRow(
            children: [
              for (var c = 0; c < cols; c++)
                box(c < r.length ? cell(r[c]) : '', body, c),
            ],
          ),
      ],
    );
  }

  pw.Widget logoBox(pw.ImageProvider image) => pw.ConstrainedBox(
    constraints: const pw.BoxConstraints(maxWidth: 170, maxHeight: 56),
    child: pw.Image(image, fit: pw.BoxFit.contain),
  );

  pw.Widget detail(String label, List<String> lines) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Text(
        t(label.toUpperCase()),
        style: pw.TextStyle(
          fontSize: 7.5,
          color: muted,
          fontWeight: pw.FontWeight.bold,
          letterSpacing: 0.6,
        ),
      ),
      pw.SizedBox(height: 2),
      for (final (i, line) in lines.where((l) => l.trim().isNotEmpty).indexed)
        pw.Text(t(line), style: i == 0 ? bold : body),
    ],
  );

  final doc = pw.Document(
    compress: compress,
    title: t(title),
    creator: 'Room Config Builder',
  );
  doc.addPage(
    pw.MultiPage(
      theme: theme,
      pageFormat: landscape ? PdfPageFormat.letter.landscape : PdfPageFormat.letter,
      margin: const pw.EdgeInsets.all(36),
      footer: (ctx) => pw.Row(
        children: [
          pw.Expanded(
            child: pw.Text(
              t(dress.footer.trim()),
              style: const pw.TextStyle(fontSize: 8, color: muted),
            ),
          ),
          pw.Text(
            'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: muted),
          ),
        ],
      ),
      build: (_) => [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            if (logo != null && dress.logoOnLeft) logoBox(logo),
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: dress.logoOnLeft
                    ? pw.CrossAxisAlignment.end
                    : pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    t(title),
                    style: pw.TextStyle(
                      fontSize: 18,
                      color: accentInk,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  if (dress.subtitle.trim().isNotEmpty)
                    pw.Padding(
                      padding: const pw.EdgeInsets.only(top: 3),
                      child: pw.Text(
                        t(dress.subtitle.trim()),
                        style: const pw.TextStyle(fontSize: 12, color: ink),
                      ),
                    ),
                ],
              ),
            ),
            if (logo != null && !dress.logoOnLeft) logoBox(logo),
          ],
        ),
        pw.SizedBox(height: 8),
        pw.Container(height: 1.5, color: accent),
        pw.SizedBox(height: 6),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            if (generated != null)
              pw.Expanded(child: detail('Date', [estimateDateLabel(generated)])),
            if ('${dress.preparedBy}${dress.preparerContact}'.trim().isNotEmpty)
              pw.Expanded(
                child: detail('Prepared by', [
                  dress.preparedBy,
                  dress.preparerContact,
                ]),
              ),
          ],
        ),
        for (final s in sections) ...[
          heading(s.title),
          s.header.every((h) => h.trim().isEmpty)
              ? pairs(s)
              : isFacts(s)
              ? facts(s)
              : table(dropBlankColumns(s)),
        ],
      ],
    ),
  );
  for (final png in images) {
    doc.addPage(
      pw.Page(
        theme: theme,
        pageFormat:
            landscape ? PdfPageFormat.letter.landscape : PdfPageFormat.letter,
        margin: const pw.EdgeInsets.all(36),
        build: (_) => pw.Center(
          child: pw.Image(pw.MemoryImage(png), fit: pw.BoxFit.contain),
        ),
      ),
    );
  }
  return doc.save();
}
