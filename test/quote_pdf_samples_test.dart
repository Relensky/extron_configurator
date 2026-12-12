import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import 'package:extron_configurator/av_device_library.dart';
import 'package:extron_configurator/building_project.dart';
import 'package:extron_configurator/quote_check.dart';
import 'package:extron_configurator/quote_export.dart';
import 'package:extron_configurator/quote_lines.dart';
import 'package:extron_configurator/quote_pdf_text.dart';
import 'package:extron_configurator/quote_reader.dart';
import 'package:extron_configurator/xlsx_writer.dart';

/// Real vendor quotes, read end to end from the PDF.
///
/// The PDFs hold vendor pricing and bank details, so they stay out of the
/// repo. Point QUOTE_SAMPLES_DIR at a folder holding them to run this; without
/// it the test is skipped.
void main() {
  final dir = Platform.environment['QUOTE_SAMPLES_DIR'] ?? '';
  final pdfium = p.join(
      Directory.current.path, 'build', 'native_assets', 'windows', 'pdfium.dll');
  final skip = dir.isEmpty || !Directory(dir).existsSync()
      ? 'QUOTE_SAMPLES_DIR not set'
      : !File(pdfium).existsSync()
          ? 'no pdfium.dll under build/ (build the app once)'
          : null;

  setUpAll(() {
    if (skip == null) {
      Pdfrx.pdfiumModulePath ??= pdfium;
      quotePdfInit = () => pdfrxInitialize(
          tmpPath: Directory.systemTemp.createTempSync('quote_pdf').path);
    }
  });

  test('every sample quote reads and balances to its own subtotal', () async {
    final files = Directory(dir)
        .listSync()
        .whereType<File>()
        .where((f) => f.path.toLowerCase().endsWith('.pdf'))
        .toList();
    expect(files, isNotEmpty);
    final failed = <String>[];
    for (final f in files) {
      final text = await readQuotePdfText(f.path);
      final r = readQuoteText(text, fileName: p.basename(f.path));
      // ignore: avoid_print
      print('${r.balances ? 'OK ' : 'BAD'} ${p.basename(f.path)}: '
          '${r.lines.length} lines, ${r.linesTotal.toStringAsFixed(2)} vs '
          'subtotal ${r.subtotal} total ${r.total} tax ${r.tax} '
          'quote "${r.quoteNumber}"');
      if (Platform.environment['QUOTE_DUMP'] == '1') {
        for (final l in r.lines) {
          // ignore: avoid_print
          print('   ${l.qty} | ${l.partNumber} | ${l.unitPrice} | '
              '${l.extended} | ${l.kind.name} | ${l.description}');
        }
      }
      if (!r.balances) failed.add(p.basename(f.path));
      expect(r.badMath, isEmpty, reason: p.basename(f.path));
    }
    expect(failed, isEmpty);
  }, skip: skip);

  test('and each one checks against the BSS survey project', () async {
    final repo = Directory.current.path;
    final project = await BuildingProject.load(
        p.join(repo, 'RYG campus', 'BSS_project.json'));
    final library = await AvDeviceLibrary.load(
        explicitPath: p.join(repo, 'av_devices.json'));
    // The packages the way the BSS quotes were split.
    project.rfqs.addAll(const [
      ProjectRfq(id: 'extron', title: 'Extron', manufacturers: ['Extron']),
      ProjectRfq(id: 'displays', title: 'Displays', categories: ['Display']),
      ProjectRfq(id: 'cameras', title: 'Cameras', categories: ['Camera']),
      ProjectRfq(id: 'audio', title: 'Audio', categories: ['DSP']),
      ProjectRfq(id: 'misc', title: 'Misc AV', categories: [
        'Projector',
        'USB interface',
        'Wireless presentation',
        'Power controller',
        'Screen',
      ]),
      ProjectRfq(id: 'other', title: 'Other'),
    ]);
    String packageFor(String file) {
      final f = file.toLowerCase();
      if (f.startsWith('extron')) return 'extron';
      if (f.startsWith('sehi')) return 'displays';
      if (f.contains('tracking cams')) return 'cameras';
      if (f.contains('audio')) return 'audio';
      if (f.contains('misc av')) return 'misc';
      return 'other';
    }

    final files = Directory(dir)
        .listSync()
        .whereType<File>()
        .where((f) => f.path.toLowerCase().endsWith('.pdf'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    String money(double v) => '\$${v.toStringAsFixed(2)}';
    final checks = <String, QuoteCheck>{};
    for (final f in files) {
      final name = p.basename(f.path);
      final rfq = project.rfqById(packageFor(name))!;
      final parts =
          partsForPackage(project: project, rfq: rfq, library: library);
      final r = readQuoteText(await readQuotePdfText(f.path), fileName: name);
      final c = checkQuote(r, parts);
      checks[name] = c;
      // ignore: avoid_print
      print('\n== $name -> ${rfq.name} (${parts.length} parts): '
          '${c.parts.where((x) => x.quoted).length} quoted, '
          '${c.missing.length} missing, ${c.extras.length} extra, '
          'like for like ${money(c.likeForLike)} vs estimate '
          '${money(c.estimateTotal)}');
      for (final s in c.issues(money)) {
        // ignore: avoid_print
        print('   $s');
      }
      expect(r.balances, isTrue, reason: name);
    }

    QuoteCheck of(String start) =>
        checks.entries.firstWhere((e) => e.key.startsWith(start)).value;
    PartCheck part(QuoteCheck c, String model) =>
        c.parts.firstWhere((x) => x.part.model == model);
    // Extron's panels are matched by model, one spare over the survey.
    expect(part(of('Extron'), 'TLP Pro 725T').quotedQty, 26);
    expect(part(of('Extron'), 'TLP Pro 725T').how, isNot(MatchHow.guess));
    expect(part(of('Sehi'), 'E758').quotedQty, 18);
    // Perlmutter's "PATR3HWV2" is not the TR311HWV2 the rooms have, and the
    // check says so instead of guessing.
    expect(of('tracking').missing.map((x) => x.part.model),
        contains('TR311HWV2'));
  }, skip: skip);

  test('all of them scan out to one workbook, and their vendors are guessed',
      () async {
    final files = Directory(dir)
        .listSync()
        .whereType<File>()
        .where((f) => f.path.toLowerCase().endsWith('.pdf'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    const vendors = [
      ProjectVendor(id: 'extron', name: 'Extron'),
      ProjectVendor(id: 'div', name: 'One Diversified'),
      ProjectVendor(id: 'cdw', name: 'CDW-G'),
      ProjectVendor(id: 'sehi', name: 'Sehi Computer Products'),
    ];
    final readings = <QuoteReading>[];
    final guessed = <String, String?>{};
    for (final f in files) {
      final name = p.basename(f.path);
      final text = await readQuotePdfText(f.path);
      final r = readQuoteText(text, fileName: name);
      readings.add(r);
      guessed[name] =
          guessQuoteVendor(fileName: name, text: text, vendors: vendors);
      // Every line comes back out as one tab-separated row.
      expect(quoteLinesTsv(r).split('\n'), hasLength(r.lines.length + 1));
    }
    final sheets = quoteReadingSheets(readings);
    expect(sheets.map((s) => s.name).toSet(), hasLength(files.length));
    expect(buildXlsx(sheets), isNotEmpty);
    String? of(String start) =>
        guessed.entries.firstWhere((e) => e.key.startsWith(start)).value;
    expect(of('Extron'), 'extron');
    expect(of('Sehi'), 'sehi');
    expect(of('Lecterns CDW'), 'cdw');
    expect(of('CDW'), 'cdw');
    expect(of('BSS One Diversified'), 'div');
  }, skip: skip);
}
