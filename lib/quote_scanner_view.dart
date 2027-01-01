import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';

import 'app_snack.dart';
import 'app_state.dart';
import 'building_project.dart';
import 'contrast.dart';
import 'cost_estimate.dart' show formatMoney;
import 'file_dialogs.dart';
import 'project_schedule.dart' show formatScheduleDate;
import 'project_timeline_view.dart' show showProjectDatePicker;
import 'quote_ai_reader.dart';
import 'quote_check.dart';
import 'quote_check_view.dart';
import 'quote_export.dart';
import 'quote_lines.dart';
import 'xlsx_writer.dart';

/// One PDF in the scanner: where it is and what it was read as.
class ScannedQuote {
  /// Absolute path.
  final String path;
  final QuoteReading? reading;

  /// The PDF's text, for guessing the vendor when it is added to a job.
  final String text;
  final String error;

  const ScannedQuote({
    required this.path,
    this.reading,
    this.text = '',
    this.error = '',
  });

  String get name =>
      path.isEmpty ? (reading?.fileName ?? 'Quote') : _base(path);
}

String _base(String p) => path.basename(p);

/// Reads [absPath] into a [ScannedQuote], catching what goes wrong.
Future<ScannedQuote> scanQuoteFile(String absPath, {bool ai = false}) async {
  try {
    final (reading, text) = await readQuoteFileWithText(absPath, ai: ai);
    return ScannedQuote(path: absPath, reading: reading, text: text);
  } catch (e) {
    return ScannedQuote(path: absPath, error: 'Could not read it: $e');
  }
}

/// Picks quote PDFs. Empty when nothing was chosen.
Future<List<String>> pickQuotePdfs({
  bool multiple = true,
  String title = 'Pick quote PDFs',
}) async {
  final picked = await pickFilesCompat(
    dialogTitle: title,
    type: FileType.custom,
    allowedExtensions: const ['pdf'],
    allowMultiple: multiple,
  );
  return [
    for (final f in picked?.files ?? const <PlatformFile>[])
      if ((f.path ?? '').isNotEmpty) f.path!,
  ];
}

/// Opens the quote scanner. With [pick] it asks for PDFs straight away.
Future<void> showQuoteScanner(
  BuildContext context, {
  List<ScannedQuote> scanned = const [],
  String? currency,
  bool pick = false,
}) => showDialog<void>(
  context: context,
  builder: (_) => QuoteScannerDialog(
    scanned: scanned,
    currency: currency,
    pick: pick,
  ),
);

/// READS QUOTE PDFS INTO LINES somebody can copy or save: every row as a
/// line with its own copy button, the whole lot to the clipboard as a table
/// Excel pastes, or saved as Excel, CSV or text. Works with no project open;
/// with one, a quote can be added to a package from here.
class QuoteScannerDialog extends StatefulWidget {
  final List<ScannedQuote> scanned;
  final String? currency;
  final bool pick;

  const QuoteScannerDialog({
    super.key,
    this.scanned = const [],
    this.currency,
    this.pick = false,
  });

  @override
  State<QuoteScannerDialog> createState() => _QuoteScannerDialogState();
}

class _QuoteScannerDialogState extends State<QuoteScannerDialog> {
  late final List<ScannedQuote> _quotes = [...widget.scanned];
  int _at = 0;
  bool _busy = false;

  ScannedQuote? get _current =>
      _quotes.isEmpty ? null : _quotes[_at.clamp(0, _quotes.length - 1)];

  String get _currency =>
      widget.currency ?? context.read<AppStateProvider>().currencySymbol;

  @override
  void initState() {
    super.initState();
    if (widget.pick) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _addFiles());
    }
  }

  Future<void> _addFiles() async {
    final files = await pickQuotePdfs();
    if (files.isEmpty || !mounted) return;
    setState(() => _busy = true);
    final first = _quotes.length;
    for (final f in files) {
      final s = await scanQuoteFile(f);
      if (!mounted) return;
      setState(() => _quotes.add(s));
    }
    setState(() {
      _busy = false;
      _at = first;
    });
  }

  Future<void> _readWithAi() async {
    final q = _current;
    if (q == null || q.path.isEmpty) return;
    final i = _quotes.indexOf(q);
    setState(() => _busy = true);
    final s = await scanQuoteFile(q.path, ai: true);
    if (!mounted) return;
    setState(() {
      // Keep the text reading when the AI fails, and say why.
      _quotes[i] = s.reading == null
          ? ScannedQuote(
              path: q.path,
              reading: q.reading,
              text: q.text,
              error: s.error,
            )
          : s;
      _busy = false;
    });
  }

  void _copy(String text, String what) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$what copied to the clipboard.')),
    );
  }

  Future<void> _save(String ext) async {
    final provider = context.read<AppStateProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final theme = Theme.of(context);
    final q = _current;
    final read = [
      for (final s in _quotes)
        if (s.reading != null) s.reading!,
    ];
    if (q?.reading == null || read.isEmpty) return;
    // Excel takes every quote, a sheet each; CSV and text the one showing.
    final all = ext == 'xlsx' && read.length > 1;
    final stem = all
        ? 'Quotes'
        : '${path.basenameWithoutExtension(q!.name)} lines';
    var file = await saveFileCompat(
      dialogTitle: all ? 'Save the quotes' : 'Save the quote lines',
      fileName: '$stem.$ext',
      type: FileType.custom,
      allowedExtensions: [ext],
    );
    if (file == null) return;
    if (!file.toLowerCase().endsWith('.$ext')) file = '$file.$ext';
    try {
      switch (ext) {
        case 'xlsx':
          await File(file).writeAsBytes(
            buildXlsx(
              all
                  ? quoteReadingSheets(read, currency: _currency)
                  : [quoteReadingSheet(q!.reading!, currency: _currency)],
            ),
          );
        case 'csv':
          await File(file).writeAsString(quoteLinesCsv(q!.reading!));
        default:
          await File(file).writeAsString(
            quoteReadingText(q!.reading!, currency: _currency),
          );
      }
      showSavedSnackBar(
        messenger: messenger,
        theme: theme,
        provider: provider,
        message: 'Saved ${path.basename(file)}',
        savedPath: file,
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('Couldn\'t save it: $e'),
          backgroundColor: snackErrorFillOn(messenger),
        ),
      );
    }
  }

  Future<void> _addToProject() async {
    final q = _current;
    if (q == null || q.path.isEmpty) return;
    await showDialog<void>(
      context: context,
      builder: (_) => AddQuoteDialog(
        filePath: q.path,
        reading: q.reading,
        text: q.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final provider = context.watch<AppStateProvider>();
    final muted = theme.colorScheme.onSurfaceVariant;
    final bg = theme.dialogTheme.backgroundColor ?? theme.cardColor;
    final q = _current;
    final reading = q?.reading;
    final size = MediaQuery.sizeOf(context);
    final canAdd = provider.hasOpenProject &&
        provider.project.rfqs.isNotEmpty &&
        q != null &&
        q.path.isNotEmpty;

    return AlertDialog(
      key: const ValueKey('quote_scan_dialog'),
      title: const Text('Scan quotes'),
      content: SizedBox(
        width: math.min(920, size.width - 64),
        height: math.min(620, size.height - 220),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (var i = 0; i < _quotes.length; i++)
                  ChoiceChip(
                    key: ValueKey('quote_scan_file_$i'),
                    selected: i == _at,
                    avatar: Icon(
                      _quotes[i].reading == null
                          ? Icons.error_outline
                          : _quotes[i].reading!.balances &&
                                _quotes[i].reading!.badMath.isEmpty
                          ? Icons.check_circle_outline
                          : Icons.warning_amber_rounded,
                      size: 16,
                      color: _quotes[i].reading == null
                          ? errorTextOn(theme.colorScheme, bg)
                          : _quotes[i].reading!.balances &&
                                _quotes[i].reading!.badMath.isEmpty
                          ? successOn(bg)
                          : warningOn(bg),
                    ),
                    label: Text(_quotes[i].name),
                    onSelected: (_) => setState(() => _at = i),
                  ),
                OutlinedButton.icon(
                  key: const ValueKey('quote_scan_add'),
                  icon: const Icon(Icons.upload_file, size: 18),
                  label: Text(_quotes.isEmpty ? 'Pick PDFs...' : 'Add PDFs...'),
                  onPressed: _busy ? null : _addFiles,
                ),
                if (_busy)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (q == null)
              Expanded(
                child: Center(
                  child: Text(
                    'Pick one or more quote PDFs. They\'re read on this '
                    'computer, and nothing is sent anywhere.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                  ),
                ),
              )
            else ...[
              if (reading != null)
                QuoteReadingSummary(reading: reading, currency: _currency),
              if (q.error.isNotEmpty)
                Text(
                  q.error,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: errorTextOn(theme.colorScheme, bg),
                  ),
                ),
              // The AI is the backup, as on the quote dialog.
              if (q.path.isNotEmpty &&
                  (reading == null || !reading.balances))
                Align(
                  alignment: Alignment.centerLeft,
                  child: Tooltip(
                    message: quoteAiAvailable
                        ? 'Sends this PDF to Azure OpenAI to read'
                        : quoteAiMissing,
                    child: TextButton.icon(
                      key: const ValueKey('quote_scan_ai'),
                      icon: const Icon(Icons.auto_awesome, size: 18),
                      label: const Text('Read with AI'),
                      onPressed: quoteAiAvailable && !_busy
                          ? _readWithAi
                          : null,
                    ),
                  ),
                ),
              const SizedBox(height: 6),
              if (reading != null)
                Expanded(
                  child: QuoteLinesTable(
                    reading: reading,
                    currency: _currency,
                    onCopy: (l) => _copy(quoteLineTsv(l), 'The line'),
                  ),
                )
              else
                const Spacer(),
              if (reading != null) _totals(theme, reading),
            ],
          ],
        ),
      ),
      actions: [
        if (canAdd)
          TextButton.icon(
            key: const ValueKey('quote_scan_to_project'),
            icon: const Icon(Icons.playlist_add, size: 18),
            label: const Text('Add to the project...'),
            onPressed: _busy ? null : _addToProject,
          ),
        TextButton.icon(
          key: const ValueKey('quote_scan_copy_all'),
          icon: const Icon(Icons.copy_all, size: 18),
          label: const Text('Copy all'),
          onPressed: reading == null
              ? null
              : () => _copy(quoteLinesTsv(reading), 'Every line'),
        ),
        PopupMenuButton<String>(
          key: const ValueKey('quote_scan_save'),
          enabled: reading != null,
          tooltip: 'Save the lines',
          onSelected: _save,
          itemBuilder: (_) => [
            PopupMenuItem(
              value: 'xlsx',
              child: Text(
                _quotes.where((s) => s.reading != null).length > 1
                    ? 'Excel (.xlsx), a sheet per quote'
                    : 'Excel (.xlsx)',
              ),
            ),
            const PopupMenuItem(value: 'csv', child: Text('CSV (.csv)')),
            const PopupMenuItem(value: 'txt', child: Text('Text (.txt)')),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.save_alt,
                  size: 18,
                  color: reading == null
                      ? theme.disabledColor
                      : theme.colorScheme.primary,
                ),
                const SizedBox(width: 6),
                Text(
                  'Save as...',
                  style: TextStyle(
                    color: reading == null
                        ? theme.disabledColor
                        : theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _totals(ThemeData theme, QuoteReading r) {
    final totals = quoteTotals(r);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 18,
        runSpacing: 2,
        children: [
          if (r.quoteNumber.isNotEmpty) Text('Quote ${r.quoteNumber}'),
          for (final (label, v) in totals)
            Text(
              '$label ${formatMoney(v, _currency)}',
              style: label == 'Total'
                  ? const TextStyle(fontWeight: FontWeight.bold)
                  : null,
            ),
        ],
      ),
    );
  }
}

/// A read quote's lines as a table: selectable text, and a copy button on
/// every row that copies it tab-separated, ready to paste into a sheet.
class QuoteLinesTable extends StatelessWidget {
  final QuoteReading reading;
  final String currency;
  final void Function(QuotedLine line) onCopy;

  const QuoteLinesTable({
    super.key,
    required this.reading,
    required this.currency,
    required this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final bg = theme.dialogTheme.backgroundColor ?? theme.cardColor;
    final head = theme.textTheme.labelSmall?.copyWith(
      color: muted,
      fontWeight: FontWeight.bold,
    );
    String n(double v) =>
        v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2);

    Widget row(List<Widget> cells) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: cells,
    );
    Widget cell(double? w, Widget child) => w == null
        ? Expanded(child: child)
        : SizedBox(width: w, child: child);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row([
          cell(160, Text('Part number', style: head)),
          cell(null, Text('Description', style: head)),
          cell(48, Text('Qty', style: head, textAlign: TextAlign.right)),
          cell(104, Text('Unit', style: head, textAlign: TextAlign.right)),
          cell(112, Text('Extended', style: head, textAlign: TextAlign.right)),
          cell(64, Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Text('Kind', style: head),
          )),
          const SizedBox(width: 36),
        ]),
        const Divider(height: 8),
        Expanded(
          child: reading.lines.isEmpty
              ? Text(
                  'No priced lines found.',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                )
              : SelectionArea(
                  child: ListView.builder(
                    key: const ValueKey('quote_lines_list'),
                    itemCount: reading.lines.length,
                    itemBuilder: (context, i) {
                      final l = reading.lines[i];
                      final bad = !l.adds;
                      final ink = bad
                          ? errorTextOn(theme.colorScheme, bg)
                          : null;
                      return Padding(
                        key: ValueKey('quote_lines_row_$i'),
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: row([
                          cell(160, Text(l.partNumber,
                              style: theme.textTheme.bodySmall)),
                          cell(null, Text(l.description,
                              style: theme.textTheme.bodySmall)),
                          cell(48, Text(n(l.qty),
                              textAlign: TextAlign.right,
                              style: theme.textTheme.bodySmall)),
                          cell(104, Text(formatMoney(l.unitPrice, currency),
                              textAlign: TextAlign.right,
                              style: theme.textTheme.bodySmall
                                  ?.copyWith(color: ink))),
                          cell(112, Text(formatMoney(l.extended, currency),
                              textAlign: TextAlign.right,
                              style: theme.textTheme.bodySmall
                                  ?.copyWith(color: ink))),
                          cell(64, Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: Text(
                              l.kind == QuotedLineKind.part
                                  ? ''
                                  : l.kind.name,
                              style: theme.textTheme.labelSmall
                                  ?.copyWith(color: muted),
                            ),
                          )),
                          SizedBox(
                            width: 36,
                            child: IconButton(
                              key: ValueKey('quote_lines_copy_$i'),
                              visualDensity: VisualDensity.compact,
                              iconSize: 16,
                              tooltip: 'Copy this line',
                              icon: const Icon(Icons.content_copy),
                              onPressed: () => onCopy(l),
                            ),
                          ),
                        ]),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}

/// The package a quote most likely answers: the one where [vendorId] is
/// still owed a price, then the one whose parts the quote matches most.
/// Null when nothing on the job matches.
String? guessQuoteRfq(
  AppStateProvider p,
  QuoteReading? reading, {
  String vendorId = '',
}) {
  final rfqs = p.project.rfqs;
  if (rfqs.isEmpty) return null;
  if (rfqs.length == 1) return rfqs.first.id;
  final whole = p.priceProject();
  String? best;
  var bestScore = 0.0;
  for (final r in rfqs) {
    var score = 0.0;
    final bid = vendorId.isEmpty ? null : r.bidFor(vendorId);
    if (bid != null) score += bid.quotedOn == null ? 3 : 1;
    if (reading != null) {
      final parts = partsForPackage(
        project: p.project,
        rfq: r,
        package: whole.packageFor(r.id),
        library: p.avDeviceLibrary,
        tier: p.pricingTier,
      );
      final check = checkQuote(reading, parts);
      score += check.parts
          .where((c) => c.quoted && c.how != MatchHow.guess)
          .length;
    }
    if (score > bestScore) {
      best = r.id;
      bestScore = score;
    }
  }
  return best;
}

/// Picks quote PDFs and adds each to the project, one dialog per file. The
/// package and vendor are guessed; [rfqId] and [vendorId] fix them.
Future<void> addQuotesFromPdfs(
  BuildContext context, {
  String? rfqId,
  String? vendorId,
}) async {
  final files = await pickQuotePdfs(
    multiple: vendorId == null,
    title: vendorId == null ? 'Pick the quote PDFs' : 'Pick the quote PDF',
  );
  for (var i = 0; i < files.length; i++) {
    if (!context.mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (_) => AddQuoteDialog(
        filePath: files[i],
        rfqId: rfqId,
        vendorId: vendorId,
        of: files.length > 1 ? (i + 1, files.length) : null,
      ),
    );
    // Cancel stops the rest; Skip (false) moves on.
    if (go == null) return;
  }
}

const String _kNewVendor = '\u0000new';

/// ADDS ONE QUOTE PDF TO THE JOB: reads it, guesses the package and the
/// vendor, and records it (inviting the vendor, or making them, as needed).
/// Then, by default, opens the check.
class AddQuoteDialog extends StatefulWidget {
  /// Absolute path.
  final String filePath;
  final QuoteReading? reading;
  final String text;

  /// Fixed when given; guessed otherwise.
  final String? rfqId;
  final String? vendorId;

  /// "2 of 5" when several files are being added.
  final (int, int)? of;

  const AddQuoteDialog({
    super.key,
    required this.filePath,
    this.reading,
    this.text = '',
    this.rfqId,
    this.vendorId,
    this.of,
  });

  @override
  State<AddQuoteDialog> createState() => _AddQuoteDialogState();
}

class _AddQuoteDialogState extends State<AddQuoteDialog> {
  late QuoteReading? _reading = widget.reading;
  late String _text = widget.text;
  late String _rfqId = widget.rfqId ?? '';
  late String _vendorId = widget.vendorId ?? _kNewVendor;

  /// Set once somebody picks by hand, so a later reading does not re-guess.
  bool _rfqPicked = false;
  bool _vendorPicked = false;

  /// Bumped by each fill: the dropdowns take their new guess.
  int _fills = 0;
  final _newName = TextEditingController();
  final _amount = TextEditingController();
  final _reference = TextEditingController();
  DateTime _on = today();
  bool _busy = false;
  String _error = '';
  bool _checkAfter = true;

  @override
  void initState() {
    super.initState();
    final p = context.read<AppStateProvider>();
    if (_reading == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _read());
    } else {
      _fill(p);
    }
  }

  @override
  void dispose() {
    _newName.dispose();
    _amount.dispose();
    _reference.dispose();
    super.dispose();
  }

  /// Fills what the reading says and nobody has typed, and guesses who and
  /// which package when not given.
  void _fill(AppStateProvider p) {
    final r = _reading;
    if (r != null) {
      final figure = r.total ?? r.subtotal;
      if (_amount.text.trim().isEmpty && figure != null) {
        _amount.text = figure.toStringAsFixed(2);
      }
      if (_reference.text.trim().isEmpty && r.quoteNumber.isNotEmpty) {
        _reference.text = r.quoteNumber;
      }
    }
    if (widget.vendorId == null && !_vendorPicked) {
      _vendorId = guessQuoteVendor(
            fileName: path.basename(widget.filePath),
            text: _text,
            vendors: p.project.vendors,
          ) ??
          _kNewVendor;
    }
    if (widget.rfqId == null && !_rfqPicked) {
      _rfqId = guessQuoteRfq(
            p,
            r,
            vendorId: _vendorId == _kNewVendor ? '' : _vendorId,
          ) ??
          (p.project.rfqs.isEmpty ? '' : p.project.rfqs.first.id);
    }
    _fills++;
  }

  Future<void> _read({bool ai = false}) async {
    final p = context.read<AppStateProvider>();
    setState(() {
      _busy = true;
      _error = '';
    });
    final s = await scanQuoteFile(widget.filePath, ai: ai);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (s.reading == null) {
        _error = s.error;
      } else {
        _reading = s.reading;
        _text = s.text.isNotEmpty ? s.text : _text;
      }
      _fill(p);
    });
  }

  void _save() {
    final p = context.read<AppStateProvider>();
    final nav = Navigator.of(context);
    final isNew = _vendorId == _kNewVendor;
    final id = p.addQuoteToRfq(
      _rfqId,
      vendorId: isNew ? '' : _vendorId,
      newVendorName: isNew ? _newName.text : '',
      filePath: widget.filePath,
      reading: _reading,
      amount: double.tryParse(_amount.text.trim().replaceAll(',', '')),
      reference: _reference.text.trim(),
      quotedOn: _on,
    );
    if (id.isEmpty) return;
    nav.pop(true);
    final rfq = p.project.rfqById(_rfqId);
    if (_checkAfter && _reading != null && rfq != null) {
      showDialog<void>(
        context: nav.context,
        builder: (_) => QuoteCheckDialog(
          rfqId: rfq.id,
          vendorId: id,
          vendorName: p.project.vendorById(id)?.name ?? '',
          parts: partsForRfq(p, rfq),
          currency: p.project.currency,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = context.watch<AppStateProvider>();
    final muted = theme.colorScheme.onSurfaceVariant;
    final bg = theme.dialogTheme.backgroundColor ?? theme.cardColor;
    final currency = p.project.currency;
    final rfqs = p.project.rfqs;
    final rfq = p.project.rfqById(_rfqId);
    final isNew = _vendorId == _kNewVendor;
    final bid = rfq == null || isNew ? null : rfq.bidFor(_vendorId);
    final vendorName = p.project.vendorById(_vendorId)?.name ?? '';
    final canSave = !_busy &&
        rfq != null &&
        (isNew ? _newName.text.trim().isNotEmpty : vendorName.isNotEmpty);

    // Who: those asked first, then the rest of the job's vendors.
    final asked = [
      for (final v in p.project.vendors)
        if (rfq?.bidFor(v.id) != null) v,
    ];
    final others = [
      for (final v in p.project.vendors)
        if (rfq?.bidFor(v.id) == null) v,
    ];

    return AlertDialog(
      key: const ValueKey('add_quote_dialog'),
      title: Text(
        widget.of == null
            ? 'Add a quote'
            : 'Add a quote (${widget.of!.$1} of ${widget.of!.$2})',
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.picture_as_pdf_outlined, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      path.basename(widget.filePath),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (_busy)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              if (_reading != null)
                QuoteReadingSummary(reading: _reading!, currency: currency),
              if (_error.isNotEmpty)
                Text(
                  _error,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: errorTextOn(theme.colorScheme, bg),
                  ),
                ),
              Wrap(
                spacing: 4,
                children: [
                  if (_error.isNotEmpty ||
                      _reading != null && !_reading!.balances)
                    Tooltip(
                      message: quoteAiAvailable
                          ? 'Sends this PDF to Azure OpenAI to read'
                          : quoteAiMissing,
                      child: TextButton.icon(
                        key: const ValueKey('add_quote_ai'),
                        icon: const Icon(Icons.auto_awesome, size: 18),
                        label: const Text('Read with AI'),
                        onPressed: quoteAiAvailable && !_busy
                            ? () => _read(ai: true)
                            : null,
                      ),
                    ),
                  if (_reading != null)
                    TextButton.icon(
                      key: const ValueKey('add_quote_lines'),
                      icon: const Icon(Icons.table_view_outlined, size: 18),
                      label: const Text('See the lines'),
                      onPressed: () => showQuoteScanner(
                        context,
                        scanned: [
                          ScannedQuote(
                            path: widget.filePath,
                            reading: _reading,
                            text: _text,
                          ),
                        ],
                        currency: currency,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (rfqs.isEmpty)
                Text(
                  'This project has no packages out to quote yet.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: errorTextOn(theme.colorScheme, bg),
                  ),
                )
              else
                KeyedSubtree(
                  key: ValueKey('add_quote_rfq_$_fills'),
                  child: DropdownButtonFormField<String>(
                  key: const ValueKey('add_quote_rfq'),
                  initialValue: rfq?.id,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Package',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final r in rfqs)
                      DropdownMenuItem(
                        value: r.id,
                        child: Text(r.name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: widget.rfqId != null
                      ? null
                      : (v) => setState(() {
                          _rfqId = v ?? _rfqId;
                          _rfqPicked = true;
                        }),
                ),
                ),
              const SizedBox(height: 12),
              // Rebuilt when the package changes (the groups move) and when
              // a reading guesses again.
              KeyedSubtree(
                key: ValueKey('add_quote_vendor_${_rfqId}_$_fills'),
                child: DropdownButtonFormField<String>(
                key: const ValueKey('add_quote_vendor'),
                initialValue: _vendorId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'From',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final v in asked)
                    DropdownMenuItem(
                      value: v.id,
                      child: Text(v.name, overflow: TextOverflow.ellipsis),
                    ),
                  for (final v in others)
                    DropdownMenuItem(
                      value: v.id,
                      child: Text(
                        '${v.name}  (not asked yet, will be added)',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  const DropdownMenuItem(
                    value: _kNewVendor,
                    child: Text('New vendor...'),
                  ),
                ],
                onChanged: widget.vendorId != null
                    ? null
                    : (v) => setState(() {
                        _vendorId = v ?? _vendorId;
                        _vendorPicked = true;
                      }),
              ),
              ),
              if (isNew) ...[
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('add_quote_new_vendor'),
                  controller: _newName,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Vendor name',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ],
              if (bid != null && bid.quotedOn != null) ...[
                const SizedBox(height: 6),
                Text(
                  'Replaces $vendorName\'s quote of '
                  '${formatMoney(bid.amount, currency)} from '
                  '${formatScheduleDate(bid.quotedOn!)}.',
                  key: const ValueKey('add_quote_replaces'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: warningOn(bg),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('add_quote_amount'),
                      controller: _amount,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Quoted',
                        prefixText: currency,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('add_quote_ref'),
                      controller: _reference,
                      decoration: const InputDecoration(
                        labelText: 'Their quote number',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Flexible(
                    child: OutlinedButton.icon(
                    key: const ValueKey('add_quote_date'),
                    icon: const Icon(Icons.event, size: 18),
                    label: Text(
                      'Came back ${formatScheduleDate(_on)}',
                      overflow: TextOverflow.ellipsis,
                    ),
                    onPressed: () async {
                      final picked = await showProjectDatePicker(
                        context,
                        initial: _on,
                        title: 'The day the quote came back',
                      );
                      if (picked?.date != null) {
                        setState(() => _on = picked!.date!);
                      }
                    },
                  ),
                  ),
                  const SizedBox(width: 8),
                  const Spacer(),
                  Text('Check it', style: theme.textTheme.bodySmall),
                  Switch(
                    key: const ValueKey('add_quote_check_after'),
                    value: _checkAfter,
                    onChanged: (v) => setState(() => _checkAfter = v),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'The PDF is linked where it sits; nothing is copied.',
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('add_quote_cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.of == null ? 'Cancel' : 'Stop'),
        ),
        if (widget.of != null && widget.of!.$1 < widget.of!.$2)
          TextButton(
            key: const ValueKey('add_quote_skip'),
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Skip this one'),
          ),
        FilledButton(
          key: const ValueKey('add_quote_save'),
          onPressed: canSave ? _save : null,
          child: const Text('Add'),
        ),
      ],
    );
  }
}
