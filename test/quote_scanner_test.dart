import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/building_project.dart';
import 'package:extron_configurator/quote_check.dart';
import 'package:extron_configurator/quote_export.dart';
import 'package:extron_configurator/quote_lines.dart';
import 'package:extron_configurator/quote_scanner_view.dart';
import 'package:extron_configurator/xlsx_writer.dart';

const _reading = QuoteReading(
  lines: [
    QuotedLine(
      partNumber: '60-1562-02',
      description: 'TLP Pro 725T, "black"',
      qty: 2,
      unitPrice: 1000,
      extended: 2000,
    ),
    QuotedLine(
      description: 'Freight',
      qty: 1,
      unitPrice: 45.5,
      extended: 45.5,
      kind: QuotedLineKind.freight,
    ),
  ],
  subtotal: 2045.5,
  tax: 10,
  total: 2055.5,
  quoteNumber: 'Q-100',
  fileName: 'Extron 011024.pdf',
);

void main() {
  group('writing a read quote out', () {
    test('tab-separated: a header, then a row a line', () {
      final tsv = quoteLinesTsv(_reading).split('\n');
      expect(tsv.first, kQuoteLineColumns.join('\t'));
      expect(tsv[1].split('\t'), [
        '60-1562-02',
        'TLP Pro 725T, "black"',
        '2',
        '1000.00',
        '2000.00',
        'part',
      ]);
      expect(quoteLineTsv(_reading.lines[1]).split('\t').last, 'freight');
    });

    test('CSV quotes what needs it and ends with the totals', () {
      final csv = quoteLinesCsv(_reading);
      expect(csv, contains('"TLP Pro 725T, ""black"""'));
      expect(csv, contains(',Subtotal,,,2045.50,'));
      expect(csv, contains(',Total,,,2055.50,'));
    });

    test('text lines the columns up', () {
      final text = quoteReadingText(_reading);
      expect(text, contains('Quote Q-100'));
      expect(text, contains(r'$2,000.00'));
      expect(text, contains(r'Total      $2,055.50'));
    });

    test('Excel: a sheet a quote, names kept apart and short', () {
      final long = QuoteReading(
        lines: _reading.lines,
        fileName: 'A very long vendor quote file name for Bessey.pdf',
      );
      final sheets = quoteReadingSheets([_reading, _reading, long]);
      expect(sheets.map((s) => s.name), [
        'Extron 011024',
        'Extron 011024 (2)',
        'A very long vendor quote file n',
      ]);
      for (final s in sheets) {
        expect(s.name.length, lessThanOrEqualTo(31));
      }
      final book = ZipDecoder().decodeBytes(buildXlsx(sheets));
      expect(book.files.where((f) => f.name.startsWith('xl/worksheets/sheet')),
          hasLength(3));
    });
  });

  group('guessing the vendor', () {
    const vendors = [
      ProjectVendor(id: 'v1', name: 'Extron'),
      ProjectVendor(id: 'v2', name: 'One Diversified'),
      ProjectVendor(id: 'v3', name: 'CDW-G'),
      ProjectVendor(id: 'v4', name: 'Sehi Computer Products'),
    ];
    String? guess(String file, [String text = '']) =>
        guessQuoteVendor(fileName: file, text: text, vendors: vendors);

    test('from the file name', () {
      expect(guess('Extron 011024.PDF'), 'v1');
      expect(guess('BSS One DIversified Audio 1.pdf'), 'v2');
      expect(guess('Lecterns CDW 041224.pdf'), 'v3');
      expect(guess('Sehi Displays and Mounts.pdf'), 'v4');
    });

    test('from the letterhead when the file name says nothing', () {
      expect(guess('quote.pdf', 'SEHI COMPUTER PRODUCTS\nQuote 12'), 'v4');
    });

    test('nothing when nothing fits', () {
      expect(guess('tracking cams Perlmutter 041224.pdf', 'Perlmutter'),
          isNull);
    });
  });

  group('adding a quote to the job in one step', () {
    AppStateProvider job() {
      final p = AppStateProvider(autoLoadSettings: false);
      p.newProject(name: 'Bessey refresh', building: 'BSS');
      return p;
    }

    test('invites a vendor on the job who was not asked', () {
      final p = job();
      final rfq = p.addProjectRfq(title: 'Extron');
      final v = p.addProjectVendor(name: 'Extron');
      final id = p.addQuoteToRfq(
        rfq.id,
        vendorId: v.id,
        filePath: '/quotes/Extron 011024.pdf',
        reading: _reading,
      );
      expect(id, v.id);
      final bid = p.project.rfqById(rfq.id)!.bidFor(v.id)!;
      expect(bid.amount, 2055.5);
      expect(bid.reference, 'Q-100');
      expect(bid.quotedOn, isNotNull);
      expect(bid.reading!.lines, hasLength(2));
      expect(bid.filePath, isNotEmpty);
    });

    test('makes a vendor that is not on the job, once', () {
      final p = job();
      final rfq = p.addProjectRfq(title: 'Cameras');
      final id = p.addQuoteToRfq(
        rfq.id,
        newVendorName: 'Perlmutter',
        filePath: '/quotes/cams.pdf',
        reading: _reading,
      );
      expect(p.project.vendorById(id)!.name, 'Perlmutter');
      final again = p.addQuoteToRfq(
        rfq.id,
        newVendorName: 'perlmutter',
        filePath: '/quotes/cams2.pdf',
        reading: _reading,
      );
      expect(again, id);
      expect(p.project.vendors, hasLength(1));
    });

    test('keeps the notes and promised date already on the bid', () {
      final p = job();
      final rfq = p.addProjectRfq(title: 'Extron');
      final v = p.addProjectVendor(name: 'Extron');
      p.inviteVendorToRfq(rfq.id, v.id);
      p.setBidQuote(
        rfq.id,
        v.id,
        quotedOn: DateTime(2026, 1, 2),
        amount: 1,
        expectedOn: DateTime(2026, 3, 1),
        notes: 'excludes freight',
      );
      p.addQuoteToRfq(
        rfq.id,
        vendorId: v.id,
        filePath: '/quotes/x.pdf',
        reading: _reading,
        amount: 2000,
      );
      final bid = p.project.rfqById(rfq.id)!.bidFor(v.id)!;
      expect(bid.notes, 'excludes freight');
      expect(bid.expectedOn, DateTime(2026, 3, 1));
      expect(bid.amount, 2000);
    });

    test('no name and no vendor adds nothing', () {
      final p = job();
      final rfq = p.addProjectRfq(title: 'Extron');
      expect(p.addQuoteToRfq(rfq.id, filePath: '/q.pdf'), '');
      expect(p.project.rfqById(rfq.id)!.bids, isEmpty);
    });

    test('the package is guessed: the one the vendor still owes', () {
      final p = job();
      final a = p.addProjectRfq(title: 'Displays');
      final b = p.addProjectRfq(title: 'Extron');
      final v = p.addProjectVendor(name: 'Extron');
      p.inviteVendorToRfq(b.id, v.id);
      expect(guessQuoteRfq(p, _reading, vendorId: v.id), b.id);
      expect(a.id, isNot(b.id));
    });
  });

  group('the dialogs', () {
    Future<AppStateProvider> open(
      WidgetTester tester,
      Widget Function() dialog,
      AppStateProvider p,
    ) async {
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ChangeNotifierProvider<AppStateProvider>.value(
          value: p,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => dialog(),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return p;
    }

    testWidgets('the scanner copies one line, or all of them', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await open(
        tester,
        () => const QuoteScannerDialog(
          scanned: [ScannedQuote(path: '', reading: _reading)],
          currency: r'$',
        ),
        AppStateProvider(autoLoadSettings: false),
      );
      expect(find.byKey(const ValueKey('quote_lines_row_1')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('quote_lines_copy_0')));
      await tester.pump();
      expect(copied, quoteLineTsv(_reading.lines[0]));
      await tester.tap(find.byKey(const ValueKey('quote_scan_copy_all')));
      await tester.pump();
      expect(copied, quoteLinesTsv(_reading));
    });

    testWidgets('adding a quote guesses the vendor, records it and checks it',
        (tester) async {
      final p = AppStateProvider(autoLoadSettings: false);
      p.newProject(name: 'Bessey refresh', building: 'BSS');
      final rfq = p.addProjectRfq(title: 'Extron');
      p.addProjectVendor(name: 'Sehi');
      final v = p.addProjectVendor(name: 'Extron');
      await open(
        tester,
        () => const AddQuoteDialog(
          filePath: '/quotes/Extron 011024.pdf',
          reading: _reading,
        ),
        p,
      );
      expect(find.text('2055.50'), findsOneWidget);
      expect(find.text('Q-100'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('add_quote_vendor')),
          matching: find.textContaining('Extron'),
        ),
        findsWidgets,
      );
      await tester.tap(find.byKey(const ValueKey('add_quote_save')));
      await tester.pumpAndSettle();
      final bid = p.project.rfqById(rfq.id)!.bidFor(v.id)!;
      expect(bid.amount, 2055.5);
      expect(bid.reading, isNotNull);
      expect(find.byKey(const ValueKey('quote_check_dialog')), findsOneWidget);
    });
  });
}
