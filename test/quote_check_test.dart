import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:pdfrx/pdfrx.dart' show PdfRect;

import 'package:extron_configurator/app_state.dart';
import 'package:extron_configurator/av_device_library.dart';
import 'package:extron_configurator/av_flow_model.dart';
import 'package:extron_configurator/building_project.dart';
import 'package:extron_configurator/quote_ai_reader.dart';
import 'package:extron_configurator/quote_check.dart';
import 'package:extron_configurator/quote_lines.dart';
import 'package:extron_configurator/quote_pdf_text.dart';
import 'package:extron_configurator/quote_reader.dart';

/// ============================================================================
///  READING A VENDOR'S QUOTE, AND CHECKING IT AGAINST THE PACKAGE
/// ============================================================================
///  A returned quote used to be one typed total. These guard the three steps
///  that replaced it: the PDF read line by line with no AI (its own subtotal
///  is the proof nothing was missed), each line tied to a part the package
///  asked for, and the bids ranked like for like so a vendor that left parts
///  out or added spares cannot come top on that alone.
///
///  The layouts below copy how real vendors lay their quotes out (Extron,
///  One Diversified, Sehi, Granite, CDW), with made-up figures.
/// ============================================================================
void main() {
  group('the text reader', () {
    test('Extron: the model sits under the part number, list prices after',
        () {
      const text = '''
QUOTATION # 421999
ITEM   ITEM NUMBER   QTY   QUOTED PRICE   QUOTED TOTAL   LIST PRICE   LIST TOTAL
001   60-1562-02   3   100.00   300.00   200.00   600.00
TLP Pro 725T - Black
002   60-1515-01   2   1,000.50   2,001.00   1,500.00   3,000.00
DTP CrossPoint 84 4K
NSP - Open Market Item
(Continued)
SUB-TOTAL:   2,301.00
USD TOTAL \$   2,301.00   USD LIST TOTAL \$   3,600.00
''';
      final r = readQuoteText(text);
      expect(r.lines, hasLength(2));
      expect(r.lines[0].partNumber, '60-1562-02');
      expect(r.lines[0].description, contains('TLP Pro 725T'));
      expect(r.lines[1].unitPrice, 1000.50);
      expect(r.subtotal, 2301.00);
      // The list total printed after it is not the quote's total.
      expect(r.total, 2301.00);
      expect(r.quoteNumber, '421999');
      expect(r.balances, isTrue);
    });

    test('One Diversified: freight as a line, two subtotals, wrapped text',
        () {
      const text = '''
Quotation Number: QUO-11111-ABCDEF - 0
MANUFACTURER   PART NUMBER   DESCRIPTION   QTY   UNIT PRICE   EXT. PRICE
Epson   V11HA26020   PowerLite L630U Projector   4   \$2,000.00   \$8,000.00
AP7900B   Rack PDU, Switched, 1U
APC   2   \$500.00   \$1,000.00
Diversified   Freight   Freight   1   \$100.00   \$100.00
Subtotal including Freight and G&A   \$9,100.00
Freight and G&A Total   \$100.00
Equipment Total   \$9,000.00
Estimated Sales Tax   \$742.50
TOTAL   \$9,842.50
''';
      final r = readQuoteText(text);
      expect(r.lines.map((l) => l.kind), [
        QuotedLineKind.part,
        QuotedLineKind.part,
        QuotedLineKind.freight,
      ]);
      // APC's part number is printed on the line above its price row.
      expect(r.lines[1].partNumber, 'AP7900B');
      expect(r.subtotal, 9100.00);
      expect(r.tax, 742.50);
      expect(r.total, 9842.50);
      expect(r.quoteNumber, 'QUO-11111-ABCDEF');
      expect(r.balances, isTrue);
    });

    test('Sehi: quantity first; a footer about freight is not freight', () {
      const text = '''
Quantity   Item Number   Description   UOM   Unit Price   Ext. Price
3   4P-B65EJ2U   Sharp 4P-B65EJ2U 4K DISPLAY Each   \$600.00   \$1,800.00
10   CARECYCLE6   CA eWaste Recycling Fee - (35") and up   Each   \$6.00   \$60.00
2   SEHI MISC   UBPX800M2 Blu-Ray Disc Player   Each   \$200.00   \$400.00
dock-to-dock freight.
Subtotal   \$2,260.00
Tax   \$181.50
Total   \$2,441.50
''';
      final r = readQuoteText(text);
      expect(r.lines.map((l) => l.partNumber), [
        '4P-B65EJ2U',
        'CARECYCLE6',
        'UBPX800M2',
      ]);
      expect(r.lines[1].kind, QuotedLineKind.fee);
      expect(r.lines[2].kind, QuotedLineKind.part);
      expect(r.balances, isTrue);
    });

    test('Granite: credits in brackets, a tax rate that is not tax', () {
      const text = '''
Item   Part #   Description   Qty   Price   Extended Price   Tax
1   210-BFXT   OptiPlex Micro Plus 7010   10   \$900.00   \$9,000.00   Yes
2   400-BOQJ   Remove: 256 GB SSD   10   (\$70.00)   (\$700.00)   Yes
Sub Total:   \$8,300.00
Tax Rate: (0.082500)   \$684.75
Total   \$8,984.75
''';
      final r = readQuoteText(text);
      expect(r.lines[1].extended, -700.00);
      expect(r.tax, 684.75);
      expect(r.balances, isTrue);
    });

    test('CDW: its own item number sits between qty and price', () {
      const text = '''
QUOTE DETAILS   QTY   CDW#   UNIT PRICE   EXT. PRICE
SPECTRUM ELIFT 39" EQ W FLOOR CUTOUT   5   7872988   \$4,000.00   \$20,000.00
Mfg. Part#: 55542-20238
SUBTOTAL   \$20,000.00
GRAND TOTAL   \$21,650.00
''';
      final r = readQuoteText(text);
      expect(r.lines.single.qty, 5);
      // The maker's part number wins over the vendor's own.
      expect(r.lines.single.partNumber, '55542-20238');
      expect(r.balances, isTrue);
    });

    test('a line missed shows as not adding up, with the math checked', () {
      const text = '''
Widget   W-1000   2   \$10.00   \$20.00
Subtotal   \$50.00
''';
      final r = readQuoteText(text);
      expect(r.balances, isFalse);
      expect(r.linesTotal, 20.00);
    });
  });

  group('laying a PDF page out as rows', () {
    PdfRect box(double x, double y, {double w = 5, double h = 8}) =>
        PdfRect(x, y + h, x + w, y);

    test('a decimal point and a comma stay inside their price', () {
      // "$1,250.00" with the punctuation boxes sitting low on the baseline,
      // which is what pulled them onto a row of their own before.
      const text = r'$1,250.00';
      final rects = <PdfRect>[];
      var x = 100.0;
      for (final ch in text.split('')) {
        final low = ch == ',' || ch == '.';
        rects.add(box(x, low ? 99 : 100, w: low ? 2 : 5, h: low ? 2 : 8));
        x += low ? 3 : 6;
      }
      expect(layoutPageText(text, rects).trim(), r'$1,250.00');
    });

    test('a wide gap between runs reads as a column break', () {
      const text = 'Qty\nPrice';
      final rects = [
        box(10, 100),
        box(16, 100),
        box(22, 100),
        PdfRect.empty,
        box(200, 100),
        box(206, 100),
        box(212, 100),
        box(218, 100),
        box(224, 100),
      ];
      expect(layoutPageText(text, rects).trim(), 'Qty   Price');
    });
  });

  group('the check against the package', () {
    const parts = [
      CheckPart(
        key: 'tlp',
        model: 'TLP Pro 725T Black',
        partNumber: '60-1562-12',
        manufacturer: 'Extron',
        qty: 4,
        unitPrice: 1000,
      ),
      CheckPart(
        key: 'cp84',
        model: 'DTP CrossPoint 84 4K',
        manufacturer: 'Extron',
        qty: 2,
        unitPrice: 5000,
      ),
      CheckPart(
        key: 'cp84ip',
        model: 'Extron DTP CrossPoint 84 4K IPCP MA',
        manufacturer: 'Extron',
        qty: 3,
        unitPrice: 6000,
      ),
      CheckPart(
        key: 'toggle',
        model: 'Toggle',
        qty: 30,
        unitPrice: 400,
      ),
      CheckPart(
        key: 'cam',
        model: 'TR311HWV2',
        manufacturer: 'AVer',
        qty: 5,
        unitPrice: 1500,
      ),
    ];

    QuotedLine line(
      String part,
      String text,
      double qty,
      double unit, {
      String match = '',
    }) => QuotedLine(
      partNumber: part,
      description: text,
      qty: qty,
      unitPrice: unit,
      extended: qty * unit,
      matchedKey: match,
    );

    final reading = QuoteReading(
      lines: [
        line('60-1562-02', '60-1562-02 / TLP Pro 725T - Black', 5, 900),
        line('60-1515-01', '60-1515-01 / DTP CrossPoint 84 4K', 2, 6000),
        line('60-1515-93', '60-1515-93 / DTP CrossPoint 84 4K IPCP Q MA 70', 3,
            5900),
        // Split across two lines, as One Diversified did.
        line('', 'Inogeni TOGGLE Toggle - USB 3.0 Switcher', 1, 380),
        line('', 'Inogeni Toggle - USB 3.0 Switcher', 29, 380),
        line('CBS350-8P', 'Cisco switch', 2, 300),
      ],
      subtotal: 5 * 900 + 2 * 6000 + 3 * 5900 + 30 * 380 + 600,
    );

    test('lines find their parts, and the gaps are named', () {
      final c = checkQuote(reading, parts);
      PartCheck of(String key) => c.parts.firstWhere((p) => p.part.key == key);

      expect(of('tlp').how, MatchHow.model);
      expect(of('tlp').qtyGap, 1);
      // The plain CrossPoint and the IPCP one each find their own line.
      expect(of('cp84').lines.single.partNumber, '60-1515-01');
      expect(of('cp84ip').lines.single.partNumber, '60-1515-93');
      expect(of('cp84').priceHigh, isTrue);
      // The vendor's two Toggle lines are one part.
      expect(of('toggle').quotedQty, 30);
      expect(of('toggle').how, MatchHow.guess);
      expect(c.missing.single.part.key, 'cam');
      expect(c.extras.single.partNumber, 'CBS350-8P');
      expect(c.clean, isFalse);

      final issues = c.issues((v) => '\$${v.toStringAsFixed(0)}');
      expect(issues, contains('Not quoted: TR311HWV2 (5 needed).'));
      expect(issues.any((s) => s.startsWith('Over the estimate: DTP')), isTrue);
      expect(issues.any((s) => s.startsWith('Not on the package: CBS350')),
          isTrue);
    });

    test('a hand match wins, and "-" keeps a line off the job', () {
      final pinned = reading.copyWith(
        lines: [
          for (final l in reading.lines)
            l.partNumber == 'CBS350-8P'
                ? l.copyWith(matchedKey: 'cam')
                : l.partNumber == '60-1562-02'
                ? l.copyWith(matchedKey: '-')
                : l,
        ],
      );
      final c = checkQuote(pinned, parts);
      final cam = c.parts.firstWhere((p) => p.part.key == 'cam');
      expect(cam.how, MatchHow.pinned);
      expect(cam.quotedQty, 2);
      expect(c.missing.map((p) => p.part.key), ['tlp']);
      expect(c.extras.single.partNumber, '60-1562-02');
    });

    test('like for like: the package quantities at their prices', () {
      final c = checkQuote(reading, parts);
      // tlp 4 x 900, cp84 2 x 6000, cp84ip 3 x 5900, toggle 30 x 380, and
      // the missing camera at the estimate 5 x 1500. The extra switch and
      // the spare panel do not count.
      expect(
        c.likeForLike,
        4 * 900 + 2 * 6000 + 3 * 5900 + 30 * 380 + 5 * 1500,
      );
      expect(c.missingAtEstimate, 7500);
    });

    test('a cheap bid that leaves parts out does not rank first', () {
      final full = QuoteReading(
        lines: [
          line('60-1562-12', 'TLP Pro 725T Black', 4, 1000),
          line('', 'DTP CrossPoint 84 4K', 2, 5000),
          line('', 'DTP CrossPoint 84 4K IPCP MA', 3, 6000),
          line('', 'Toggle', 30, 400),
          line('PATR311HWV2', 'AVer TR311HWV2', 5, 1400),
        ],
      );
      final partial = QuoteReading(
        lines: [line('60-1562-12', 'TLP Pro 725T Black', 4, 950)],
      );
      final rfq = const ProjectRfq(id: 'rfq1', title: 'Extron')
          .withBid(
            RfqBid(
              vendorId: 'full',
              quotedOn: DateTime(2026, 1, 1),
              amount: 59000,
              reading: full,
            ),
          )
          .withBid(
            RfqBid(
              vendorId: 'partial',
              quotedOn: DateTime(2026, 1, 1),
              amount: 3800,
              reading: partial,
            ),
          )
          .withBid(
            RfqBid(
              vendorId: 'typed',
              quotedOn: DateTime(2026, 1, 1),
              amount: 70000,
            ),
          );
      final ranked = rankBids(rfq, parts);
      expect(ranked.map((s) => s.bid.vendorId), ['full', 'partial', 'typed']);
      expect(ranked[1].check!.missing, hasLength(4));
      expect(ranked[2].likeForLike, isFalse);
    });
  });

  group('kept on the project', () {
    test('a bid keeps its reading through the project file', () {
      final bid = RfqBid(
        vendorId: 'v1',
        quotedOn: DateTime(2026, 2, 3),
        amount: 100,
        reading: QuoteReading(
          lines: const [
            QuotedLine(
              partNumber: 'A-1',
              description: 'Thing',
              qty: 2,
              unitPrice: 45,
              extended: 90,
              matchedKey: 'k1',
            ),
            QuotedLine(
              description: 'Freight',
              qty: 1,
              unitPrice: 10,
              extended: 10,
              kind: QuotedLineKind.freight,
            ),
          ],
          subtotal: 100,
          quoteNumber: 'Q-9',
          readBy: QuoteReadBy.ai,
          fileName: 'q.pdf',
        ),
      );
      final back = RfqBid.fromJson(
        jsonDecode(jsonEncode(bid.toJson())) as Map<String, dynamic>,
      );
      final r = back.reading!;
      expect(r.lines, hasLength(2));
      expect(r.lines.first.matchedKey, 'k1');
      expect(r.lines.last.kind, QuotedLineKind.freight);
      expect(r.readBy, QuoteReadBy.ai);
      expect(r.balances, isTrue);
      // A bid with no reading writes nothing new.
      expect(const RfqBid(vendorId: 'v2').toJson().containsKey('reading'),
          isFalse);
    });

    test('the AI answer becomes a reading held to the same check', () {
      final r = readingFromAiJson(
        jsonEncode({
          'quoteNumber': 'Q-1',
          'lines': [
            {'part': 'X-1', 'description': 'Thing', 'qty': 2, 'unit': 5,
              'ext': 10, 'kind': 'part'},
            {'part': '', 'description': 'Shipping', 'qty': 1, 'unit': '\$4.00',
              'ext': null, 'kind': 'freight'},
          ],
          'subtotal': 14,
          'total': null,
        }),
      );
      expect(r.readBy, QuoteReadBy.ai);
      expect(r.lines.last.extended, 4);
      expect(r.balances, isTrue);
      expect(r.total, isNull);
    });
  });

  group('on the job', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('rcb_quote_'));
    tearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {}
    });

    String writeRoom() {
      final configPath = path.join(dir.path, 'r0_config.json');
      File(configPath).writeAsStringSync(
        jsonEncode({
          'SYSTEM_SETUP': {'gui_full_room_name': 'Bessey 101'},
        }),
      );
      File(path.join(dir.path, 'r0_config_av_flow.json')).writeAsStringSync(
        jsonEncode({
          'nodes': [
            for (final id in ['PROJECTORDEVICE_1', 'PROJECTORDEVICE_2'])
              AvNode(
                id: id,
                label: 'Projector',
                model: 'PowerLite L610U',
                pos: Offset.zero,
                ports: const [],
              ).toJson(),
          ],
        }),
      );
      return configPath;
    }

    test('a read quote is checked against the master list, and a hand '
        'match survives reading it again', () {
      final p = AppStateProvider(autoLoadSettings: false);
      p.avDeviceLibrary = AvDeviceLibrary.empty()
        ..upsert(
          const AvDeviceTemplate(
            model: 'PowerLite L610U',
            manufacturer: 'Epson',
            partNumber: 'V11HA29020',
            category: 'Projector',
            price: 1000,
            ports: [],
          ),
        );
      p.newProject(name: 'Bessey refresh', building: 'BSS');
      final rfq = p.addProjectRfq(title: 'Epson package');
      p.updateProjectRfq(rfq.copyWith(manufacturers: const ['Epson']));
      final v = p.addProjectVendor(name: 'Alpha AV');
      p.inviteVendorToRfq(rfq.id, v.id);
      p.addRoomToProject(writeRoom());

      final reading = QuoteReading(
        lines: const [
          QuotedLine(
            partNumber: 'V11HA29020',
            description: 'Epson PowerLite L610U',
            qty: 2,
            unitPrice: 900,
            extended: 1800,
          ),
          QuotedLine(
            partNumber: 'ELPMB-1',
            description: 'Ceiling mount',
            qty: 2,
            unitPrice: 50,
            extended: 100,
          ),
        ],
        subtotal: 1900,
        fileName: 'alpha.pdf',
      );
      p.setBidQuote(rfq.id, v.id, quotedOn: DateTime(2026, 4, 1), amount: 1900);
      p.setBidReading(rfq.id, v.id, reading);

      final parts = partsForPackage(
        project: p.project,
        rfq: p.project.rfqById(rfq.id)!,
        package: p.priceProject().packageFor(rfq.id),
        library: p.avDeviceLibrary,
        tier: p.pricingTier,
      );
      expect(parts.single.qty, 2);
      final bid = p.project.rfqById(rfq.id)!.bidFor(v.id)!;
      final c = checkQuote(bid.reading!, parts);
      expect(c.parts.single.how, MatchHow.partNumber);
      expect(c.extras.single.partNumber, 'ELPMB-1');

      p.setQuotedLineMatch(rfq.id, v.id, 1, '-');
      p.setBidReading(rfq.id, v.id, reading);
      final again = p.project.rfqById(rfq.id)!.bidFor(v.id)!.reading!;
      expect(again.lines[1].matchedKey, '-');

      // Taking the quote off takes the reading with it.
      p.setBidQuote(rfq.id, v.id, quotedOn: null);
      expect(p.project.rfqById(rfq.id)!.bidFor(v.id)!.reading, isNull);
    });

    test('a manual-room job (the BSS survey) is checked against its rooms '
        'and the catalog', () async {
      final repo = Directory.current.path;
      final project = await BuildingProject.load(
        path.join(repo, 'RYG campus', 'BSS_project.json'),
      );
      final library = await AvDeviceLibrary.load(
        explicitPath: path.join(repo, 'av_devices.json'),
      );
      project.rfqs.add(
        const ProjectRfq(
          id: 'rfq1',
          title: 'Extron',
          manufacturers: ['Extron'],
        ),
      );
      final parts = partsForPackage(
        project: project,
        rfq: project.rfqs.single,
        library: library,
      );
      final tlp = parts.firstWhere((p) => p.model == 'TLP Pro 725T');
      expect(tlp.manufacturer, 'Extron');
      expect(tlp.qty, 25);
      expect(tlp.unitPrice, greaterThan(0));
      // Nothing from another maker is on the Extron package.
      expect(parts.any((p) => p.model.contains('Epson')), isFalse);

      final c = checkQuote(
        const QuoteReading(
          lines: [
            QuotedLine(
              partNumber: '60-1562-02',
              description: '60-1562-02 / TLP Pro 725T - Black',
              qty: 26,
              unitPrice: 1000,
              extended: 26000,
            ),
          ],
        ),
        parts,
      );
      final got = c.parts.firstWhere((p) => p.part.model == 'TLP Pro 725T');
      expect(got.quotedQty, 26);
      expect(got.how, isNot(MatchHow.guess));
    });
  });

  test('the AI reader is off without a key in the build', () {
    // Tests run with no dart-defines, so it must say why rather than call.
    expect(quoteAiAvailable, isFalse);
    expect(quoteAiMissing, contains('secrets.json'));
  });
}
