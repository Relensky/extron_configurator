import 'quote_lines.dart';

/// Reads a vendor quote's text into line items, with no AI.
///
/// THE RULE: a row is a line item when it holds a quantity, a unit price and
/// an extended price with qty x unit = extended. That holds for every
/// vendor's layout seen so far (Extron, CDW, One Diversified, Sehi, Granite,
/// Howard, Perlmutter), whatever order their columns come in, and it keeps
/// phone numbers, dates and list prices from being read as parts.
///
/// The quote's own subtotal is then the check that nothing was missed
/// ([QuoteReading.balances]). A reading that does not balance is returned
/// anyway, so the screen can say how far off it is and offer the AI reader.
///
/// [text] is rows with columns kept apart by runs of spaces, as
/// [readQuotePdfText] lays them out.
QuoteReading readQuoteText(String text, {String fileName = ''}) {
  final rows = text
      .split(RegExp(r'\r?\n'))
      .map((l) => l.replaceAll('\f', ''))
      .where((l) => l.trim().isNotEmpty)
      .toList();

  final items = <_Item>[];
  final wraps = <int, String>{};
  final subtotals = <double>[];
  double? tax, freight, total;

  for (var i = 0; i < rows.length; i++) {
    final row = rows[i];
    final money = _money.allMatches(row).toList();

    // The maker's part number on its own row under the item (CDW, Howard).
    final mpn = _mpn.firstMatch(row);
    if (mpn != null && items.isNotEmpty && i - items.last.row <= 4) {
      items.last.part = mpn.group(1)!;
    }

    final hit = money.length >= 2 ? _lineItem(row, money) : null;
    if (hit != null) {
      items.add(hit..row = i);
      continue;
    }

    final label = _totalLabel.firstMatch(row);
    if (label != null) {
      final after = money.where((m) => m.start >= label.end).toList();
      if (after.isNotEmpty) {
        final v = _parseMoney(after.first.group(0)!);
        final word = label.group(0)!.toLowerCase();
        if (word.contains('sub') || word.contains('equipment')) {
          subtotals.add(v);
        } else if (word.contains('tax')) {
          tax ??= v;
        } else if (word.contains('freight') || word.contains('ship')) {
          freight ??= v;
        } else {
          // The last one printed is the quote's bottom line.
          total = v;
        }
        continue;
      }
    }

    // Maybe a wrapped description; which item it belongs to is decided once
    // every item is known.
    if (money.isEmpty &&
        row.trim().length < 80 &&
        !row.contains(':') &&
        !_noise.hasMatch(row)) {
      wraps[i] = _squash(row);
    }
  }
  _attachWraps(items, wraps);

  final lines = [for (final it in items) it.toLine()];
  final sum = lines.fold(0.0, (a, l) => a + l.extended);
  final freightRows = lines
      .where((l) => l.kind == QuotedLineKind.freight)
      .fold(0.0, (a, l) => a + l.extended);
  // Several subtotals (One Diversified prints equipment and with-freight):
  // take the one the rows meet, else the first.
  double? subtotal;
  for (final s in subtotals) {
    if ((s - sum).abs() < 0.02 || (s - (sum - freightRows)).abs() < 0.02) {
      subtotal = s;
      break;
    }
  }
  subtotal ??= subtotals.isEmpty ? null : subtotals.first;

  return QuoteReading(
    lines: lines,
    subtotal: subtotal,
    tax: tax,
    freight: freight ?? (freightRows != 0 ? freightRows : null),
    total: total,
    quoteNumber: _quoteNumber(rows),
    readBy: QuoteReadBy.text,
    readOn: DateTime.now(),
    fileName: fileName,
  );
}

class _Item {
  int row = 0;
  String part;
  final List<String> text;
  final double qty, unit, ext;
  _Item(this.part, this.text, this.qty, this.unit, this.ext);

  QuotedLine toLine() {
    final desc = text.where((t) => t.isNotEmpty).join(' / ');
    // The kind comes from the row itself: a footer about free freight
    // wrapped under the last part does not make it freight.
    final lower = text.first.toLowerCase();
    final kind = RegExp(r'\b(freight|shipping|handling)\b').hasMatch(lower)
        ? QuotedLineKind.freight
        : RegExp(r'e-?waste|recycl|environmental fee|enviromental fee')
                .hasMatch(lower)
            ? QuotedLineKind.fee
            : QuotedLineKind.part;
    return QuotedLine(
      partNumber: part,
      description: desc,
      qty: qty,
      unitPrice: unit,
      extended: ext,
      kind: kind,
    );
  }
}

/// Gives each item the wrapped lines that belong to it.
///
/// Extron prints the model under the part number, so an item whose own row
/// is little more than a part number takes the lines under it. An item whose
/// row already reads as a description leaves them alone: on One Diversified's
/// layout those lines are usually the next item's wrap. An item with no part
/// number on its row looks for one on the line just above or below (APC's
/// AP7900B sits above its price row).
void _attachWraps(List<_Item> items, Map<int, String> wraps) {
  for (var k = 0; k < items.length; k++) {
    final it = items[k];
    final prev = k == 0 ? -1 : items[k - 1].row;
    final next = k + 1 < items.length ? items[k + 1].row : 1 << 30;
    final own = it.text.first
        .replaceAll(it.part, ' ')
        .split(RegExp(r'\s+'))
        .where((w) => RegExp(r'[A-Za-z]{3,}').hasMatch(w))
        .length;
    final below = <String>[];
    for (var r = it.row + 1; r < next && r <= it.row + 2; r++) {
      final w = wraps[r];
      if (w == null) break;
      below.add(w);
    }
    if (own < 3) it.text.addAll(below);
    if (it.part.isEmpty) {
      final near = [
        if (it.row - 1 > prev && wraps[it.row - 1] != null) wraps[it.row - 1]!,
        ...below,
      ];
      for (final w in near) {
        final m = _part.firstMatch(w);
        if (m != null) {
          it.part = m.group(0)!;
          break;
        }
      }
    }
  }
}

final _money = RegExp(
    r'\(?-?\$?\s?-?\d{1,3}(?:,\d{3})*\.\d{2}(?![\d%])\)?|\(?-?\$?\s?\d+\.\d{2}(?![\d%])\)?');
final _int = RegExp(r'(?<![\w.,$/-])\d{1,5}(?![\w.,%/])');
final _part = RegExp(
    r'(?<![\w#/.-])(?=[A-Za-z0-9#/.-]*\d)(?=[A-Za-z0-9#/.-]*[A-Za-z-])[A-Za-z0-9][A-Za-z0-9#/.-]{3,}');
final _mpn = RegExp(r'(?:Mfg\.?\s*Part\s*#|MPN)\s*:\s*(\S+)', caseSensitive: false);
final _totalLabel = RegExp(
    r'(sub[- ]?total|equipment total|grand total|usd total|sales tax|tax\b|freight and g&a total|shipping(?: (?:and|&) handling)?|freight|(?<![\w ]for )\btotal\b(?! for))',
    caseSensitive: false);
final _noise = RegExp(
    r'continued|page \d|confidential|conditions|quotation|prepared|remit|'
    r'item number|unit price|ext\.? price|description|fob|payment terms|'
    r'tax rate|purchased|thank you',
    caseSensitive: false);

double _parseMoney(String s) {
  final t = s.trim();
  final neg = t.startsWith('(') || t.contains('-');
  final v = double.tryParse(t.replaceAll(RegExp(r'[^\d.]'), '')) ?? 0;
  return neg ? -v : v;
}

String _squash(String s) => s.trim().replaceAll(RegExp(r'\s{2,}'), ' ');

/// Finds qty, unit and extended on one row, or null.
_Item? _lineItem(String row, List<RegExpMatch> money) {
  final ints = _int.allMatches(row).toList();
  for (var a = 0; a < money.length - 1; a++) {
    final unit = _parseMoney(money[a].group(0)!);
    final ext = _parseMoney(money[a + 1].group(0)!);
    if (ext == 0) continue;
    // The nearest whole number before the unit price that makes it add up.
    for (final q in ints.reversed) {
      if (q.end > money[a].start) continue;
      final qty = int.parse(q.group(0)!);
      if (qty == 0 || (qty * unit - ext).abs() >= 0.015) continue;
      var head = row.substring(0, q.start);
      if (RegExp(r'^\s*\d{0,3}\s*$').hasMatch(head)) {
        // Qty leads the row (Sehi, Perlmutter): part and text follow it.
        head = row.substring(q.end, money[a].start);
      }
      final cols = head
          .split(RegExp(r'\s{2,}'))
          .map((c) => c.trim())
          .where((c) => c.isNotEmpty && !RegExp(r'^\d{1,3}$').hasMatch(c))
          .toList();
      var part = '';
      for (final c in cols) {
        final m = _part.firstMatch(c);
        if (m != null) {
          part = m.group(0)!;
          break;
        }
      }
      // Whatever sits after the extended price (Extron's list columns,
      // Granite's tax flag) is not description.
      return _Item(part, [cols.join(' ')], qty.toDouble(), unit, ext);
    }
  }
  return null;
}

String _quoteNumber(List<String> rows) {
  final pats = [
    RegExp(r'quot(?:e|ation)\s*(?:#|no\.?|number)\s*:?\s*((?=[A-Z-]*\d)[A-Z0-9][A-Z0-9-]{3,})',
        caseSensitive: false),
    RegExp(r'^\s*quote\s{2,}((?=[A-Z]*\d)[A-Z]?\d[A-Z0-9-]{4,})',
        caseSensitive: false),
  ];
  for (final re in pats) {
    for (final r in rows) {
      final m = re.firstMatch(r);
      if (m != null) return m.group(1)!;
    }
  }
  return '';
}
