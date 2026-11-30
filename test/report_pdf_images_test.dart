import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:extron_configurator/report_pdf.dart';
import 'package:extron_configurator/report_tools.dart';

/// A REPORT'S PDF CARRIES THE DRAWING IT IS ABOUT. The device report, the
/// location report and the run schedule all describe a picture, and a PDF of
/// the tables alone is a list of names nobody can find on the wall.
void main() {
  // The smallest PNG there is: one transparent pixel.
  final pixel = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA'
    '60e6kgAAAABJRU5ErkJggg==',
  );
  const ReportSection devices = (
    title: 'Devices',
    header: ['Device', 'Model'],
    rows: [
      ['Projector 1', 'PowerLite L610U'],
    ],
  );

  int pages(Uint8List pdf) =>
      RegExp(r'/Type\s*/Page[^s]').allMatches(latin1.decode(pdf)).length;

  test('each drawing is a page after the tables', () async {
    final plain = await buildReportSectionsPdf(
      title: 'Bessey 101',
      sections: const [devices],
      compress: false,
    );
    final drawn = await buildReportSectionsPdf(
      title: 'Bessey 101',
      sections: const [devices],
      images: [pixel, pixel],
      compress: false,
    );
    expect(pages(plain), 1);
    expect(pages(drawn), 3);
  });

  // FACTS READ ACROSS: an Item / Value section is labelled facts on paper,
  // not a two-column sheet with "Value" printed over the answers.
  test('an Item / Value section has no Value heading', () async {
    const ReportSection room = (
      title: 'Room',
      header: ['Item', 'Value'],
      rows: [
        ['Room', 'Behavioral And Social Science 109'],
        ['Building', 'BSS'],
        ['Cables by type', 'HDMI x11\nHDBT x3\nUSB x4'],
      ],
    );
    final pdf = await buildReportSectionsPdf(
      title: 'Behavioral And Social Science 109',
      sections: const [room, devices],
      compress: false,
    );
    final out = Platform.environment['RCB_PDF_OUT'];
    if (out != null && out.isNotEmpty) File(out).writeAsBytesSync(pdf);
    final text = latin1.decode(pdf);
    expect(text, isNot(contains('(Value)')));
    expect(text, contains('BUILDING'));
  });

  test('a column blank on every row is left off the PDF; the first stays', () {
    const ReportSection runs = (
      title: 'Cable Schedule',
      header: ['Cable', 'Length', 'Source', 'Destination location'],
      rows: [
        ['C1', '', 'Room PC', ''],
        ['C2', null, 'Laptop', ' '],
      ],
    );
    final kept = dropBlankColumns(runs);
    expect(kept.header, ['Cable', 'Source']);
    expect(kept.rows.first, ['C1', 'Room PC']);
    const ReportSection empty = (
      title: 'Nothing',
      header: ['A', 'B'],
      rows: <List<dynamic>>[],
    );
    expect(dropBlankColumns(empty).header, ['A', 'B']);
  });
}
