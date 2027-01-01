import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';

import 'app_state.dart';
import 'building_project.dart' show ProjectRfq;
import 'contrast.dart';
import 'cost_estimate.dart' show formatMoney;
import 'quote_ai_reader.dart';
import 'quote_check.dart';
import 'quote_lines.dart';
import 'quote_pdf_text.dart';
import 'quote_reader.dart';
import 'quote_scanner_view.dart';
import 'vendor_rfq_view.dart' show resolveVendorQuoteFile;

/// Reads a quote PDF at [absPath]: the text reader, or the AI when [ai] is
/// set. A scan with no text sends the AI pictures of its pages.
Future<QuoteReading> readQuoteFile(String absPath, {bool ai = false}) async =>
    (await readQuoteFileWithText(absPath, ai: ai)).$1;

/// [readQuoteFile], with the PDF's text as well (for guessing the vendor).
Future<(QuoteReading, String)> readQuoteFileWithText(
  String absPath, {
  bool ai = false,
}) async {
  final name = path.basename(absPath);
  final text = await readQuotePdfText(absPath);
  if (!ai) return (readQuoteText(text, fileName: name), text);
  final pages = text.trim().length < 40
      ? await renderQuotePages(absPath)
      : <Uint8List>[];
  return (
    await readQuoteWithAi(text: text, pages: pages, fileName: name),
    text,
  );
}

/// What a package asks for, priced over the whole job, for the check.
List<CheckPart> partsForRfq(AppStateProvider p, ProjectRfq rfq) =>
    partsForPackage(
      project: p.project,
      rfq: rfq,
      package: p.priceProject().packageFor(rfq.id),
      library: p.avDeviceLibrary,
      tier: p.pricingTier,
    );

/// One line saying what a reading found and whether it adds up.
class QuoteReadingSummary extends StatelessWidget {
  final QuoteReading reading;
  final String currency;

  const QuoteReadingSummary({
    super.key,
    required this.reading,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bg = theme.dialogTheme.backgroundColor ?? theme.cardColor;
    final ok = reading.balances && reading.badMath.isEmpty;
    final n = reading.lines.length;
    final what = '$n line${n == 1 ? '' : 's'} read';
    final String says;
    if (n == 0) {
      says = 'No priced lines found.';
    } else if (reading.subtotal == null) {
      says = '$what, coming to ${formatMoney(reading.linesTotal, currency)}. '
          'No subtotal found to check them against.';
    } else if (reading.balances) {
      says = '$what. They add up to the quote\'s '
          '${formatMoney(reading.subtotal!, currency)} subtotal.';
    } else {
      says = '$what, coming to ${formatMoney(reading.linesTotal, currency)}, '
          'but the quote says ${formatMoney(reading.subtotal!, currency)}.';
    }
    final math = reading.badMath.length;
    return Row(
      key: const ValueKey('quote_reading_summary'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          ok ? Icons.check_circle_outline : Icons.warning_amber_rounded,
          size: 18,
          color: ok ? successOn(bg) : warningOn(bg),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '$says${math > 0 ? ' $math line${math == 1 ? ' doesn\'t' : 's don\'t'} '
                      'multiply out.' : ''} '
            '(${reading.readBy.label.toLowerCase()})',
            style: theme.textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

/// A vendor's quote checked against its package, line by line.
///
/// Reads the bid live, so matching a line by hand redraws the check at once.
class QuoteCheckDialog extends StatelessWidget {
  final String rfqId;
  final String vendorId;
  final String vendorName;
  final List<CheckPart> parts;
  final String currency;

  const QuoteCheckDialog({
    super.key,
    required this.rfqId,
    required this.vendorId,
    required this.vendorName,
    required this.parts,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppStateProvider>();
    final rfq = provider.project.rfqById(rfqId);
    final bid = rfq?.bidFor(vendorId);
    final reading = bid?.reading;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final bg = theme.dialogTheme.backgroundColor ?? theme.cardColor;
    String money(double v) => formatMoney(v, currency);

    if (rfq == null || bid == null || reading == null) {
      return AlertDialog(
        title: Text('$vendorName\'s quote'),
        content: const Text('This quote hasn\'t been read.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      );
    }
    final check = checkQuote(reading, parts);
    final issues = check.issues(money);

    Widget partRow(PartCheck p) {
      final ink = !p.quoted || p.qtyGap < 0 || p.priceHigh
          ? errorTextOn(theme.colorScheme, bg)
          : p.how == MatchHow.guess || p.qtyGap > 0
          ? warningOn(bg)
          : null;
      final gap = p.priceGap;
      return Padding(
        key: ValueKey('quote_check_part_${p.part.key}'),
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(
              flex: 4,
              child: Text(
                p.part.label,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(color: ink),
              ),
            ),
            SizedBox(
              width: 92,
              child: Text(
                p.quoted
                    ? '${_n(p.quotedQty)} of ${_n(p.part.qty)}'
                    : 'none of ${_n(p.part.qty)}',
                textAlign: TextAlign.right,
                style: theme.textTheme.bodySmall?.copyWith(color: ink),
              ),
            ),
            SizedBox(
              width: 96,
              child: Text(
                p.quotedUnit == null ? '' : money(p.quotedUnit!),
                textAlign: TextAlign.right,
              ),
            ),
            SizedBox(
              width: 96,
              child: Text(
                p.part.unitPrice > 0 ? money(p.part.unitPrice) : '-',
                textAlign: TextAlign.right,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ),
            SizedBox(
              width: 56,
              child: Text(
                gap == null ? '' : '${gap > 0 ? '+' : ''}${(gap * 100).round()}%',
                textAlign: TextAlign.right,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: p.priceHigh
                      ? errorTextOn(theme.colorScheme, bg)
                      : muted,
                ),
              ),
            ),
            SizedBox(
              width: 130,
              child: Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(
                  p.how?.label ?? '',
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(color: muted),
                ),
              ),
            ),
          ],
        ),
      );
    }

    // Every read line, with what it is matched to and a way to change it.
    Widget lineRow(int i, QuotedLine l, String matchedTo) {
      final choices = <DropdownMenuItem<String>>[
        const DropdownMenuItem(value: '', child: Text('Match automatically')),
        const DropdownMenuItem(value: '-', child: Text('Not on the job')),
        for (final p in parts)
          DropdownMenuItem(
            value: p.key,
            child: Text(p.label, overflow: TextOverflow.ellipsis),
          ),
      ];
      final value = choices.any((c) => c.value == l.matchedKey)
          ? l.matchedKey
          : '';
      return Padding(
        key: ValueKey('quote_check_line_$i'),
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(
              flex: 5,
              child: Text(
                [
                  if (l.partNumber.isNotEmpty) l.partNumber,
                  if (l.description.isNotEmpty) l.description,
                ].join('  '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ),
            SizedBox(
              width: 140,
              child: Text(
                '${_n(l.qty)} x ${money(l.unitPrice)}',
                textAlign: TextAlign.right,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: l.adds ? null : errorTextOn(theme.colorScheme, bg),
                ),
              ),
            ),
            const SizedBox(width: 8),
            if (l.kind != QuotedLineKind.part)
              SizedBox(
                width: 220,
                child: Text(
                  l.kind == QuotedLineKind.freight ? 'freight' : 'fee',
                  style: theme.textTheme.labelSmall?.copyWith(color: muted),
                ),
              )
            else
              SizedBox(
                width: 220,
                child: DropdownButton<String>(
                  key: ValueKey('quote_check_match_$i'),
                  isExpanded: true,
                  isDense: true,
                  value: value,
                  hint: Text(matchedTo),
                  selectedItemBuilder: (_) => [
                    for (final c in choices)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          c.value == '' ? matchedTo : (c.child as Text).data!,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                  ],
                  items: choices,
                  onChanged: (v) => provider.setQuotedLineMatch(
                    rfqId,
                    vendorId,
                    i,
                    v ?? '',
                  ),
                ),
              ),
          ],
        ),
      );
    }

    final matchedTo = <QuotedLine, String>{};
    for (final p in check.parts) {
      for (final l in p.lines) {
        matchedTo[l] = 'auto: ${p.part.label}';
      }
    }
    for (final l in check.extras) {
      matchedTo[l] = l.matchedKey == '-' ? 'not on the job' : 'auto: no match';
    }

    final head = theme.textTheme.labelSmall?.copyWith(
      color: muted,
      fontWeight: FontWeight.bold,
      letterSpacing: 0.6,
    );
    return AlertDialog(
      key: const ValueKey('quote_check_dialog'),
      title: Text('$vendorName against ${rfq.name}'),
      content: SizedBox(
        width: 760,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              QuoteReadingSummary(reading: reading, currency: currency),
              const SizedBox(height: 8),
              if (parts.isEmpty)
                Text(
                  'The package has no parts on the job to check against, so '
                  'all this checks is the quote\'s own math.',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                )
              else
                Wrap(
                  spacing: 18,
                  runSpacing: 4,
                  children: [
                    Text('Like for like: ${money(check.likeForLike)}'),
                    if (check.estimateTotal > 0)
                      Text(
                        'Job estimate: ${money(check.estimateTotal)}',
                        style: TextStyle(color: muted),
                      ),
                    if (check.missingAtEstimate > 0)
                      Text(
                        'Left out, at the estimate: '
                        '${money(check.missingAtEstimate)}',
                        style: TextStyle(
                          color: errorTextOn(theme.colorScheme, bg),
                        ),
                      ),
                  ],
                ),
              const SizedBox(height: 10),
              Text(issues.isEmpty ? 'NOTHING TO RAISE' : 'TO LOOK AT', style: head),
              const SizedBox(height: 4),
              if (issues.isEmpty)
                Text(
                  'Everything on the package is quoted in full, within '
                  '${(kQuotePriceTolerance * 100).round()}% of the estimate.',
                  style: theme.textTheme.bodySmall,
                )
              else
                for (final s in issues)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text('-  $s', style: theme.textTheme.bodySmall),
                  ),
              if (parts.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('THE PACKAGE', style: head),
                Row(
                  children: [
                    const Expanded(flex: 4, child: SizedBox()),
                    for (final (w, t) in const [
                      (92.0, 'Quoted'),
                      (96.0, 'Their unit'),
                      (96.0, 'Estimate'),
                      (56.0, ''),
                      (130.0, ''),
                    ])
                      SizedBox(
                        width: w,
                        child: Text(
                          t,
                          textAlign: TextAlign.right,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: muted,
                          ),
                        ),
                      ),
                  ],
                ),
                for (final p in check.parts) partRow(p),
              ],
              const SizedBox(height: 12),
              Text('THE QUOTE, LINE BY LINE', style: head),
              for (var i = 0; i < reading.lines.length; i++)
                lineRow(i, reading.lines[i], matchedTo[reading.lines[i]] ?? ''),
            ],
          ),
        ),
      ),
      actions: [
        TextButton.icon(
          key: const ValueKey('quote_check_lines'),
          icon: const Icon(Icons.table_view_outlined, size: 18),
          label: const Text('Copy or save the lines'),
          onPressed: () => showQuoteScanner(
            context,
            scanned: [
              ScannedQuote(
                path: resolveVendorQuoteFile(provider, bid.filePath),
                reading: reading,
              ),
            ],
            currency: currency,
          ),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

String _n(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);
