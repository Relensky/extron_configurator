import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'driver_convert.dart';
import 'estimate_pdf.dart' show loadEstimatePdfTheme;

/// ============================================================================
///  A CONTROLSCRIPT MODULE'S COMMAND SHEET
/// ============================================================================
///  Laid out like the sheets Extron ships with its own modules: device
///  specifications and connection classes, then Set Commands and Status
///  Available, each command a block of Command / Value, Qualifier Key /
///  Qualifier Value, and a shaded example of the call.
/// ============================================================================

String _quote(String s) =>
    "'${s.replaceAll(r'\', r'\\').replaceAll("'", r"\'")}'";

/// Quoted states, a run of three or more whole numbers as 'first' to 'last'.
List<String> _runs(List<String> states) {
  final out = <String>[];
  var i = 0;
  while (i < states.length) {
    final start = int.tryParse(states[i]);
    var j = i;
    if (start != null && '$start' == states[i]) {
      while (j + 1 < states.length && states[j + 1] == '${start + j + 1 - i}') {
        j++;
      }
    }
    if (j - i >= 2) {
      out.add('${_quote(states[i])} to ${_quote(states[j])}');
    } else {
      for (var k = i; k <= j; k++) {
        out.add(_quote(states[k]));
      }
    }
    i = j + 1;
  }
  return out;
}

/// [p]'s values the way a module sheet lists them.
List<String> sheetValues(DriverParam? p) {
  if (p == null) return const [];
  switch (p.kind) {
    case 'enum':
      return _runs(p.states);
    case 'decimal':
      final unit = p.suffix.isEmpty ? '' : ' ${p.suffix}';
      final steps = p.step.isEmpty ? '' : ' in steps of ${p.step}';
      if (p.min.isNotEmpty && p.max.isNotEmpty) {
        return ['${p.min} to ${p.max}$steps$unit'];
      }
      if (p.min.isNotEmpty) return ['${p.min} or more$steps$unit'];
      if (p.max.isNotEmpty) return ['Up to ${p.max}$steps$unit'];
      return ['Any number$steps$unit'];
    case 'string':
      return const ['String'];
    default:
      return const [];
  }
}

/// A value to show in an example call: the first state, or the top of a
/// range, as Extron's sheets do.
String sheetExampleValue(DriverParam? p) {
  if (p == null) return 'None';
  switch (p.kind) {
    case 'enum':
      return p.states.isEmpty ? 'None' : _quote(p.states.first);
    case 'decimal':
      return p.max.isNotEmpty ? p.max : (p.min.isNotEmpty ? p.min : '0');
    case 'string':
      return "'text'";
    default:
      return 'None';
  }
}

String _exampleQualifier(List<DriverParam> keys) => '{${keys.map((q) {
      final v = q.kind == 'decimal'
          ? sheetExampleValue(q)
          : q.states.isEmpty
              ? "''"
              : _quote(q.states.first);
      return '${_quote(q.name)}: $v';
    }).join(', ')}}';

/// The shaded example under a command's block.
List<String> sheetExample(ModuleCommand c, {required bool status}) {
  final name = _quote(c.name);
  final q = c.qualifiers.isEmpty ? '' : ', ${_exampleQualifier(c.qualifiers)}';
  if (!status) {
    return [
      '# ${c.name} example',
      'InterfaceName.Set($name, ${sheetExampleValue(c.value)}$q)',
    ];
  }
  return [
    '# ${c.name} examples',
    if (c.canUpdate) 'InterfaceName.Update($name$q)',
    'Value = InterfaceName.ReadStatus($name$q)',
    'InterfaceName.SubscribeStatus($name, None, FeedbackHandler)',
  ];
}

/// Text Helvetica and Courier can draw: Latin-1, dashes and quotes made plain.
String _latin1(String s) => String.fromCharCodes(
      s
          .replaceAll(RegExp('[\u2013\u2014]'), '-')
          .replaceAll(RegExp('[\u2018\u2019]'), "'")
          .replaceAll(RegExp('[\u201C\u201D]'), '"')
          .runes
          .map((r) => r < 256 ? r : 0x3F),
    );

/// [sheet] as a PDF. [systemFont] false keeps to the built-in fonts (tests
/// read the text back); [made] dates it.
Future<Uint8List> buildModuleSheetPdf(
  DriverInfo info,
  ModuleSheet sheet, {
  DateTime? made,
  bool systemFont = true,
  bool compress = true,
}) {
  final when = made ?? DateTime.now();
  final theme = systemFont ? loadEstimatePdfTheme() : null;
  final String Function(String) t = theme == null ? _latin1 : (s) => s;
  final code = pw.Font.courier();

  const ink = PdfColor.fromInt(0xFF000000);
  const muted = PdfColor.fromInt(0xFF7F7F7F);
  const rule = PdfColor.fromInt(0xFF000000);
  const shade = PdfColor.fromInt(0xFFC6D9F1);
  const line = pw.BorderSide(color: rule, width: 0.75);
  const labelWidth = 150.0;

  const body = pw.TextStyle(fontSize: 10, color: ink);
  final bold = body.copyWith(fontWeight: pw.FontWeight.bold);
  const small = pw.TextStyle(fontSize: 8, color: ink);
  const label = pw.TextStyle(fontSize: 7.5, color: muted);
  final name = pw.TextStyle(
      fontSize: 10.5, color: ink, fontWeight: pw.FontWeight.bold);
  final codeStyle = pw.TextStyle(font: code, fontSize: 8.5, color: ink);

  pw.Widget heading(String text) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 14, bottom: 8),
        child: pw.Text(t(text),
            style: pw.TextStyle(
                fontSize: 14, color: ink, fontWeight: pw.FontWeight.bold)),
      );

  pw.Widget codeLines(List<String> lines, {double indent = 0}) => pw.Padding(
        padding: pw.EdgeInsets.only(left: indent, top: 2, bottom: 6),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            for (final l in lines) pw.Text(_latin1(l), style: codeStyle),
          ],
        ),
      );

  pw.Widget para(String text) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 6),
        child: pw.Text(t(text), style: body),
      );

  // One line of a block: the label column, then up to three values.
  pw.Widget row(pw.Widget left, List<pw.Widget> cells, {bool top = false}) =>
      pw.Table(
        columnWidths: const {
          0: pw.FixedColumnWidth(labelWidth),
          1: pw.FlexColumnWidth(),
        },
        border: pw.TableBorder(
          top: top ? line : pw.BorderSide.none,
          left: line,
          right: line,
          bottom: line,
          verticalInside: line,
        ),
        children: [
          pw.TableRow(children: [
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: left,
            ),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                for (final c in cells)
                  pw.Expanded(
                    child: pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(
                          horizontal: 4, vertical: 2),
                      child: c,
                    ),
                  ),
              ],
            ),
          ]),
        ],
      );

  pw.Widget labelled(String what, String text, pw.TextStyle style,
          {double indent = 0}) =>
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(t(what), style: label),
          pw.Padding(
            padding: pw.EdgeInsets.only(left: indent),
            child: pw.Text(t(text), style: style),
          ),
        ],
      );

  // A label and its values, three to a line; only the first line labels
  // each value. A lone value has the whole width.
  List<pw.Widget> lines(pw.Widget left, String each, List<String> values,
      {bool top = false}) {
    final shown = values.isEmpty ? const ['-'] : values;
    final per = shown.length == 1 ? 1 : 3;
    final out = <pw.Widget>[];
    for (var i = 0; i < shown.length; i += per) {
      final chunk = shown.skip(i).take(per).toList();
      out.add(row(
        i == 0 ? left : pw.SizedBox(),
        [
          for (final v in chunk)
            i == 0 ? labelled(each, v, body) : pw.Text(t(v), style: body),
          for (var k = chunk.length; k < per; k++) pw.SizedBox(),
        ],
        top: top && i == 0,
      ));
    }
    return out;
  }

  List<pw.Widget> block(ModuleCommand c,
      {required bool status, required bool first}) {
    return [
      ...lines(labelled('Command', c.name, name), 'Value', sheetValues(c.value),
          top: first),
      for (final q in c.qualifiers)
        ...lines(labelled('Qualifier Key', _quote(q.name), name, indent: 12),
            'Qualifier Value', sheetValues(q)),
      pw.Container(
        width: double.infinity,
        decoration: const pw.BoxDecoration(
          color: shade,
          border: pw.Border(left: line, right: line, bottom: line),
        ),
        padding: const pw.EdgeInsets.fromLTRB(18, 3, 4, 3),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            for (final l in sheetExample(c, status: status))
              pw.Text(_latin1(l), style: codeStyle),
          ],
        ),
      ),
    ];
  }

  final models = sheet.models.isNotEmpty ? sheet.models : info.models;
  final sets = [for (final c in sheet.commands) if (c.canSet) c];
  final statuses = [for (final c in sheet.commands) if (c.hasStatus) c];
  bool keyed(List<ModuleCommand> cs) => cs.any((c) => c.qualifiers.isNotEmpty);
  bool bare(List<ModuleCommand> cs) => cs.any((c) => c.qualifiers.isEmpty);

  final specs = [
    if (info.deviceType.isNotEmpty) ('Device Type:', info.deviceType),
    if (info.manufacturer.isNotEmpty) ('Manufacturer:', info.manufacturer),
    if (info.version.isNotEmpty) ('Driver Version:', info.version),
    if (models.isNotEmpty) ('Model(s):', models.join(', ')),
    ('Converted From:', info.file),
  ];

  final doc = pw.Document(
    compress: compress,
    title: _latin1('${sheet.file} command sheet'),
    creator: 'Room Config Builder',
  );
  doc.addPage(
    pw.MultiPage(
      theme: theme,
      pageFormat: PdfPageFormat.letter,
      margin: const pw.EdgeInsets.fromLTRB(42, 30, 42, 30),
      header: (ctx) => pw.Column(
        children: [
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Expanded(child: pw.Text(t(sheet.file), style: small)),
              pw.Column(children: [
                pw.Text('ControlScript Module', style: bold),
                pw.Text('Command Sheet', style: bold),
              ]),
              pw.Expanded(
                child: pw.Text(
                  'Revision: ${when.month}/${when.day}/${when.year}',
                  style: small,
                  textAlign: pw.TextAlign.right,
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 6),
          pw.Container(height: 0.8, color: muted),
          pw.SizedBox(height: 10),
        ],
      ),
      footer: (ctx) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 8),
        child: pw.Center(
          child: pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}',
              style: small),
        ),
      ),
      build: (_) => [
        heading('Device Specifications'),
        pw.Table(
          columnWidths: const {
            0: pw.FixedColumnWidth(110),
            1: pw.FlexColumnWidth(),
          },
          children: [
            for (final (k, v) in specs)
              pw.TableRow(children: [
                pw.Padding(
                  padding: const pw.EdgeInsets.only(left: 6, bottom: 2),
                  child: pw.Text(t(k), style: body),
                ),
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 2),
                  child: pw.Text(t(v), style: body),
                ),
              ]),
          ],
        ),
        if (sheet.classes.isNotEmpty) ...[
          heading('Supported Classes and Examples'),
          for (final (cls, example) in sheet.classes) ...[
            pw.Text(t(cls), style: bold),
            codeLines([example], indent: 18),
          ],
        ],
        if (sets.isNotEmpty) ...[
          pw.NewPage(),
          heading('Set Commands'),
          if (keyed(sets)) ...[
            para('Format with Qualifier:'),
            codeLines([
              "InterfaceName.Set(Command, Value, {'Qualifier Key': "
                  "'Qualifier Value'})",
            ]),
          ],
          if (bare(sets)) ...[
            para('Format without Qualifier:'),
            codeLines(['InterfaceName.Set(Command, Value)']),
          ],
          pw.SizedBox(height: 4),
          for (final (i, c) in sets.indexed)
            ...block(c, status: false, first: i == 0),
        ],
        if (statuses.isNotEmpty) ...[
          pw.NewPage(),
          heading('Status Available'),
          para('Call Update once for each command: from then on its status '
              'follows the device on its own.'
              '${statuses.any((c) => !c.canUpdate) ? ' A command with no '
                  'Update example changes as the device answers the other '
                  'Update calls.' : ''}'),
          if (keyed(statuses)) ...[
            para('Format with Qualifier:'),
            codeLines([
              "InterfaceName.Update(Command, {'Qualifier Key': "
                  "'Qualifier Value'})",
              "Value = InterfaceName.ReadStatus(Command, {'Qualifier Key': "
                  "'Qualifier Value'})",
              "InterfaceName.SubscribeStatus(Command, {'Qualifier Key': "
                  "'Qualifier Value'}, FeedbackHandler)",
            ]),
            para('FeedbackHandler is called only when that qualifier gets a '
                'new status.'),
          ],
          if (bare(statuses)) ...[
            para('Format without Qualifier:'),
            codeLines([
              'InterfaceName.Update(Command)',
              'Value = InterfaceName.ReadStatus(Command)',
              'InterfaceName.SubscribeStatus(Command, None, FeedbackHandler)',
            ]),
            para('FeedbackHandler is called when any qualifier gets a new '
                'status.'),
          ],
          pw.SizedBox(height: 4),
          for (final (i, c) in statuses.indexed)
            ...block(c, status: true, first: i == 0),
        ],
      ],
    ),
  );
  return doc.save();
}
