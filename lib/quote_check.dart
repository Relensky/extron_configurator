import 'av_device_library.dart';
import 'building_project.dart';
import 'project_estimate.dart';
import 'quote_lines.dart';

/// Checks a vendor's quote against what the package asked for, and ranks the
/// quotes on a package like for like.
///
/// No Flutter imports: the Quotes tab, the agent API and the tests share it.

/// How far a unit price can sit from the job's own before it is called out.
const double kQuotePriceTolerance = 0.10;

/// One part the package wants bought.
class CheckPart {
  /// [MasterPartLine.key], or `manual|<model>` for a manual room's part.
  final String key;
  final String model;
  final String partNumber;
  final String manufacturer;
  final String description;

  /// Units the job buys.
  final double qty;

  /// What the job holds per unit. 0 when it has no figure.
  final double unitPrice;

  const CheckPart({
    required this.key,
    this.model = '',
    this.partNumber = '',
    this.manufacturer = '',
    this.description = '',
    required this.qty,
    this.unitPrice = 0,
  });

  factory CheckPart.fromMaster(MasterPartLine l) => CheckPart(
    key: l.key,
    model: l.model,
    partNumber: l.partNumber,
    manufacturer: l.manufacturer,
    description: l.description,
    qty: l.boughtQty,
    unitPrice: l.unitPrice,
  );

  /// What the part is called on screen.
  String get label => model.trim().isNotEmpty
      ? model.trim()
      : description.trim().isNotEmpty
      ? description.trim()
      : partNumber;
}

/// The parts a package is checked against.
///
/// The master list's lines when the package has any. A job made of manual
/// rooms (an RYG survey import like BSS) has none, so its rooms' equipment is
/// counted up instead, looked up in the catalog for a maker, part number and
/// price, and given to this package by the package's own rules.
List<CheckPart> partsForPackage({
  required BuildingProject project,
  required ProjectRfq rfq,
  VendorPackage? package,
  AvDeviceLibrary? library,
  PricingTier tier = PricingTier.education,
}) {
  final lines = package?.lines ?? const <MasterPartLine>[];
  if (lines.isNotEmpty) {
    return [
      for (final l in lines)
        if (!l.logOnly && l.boughtQty > 0) CheckPart.fromMaster(l),
    ];
  }
  final qty = <String, double>{};
  final category = <String, String>{};
  final name = <String, String>{};
  for (final room in project.manualRooms) {
    for (final e in room.equipment) {
      final m = e.model.trim();
      if (m.isEmpty || e.quantity <= 0) continue;
      final k = m.toLowerCase();
      qty[k] = (qty[k] ?? 0) + e.quantity;
      category.putIfAbsent(k, () => e.category);
      name.putIfAbsent(k, () => m);
    }
  }
  final out = <CheckPart>[];
  for (final k in qty.keys) {
    final model = name[k]!;
    final t = library == null ? null : catalogMatch(library, model);
    final key = 'manual|$k';
    final tag = project.rfqForPart(
      key,
      manufacturer: t?.manufacturer ?? '',
      category: category[k] ?? t?.category ?? '',
    );
    if (tag.rfq?.id != rfq.id) continue;
    out.add(
      CheckPart(
        key: key,
        model: model,
        partNumber: t?.partNumber ?? '',
        manufacturer: t?.manufacturer ?? '',
        description: category[k] ?? '',
        qty: qty[k]!,
        unitPrice: t?.priceForTier(tier).price ?? 0,
      ),
    );
  }
  out.sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
  return out;
}

/// The catalog entry a manual room's model name means.
///
/// Survey data names models loosely ("TLP Pro 725T" for "TLP Pro 725T
/// Black", "Epson EB-L630U"), so after an exact name it tries the catalog
/// models that start with it, then the name without the maker in front.
/// Priced, current entries win.
AvDeviceTemplate? catalogMatch(AvDeviceLibrary library, String model) {
  final exact = library.templateForModel(model);
  if (exact != null) return exact;
  final want = _norm(model);
  if (want.length < 3) return null;
  AvDeviceTemplate? best;
  int rank(AvDeviceTemplate t) =>
      (t.retired ? 0 : 2) + (t.isUnpriced ? 0 : 1);
  for (final t in library.all) {
    final m = _norm(t.model);
    final maker = _norm(t.manufacturer);
    final bare = maker.isNotEmpty && want.startsWith(maker)
        ? want.substring(maker.length)
        : want;
    if (bare.length < 3) continue;
    if (m == bare || m.startsWith(bare) && m.length - bare.length <= 6) {
      if (best == null || rank(t) > rank(best)) best = t;
    }
  }
  return best;
}

/// How a quoted line was tied to a part.
enum MatchHow {
  /// Somebody picked it.
  pinned('matched by hand'),

  /// The part numbers are the same.
  partNumber('same part number'),

  /// The model is in the vendor's part number or text.
  model('model matches'),

  /// Only the words line up. Shown as a guess to confirm.
  guess('best guess - check it');

  final String label;
  const MatchHow(this.label);
}

/// One package part and what the quote says about it.
class PartCheck {
  final CheckPart part;
  final List<QuotedLine> lines;
  final MatchHow? how;

  const PartCheck(this.part, this.lines, this.how);

  bool get quoted => lines.isNotEmpty;

  double get quotedQty => lines.fold(0.0, (a, l) => a + l.qty);

  double get quotedTotal => lines.fold(0.0, (a, l) => a + l.extended);

  /// The unit price, averaged over the lines when a vendor split it.
  double? get quotedUnit =>
      quotedQty > 0 ? quotedTotal / quotedQty : null;

  /// Quoted less needed: positive is more than asked for.
  double get qtyGap => quotedQty - part.qty;

  /// The share the quoted unit price sits above (+) or below (-) the job's
  /// own. Null when either side has no figure.
  double? get priceGap {
    final u = quotedUnit;
    if (u == null || part.unitPrice <= 0) return null;
    return (u - part.unitPrice) / part.unitPrice;
  }

  bool get priceHigh => (priceGap ?? 0) > kQuotePriceTolerance;
  bool get priceLow => (priceGap ?? 0) < -kQuotePriceTolerance;
}

/// A quote checked against its package.
class QuoteCheck {
  final QuoteReading reading;
  final List<PartCheck> parts;

  /// Part lines the vendor quoted that match nothing on the package.
  final List<QuotedLine> extras;

  const QuoteCheck(this.reading, this.parts, this.extras);

  List<PartCheck> get missing => parts.where((p) => !p.quoted).toList();
  List<PartCheck> get short =>
      parts.where((p) => p.quoted && p.qtyGap < 0).toList();
  List<PartCheck> get over =>
      parts.where((p) => p.quoted && p.qtyGap > 0).toList();
  List<PartCheck> get priceHigh => parts.where((p) => p.priceHigh).toList();
  List<PartCheck> get priceLow => parts.where((p) => p.priceLow).toList();
  List<PartCheck> get guesses =>
      parts.where((p) => p.how == MatchHow.guess).toList();

  double _rows(QuotedLineKind k) => reading.lines
      .where((l) => l.kind == k)
      .fold(0.0, (a, l) => a + l.extended);

  /// What the job holds for the whole package.
  double get estimateTotal =>
      parts.fold(0.0, (a, p) => a + p.part.qty * p.part.unitPrice);

  /// The missing parts at the job's own price: what this quote leaves out.
  double get missingAtEstimate =>
      missing.fold(0.0, (a, p) => a + p.part.qty * p.part.unitPrice);

  /// THE FIGURE BIDS ARE RANKED ON: what this vendor would charge for exactly
  /// what the package asks - the quantity the job needs at their unit price,
  /// the parts they left out at the job's own price, plus their freight and
  /// fees. Tax is left out, since vendors charge it differently. Spares one
  /// vendor added and another did not stop deciding who is cheapest.
  double get likeForLike {
    var sum = 0.0;
    for (final p in parts) {
      sum += p.part.qty * (p.quotedUnit ?? p.part.unitPrice);
    }
    return sum + _rows(QuotedLineKind.freight) + _rows(QuotedLineKind.fee);
  }

  /// Nothing to raise: it balances, the math holds, nothing is missing, short
  /// or a guess, and no price is outside the tolerance.
  bool get clean =>
      reading.balances &&
      reading.badMath.isEmpty &&
      missing.isEmpty &&
      short.isEmpty &&
      guesses.isEmpty &&
      priceHigh.isEmpty;

  /// The things to look at, most serious first, one sentence each.
  List<String> issues(String Function(double) money) {
    String n(double v) => v == v.roundToDouble()
        ? v.toStringAsFixed(0)
        : v.toStringAsFixed(2);
    final out = <String>[];
    if (!reading.balances) {
      out.add(
        reading.subtotal == null
            ? 'No subtotal found on the quote to check the lines against.'
            : 'The lines add up to ${money(reading.linesTotal)}, but the '
                  'quote says ${money(reading.subtotal!)}.',
      );
    }
    for (final l in reading.badMath) {
      out.add(
        '${l.partNumber.isEmpty ? l.description : l.partNumber}: '
        '${n(l.qty)} x ${money(l.unitPrice)} is not the '
        '${money(l.extended)} printed.',
      );
    }
    for (final p in missing) {
      out.add('Not quoted: ${p.part.label} (${n(p.part.qty)} needed).');
    }
    for (final p in short) {
      out.add(
        'Short: ${p.part.label}, ${n(p.quotedQty)} quoted of '
        '${n(p.part.qty)}.',
      );
    }
    for (final p in over) {
      out.add(
        'More than needed: ${p.part.label}, ${n(p.quotedQty)} quoted of '
        '${n(p.part.qty)}.',
      );
    }
    for (final p in priceHigh) {
      out.add(
        'Over the estimate: ${p.part.label} at ${money(p.quotedUnit!)}, '
        '${(p.priceGap! * 100).round()}% above ${money(p.part.unitPrice)}.',
      );
    }
    for (final p in guesses) {
      out.add(
        'Check the match: ${p.part.label} was matched to '
        '"${quotedLineName(p.lines.first)}".',
      );
    }
    for (final l in extras) {
      out.add(
        'Not on the package: ${quotedLineName(l)} '
        '(${n(l.qty)} at ${money(l.unitPrice)}).',
      );
    }
    return out;
  }

  Map<String, dynamic> toJson() => {
    'balances': reading.balances,
    'linesTotal': reading.linesTotal,
    'subtotal': reading.subtotal,
    'total': reading.total,
    'estimateTotal': estimateTotal,
    'likeForLike': likeForLike,
    'missingAtEstimate': missingAtEstimate,
    'parts': [
      for (final p in parts)
        {
          'key': p.part.key,
          'part': p.part.label,
          'needed': p.part.qty,
          'quoted': p.quotedQty,
          'estimateUnit': p.part.unitPrice,
          'quotedUnit': p.quotedUnit,
          'priceGap': p.priceGap,
          'match': p.how?.name,
          'lines': [for (final l in p.lines) l.toJson()],
        },
    ],
    'extras': [for (final l in extras) l.toJson()],
  };
}

/// A quoted line as one short name: its part number and description, without
/// saying the part number twice.
String quotedLineName(QuotedLine l) {
  final d = l.description.trim();
  final pn = l.partNumber.trim();
  if (pn.isEmpty) return d;
  if (d.isEmpty) return pn;
  return d.toLowerCase().contains(pn.toLowerCase()) ? d : '$pn $d';
}

/// Ties the quote's lines to the package's parts and checks each one.
QuoteCheck checkQuote(QuoteReading reading, List<CheckPart> parts) {
  final byKey = {for (final p in parts) p.key: p};
  final got = <String, List<QuotedLine>>{for (final p in parts) p.key: []};
  final how = <String, MatchHow>{};
  final extras = <QuotedLine>[];

  // Hand matches first; they are never second-guessed.
  final open = <QuotedLine>[];
  for (final l in reading.lines) {
    if (l.kind != QuotedLineKind.part) continue;
    if (l.matchedKey == '-') {
      extras.add(l);
    } else if (byKey.containsKey(l.matchedKey)) {
      got[l.matchedKey]!.add(l);
      how[l.matchedKey] = MatchHow.pinned;
    } else {
      open.add(l);
    }
  }

  // Then the strongest automatic matches, each line to one part. A part can
  // take several lines (a vendor that splits 1 + 29 of the same switcher).
  final scored = <(QuotedLine, double, List<CheckPart>)>[];
  for (final l in open) {
    var best = 0.0;
    var tops = <CheckPart>[];
    for (final p in parts) {
      final s = matchScore(p, l);
      if (s > best + 1e-9) {
        best = s;
        tops = [p];
      } else if (s > 0 && (s - best).abs() < 1e-9) {
        tops.add(p);
      }
    }
    if (best > 0) {
      scored.add((l, best, tops));
    } else {
      extras.add(l);
    }
  }
  scored.sort((a, b) => b.$2.compareTo(a.$2));
  final best = <String, double>{};
  for (final (l, s, tops) in scored) {
    // A tie goes to the part still short the most.
    tops.sort((a, b) {
      double left(CheckPart p) =>
          p.qty - got[p.key]!.fold(0.0, (x, q) => x + q.qty);
      return left(b).compareTo(left(a));
    });
    final p = tops.first;
    // A part already matched by model does not also take a line that only
    // mentions it ("lift adapter for Epson L730U" is not an L730U).
    final top = best[p.key];
    if (top != null && top >= 75 && s < 75) {
      extras.add(l);
      continue;
    }
    best[p.key] = top == null || s > top ? s : top;
    got[p.key]!.add(l);
    final h = s >= 100
        ? MatchHow.partNumber
        : s >= 75
        ? MatchHow.model
        : MatchHow.guess;
    final was = how[p.key];
    if (was == null || h.index > was.index && was != MatchHow.pinned) {
      how[p.key] = h;
    }
  }

  return QuoteCheck(
    reading,
    [for (final p in parts) PartCheck(p, got[p.key]!, how[p.key])],
    extras,
  );
}

/// How well [line] fits [part]: 0 for no match, 100 for the same part number,
/// 76-90 for the model found in the vendor's part number or text, 40-60 when
/// only the words line up.
double matchScore(CheckPart part, QuotedLine line) {
  final pn = _norm(line.partNumber);
  final ppn = _norm(part.partNumber);
  if (pn.length >= 3 && ppn.length >= 3 && pn == ppn) return 100;
  final makerWords = _tokens(part.manufacturer);
  final model = _norm(part.model);
  final modelBare = model.isEmpty
      ? ''
      : _norm(
          _tokens(part.model).where((t) => !makerWords.contains(t)).join(),
        );
  for (final m in {model, modelBare}) {
    if (m.length < 4 || pn.length < 4) continue;
    if (pn == m) return 90;
    if (pn.contains(m) && RegExp(r'\d').hasMatch(m)) return 85;
  }

  final text = '${line.partNumber} ${line.description}';
  final have = _tokens(text);
  final glued = _norm(text);
  final want = _words(part.model.isEmpty ? part.description : part.model)
      .where((t) => !makerWords.contains(t))
      .toSet();
  if (want.isEmpty) return 0;
  // Model numbers decide; plain words only count when there are none.
  var digits = want
      .where((t) => RegExp(r'\d').hasMatch(t) && !RegExp(r'^\d+k?$').hasMatch(t))
      .toSet();
  // Plain numbers ("CrossPoint 84 4K") count when the model has nothing
  // stronger.
  if (digits.isEmpty) {
    digits = want.where((t) => RegExp(r'\d').hasMatch(t)).toSet();
  }
  if (digits.isNotEmpty) {
    for (final d in digits) {
      if (!have.contains(d) && !(d.length >= 4 && glued.contains(d))) {
        return 0;
      }
    }
    final hit = want.where(have.contains).length;
    // Short letter-only words a vendor drops ("EB" in Epson's EB-L630U, "DO"
    // in IN1804 DO) cost a little rather than the match.
    final shortMissing = want
        .where((t) => !have.contains(t) && t.length <= 2 && !RegExp(r'\d').hasMatch(t))
        .length;
    // Every word of the model on the line reads as the model itself
    // (Extron's "DTP CrossPoint 84 4K" under 60-1515-01).
    if (hit + shortMissing == want.length) {
      final extra = (have.length - hit) * 0.1;
      return 80 - shortMissing * 2 - (extra > 2 ? 2 : extra);
    }
    return 50 + hit - (have.length - hit) * 0.1;
  }
  if (!want.every(have.contains)) return 0;
  return 40 + want.length - (have.length - want.length) * 0.1;
}

String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

Set<String> _words(String s) => {
  for (final t in s.toLowerCase().split(RegExp(r'[^a-z0-9]+')))
    if (t.isNotEmpty) t,
};

Set<String> _tokens(String s) {
  final out = <String>{};
  for (final t in s.toLowerCase().split(RegExp(r'[^a-z0-9]+'))) {
    if (t.isNotEmpty) out.add(t);
  }
  for (final t in s.toLowerCase().split(RegExp(r'\s+'))) {
    final j = t.replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (j.isNotEmpty) out.add(j);
  }
  return out;
}

/// One bid's place in the comparison.
class BidStanding {
  final RfqBid bid;

  /// Null when the bid has no reading to check, or the package no parts.
  final QuoteCheck? check;

  const BidStanding(this.bid, this.check);

  /// The figure it is ranked on: [QuoteCheck.likeForLike] when it was read,
  /// else what was typed.
  double get figure => check?.likeForLike ?? bid.amount;

  /// Ranked on the paper rather than on a typed total.
  bool get likeForLike => check != null;
}

/// The priced bids on a package, best first.
///
/// Bids that were read are ranked like for like; one that was only typed is
/// ranked on its total and says so. A bid that leaves parts out is still
/// ranked, with those parts at the job's own price, so a low but incomplete
/// bid cannot come top on the strength of what it left out.
List<BidStanding> rankBids(ProjectRfq rfq, List<CheckPart> parts) {
  final out = <BidStanding>[];
  for (final b in rfq.bids) {
    final reading = b.reading;
    if (b.declined || b.quotedOn == null) continue;
    final check = reading != null && reading.lines.isNotEmpty && parts.isNotEmpty
        ? checkQuote(reading, parts)
        : null;
    if (check == null && b.amount <= 0) continue;
    out.add(BidStanding(b, check));
  }
  out.sort((a, b) => a.figure.compareTo(b.figure));
  return out;
}

/// Words in a company name that say nothing about which company it is.
const Set<String> _vendorNoise = {
  'inc', 'llc', 'ltd', 'corp', 'corporation', 'company', 'the', 'and', 'of',
  'group', 'solutions', 'technology', 'technologies', 'systems', 'services',
  'av', 'audio', 'video', 'usa', 'america', 'americas', 'international',
  'electronics', 'new', 'vendor', 'one', 'all', 'pro',
};

/// Which of [vendors] a quote is from, going by its file name and text, or
/// null when none or several fit equally well.
///
/// A name word found in the file name counts most (people name quotes after
/// the vendor), then one near the top of the text, where the letterhead is.
String? guessQuoteVendor({
  required String fileName,
  required String text,
  required List<ProjectVendor> vendors,
}) {
  final file = ' ${fileName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ')} ';
  final flat = text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ');
  final top = ' ${flat.length > 1500 ? flat.substring(0, 1500) : flat} ';
  final all = ' $flat ';
  String? best;
  var bestScore = 0;
  var tied = false;
  for (final v in vendors) {
    final words = v.name
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((w) => w.length >= 3 && !_vendorNoise.contains(w))
        .toSet();
    var score = 0;
    for (final w in words) {
      final at = ' $w ';
      if (file.contains(at)) {
        score += 3;
      } else if (top.contains(at)) {
        score += 2;
      } else if (all.contains(at)) {
        score += 1;
      }
    }
    if (score == 0) continue;
    if (score > bestScore) {
      best = v.id;
      bestScore = score;
      tied = false;
    } else if (score == bestScore) {
      tied = true;
    }
  }
  return tied ? null : best;
}
