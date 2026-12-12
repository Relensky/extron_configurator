/// What a vendor's quote PDF says, line by line.
///
/// Stored on the bid ([RfqBid.reading]) so the check against the package and
/// the comparison between vendors are worked out from the paper, not from one
/// total typed off it. No Flutter imports: the project file and the agent API
/// both use it.
library;

/// What kind of row a quoted line is.
enum QuotedLineKind {
  /// A part. The only kind matched against the package.
  part,

  /// Freight, shipping, handling.
  freight,

  /// E-waste, recycling, environmental and other per-unit fees.
  fee;

  static QuotedLineKind byName(String? name) => QuotedLineKind.values
      .firstWhere((k) => k.name == name, orElse: () => QuotedLineKind.part);
}

/// One row of a vendor's quote.
class QuotedLine {
  /// The vendor's part number for it, or the maker's when the quote gives
  /// both (CDW's "Mfg. Part#", Howard's "MPN").
  final String partNumber;

  /// Everything else the row says: maker, model, description.
  final String description;

  final double qty;
  final double unitPrice;

  /// The extended price as printed. Kept rather than worked out, because a
  /// row whose qty times price does not equal it is a vendor mistake worth
  /// showing.
  final double extended;

  final QuotedLineKind kind;

  /// The package part ([MasterPartLine.key]) somebody matched this to by
  /// hand. '' lets the check match it. '-' means "matches nothing on the
  /// job", so it stays an extra rather than being guessed again.
  final String matchedKey;

  const QuotedLine({
    this.partNumber = '',
    this.description = '',
    required this.qty,
    required this.unitPrice,
    required this.extended,
    this.kind = QuotedLineKind.part,
    this.matchedKey = '',
  });

  /// The row's own arithmetic holds, to the cent.
  bool get adds => (qty * unitPrice - extended).abs() < 0.015;

  QuotedLine copyWith({String? matchedKey, QuotedLineKind? kind}) =>
      QuotedLine(
        partNumber: partNumber,
        description: description,
        qty: qty,
        unitPrice: unitPrice,
        extended: extended,
        kind: kind ?? this.kind,
        matchedKey: matchedKey ?? this.matchedKey,
      );

  Map<String, dynamic> toJson() => {
    if (partNumber.isNotEmpty) 'part': partNumber,
    if (description.isNotEmpty) 'text': description,
    'qty': qty,
    'unit': unitPrice,
    'ext': extended,
    if (kind != QuotedLineKind.part) 'kind': kind.name,
    if (matchedKey.isNotEmpty) 'match': matchedKey,
  };

  factory QuotedLine.fromJson(Map<String, dynamic> j) => QuotedLine(
    partNumber: j['part']?.toString() ?? '',
    description: j['text']?.toString() ?? '',
    qty: (j['qty'] as num?)?.toDouble() ?? 0,
    unitPrice: (j['unit'] as num?)?.toDouble() ?? 0,
    extended: (j['ext'] as num?)?.toDouble() ?? 0,
    kind: QuotedLineKind.byName(j['kind']?.toString()),
    matchedKey: j['match']?.toString() ?? '',
  );
}

/// How a reading was made.
enum QuoteReadBy {
  /// From the PDF's text, in the app, with no AI.
  text('Read from the PDF'),

  /// By the AI reader, because the text reader could not balance it.
  ai('Read by AI'),

  /// Typed or corrected by hand.
  typed('Entered by hand');

  final String label;
  const QuoteReadBy(this.label);

  static QuoteReadBy byName(String? name) => QuoteReadBy.values
      .firstWhere((k) => k.name == name, orElse: () => QuoteReadBy.text);
}

/// A whole quote, read.
class QuoteReading {
  final List<QuotedLine> lines;

  /// The quote's own figures, null when it does not print one.
  final double? subtotal;
  final double? tax;
  final double? freight;
  final double? total;

  /// The vendor's quote number as printed, '' when none was found.
  final String quoteNumber;

  final QuoteReadBy readBy;

  /// When it was read. Shown beside the result and used to tell a re-read
  /// from the first one.
  final DateTime? readOn;

  /// The file it was read from, so a different PDF dropped on the bid is
  /// known to be a new quote rather than the same one again.
  final String fileName;

  const QuoteReading({
    this.lines = const [],
    this.subtotal,
    this.tax,
    this.freight,
    this.total,
    this.quoteNumber = '',
    this.readBy = QuoteReadBy.text,
    this.readOn,
    this.fileName = '',
  });

  /// What the rows add up to, freight and fee rows included.
  double get linesTotal =>
      lines.fold(0.0, (a, l) => a + l.extended);

  double _sumOf(QuotedLineKind k) => lines
      .where((l) => l.kind == k)
      .fold(0.0, (a, l) => a + l.extended);

  /// What the part rows add up to.
  double get partsTotal => _sumOf(QuotedLineKind.part);

  /// THE CHECK THAT NOTHING WAS MISSED: the rows add up to the quote's own
  /// subtotal. Vendors print freight either inside or outside it, so either
  /// reading counts.
  bool get balances {
    final s = subtotal;
    if (s == null || lines.isEmpty) return false;
    bool near(double a) => (a - s).abs() < 0.02;
    return near(linesTotal) ||
        near(linesTotal - _sumOf(QuotedLineKind.freight)) ||
        near(partsTotal);
  }

  /// Rows whose qty times price is not what they print.
  List<QuotedLine> get badMath => lines.where((l) => !l.adds).toList();

  /// The figure a bid is ranked on: the total when the quote prints one,
  /// else the subtotal, else the rows.
  double get bestTotal => total ?? subtotal ?? linesTotal;

  QuoteReading copyWith({List<QuotedLine>? lines, QuoteReadBy? readBy}) =>
      QuoteReading(
        lines: lines ?? this.lines,
        subtotal: subtotal,
        tax: tax,
        freight: freight,
        total: total,
        quoteNumber: quoteNumber,
        readBy: readBy ?? this.readBy,
        readOn: readOn,
        fileName: fileName,
      );

  Map<String, dynamic> toJson() => {
    'lines': [for (final l in lines) l.toJson()],
    if (subtotal != null) 'subtotal': subtotal,
    if (tax != null) 'tax': tax,
    if (freight != null) 'freight': freight,
    if (total != null) 'total': total,
    if (quoteNumber.isNotEmpty) 'quoteNumber': quoteNumber,
    'readBy': readBy.name,
    if (readOn != null) 'readOn': readOn!.toIso8601String(),
    if (fileName.isNotEmpty) 'fileName': fileName,
  };

  factory QuoteReading.fromJson(Map<String, dynamic> j) => QuoteReading(
    lines: [
      for (final l in (j['lines'] as List? ?? const []))
        if (l is Map) QuotedLine.fromJson(l.cast<String, dynamic>()),
    ],
    subtotal: (j['subtotal'] as num?)?.toDouble(),
    tax: (j['tax'] as num?)?.toDouble(),
    freight: (j['freight'] as num?)?.toDouble(),
    total: (j['total'] as num?)?.toDouble(),
    quoteNumber: j['quoteNumber']?.toString() ?? '',
    readBy: QuoteReadBy.byName(j['readBy']?.toString()),
    readOn: DateTime.tryParse(j['readOn']?.toString() ?? ''),
    fileName: j['fileName']?.toString() ?? '',
  );
}
