import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:pdfrx/pdfrx.dart';

/// Reads a vendor quote PDF back into text rows that keep its columns.
///
/// Plain text extraction runs a table's columns together on several vendors'
/// layouts (Extron's later pages, One Diversified, Sehi), so each character's
/// position is used instead: words are rebuilt from the character boxes, words
/// at the same height become one row, and a wide gap between words becomes a
/// run of spaces the way a table column reads. [QuoteReader] then works on
/// those rows.
///
/// Returns '' for a PDF with no text layer (a scan); the AI reader is the only
/// way to read one of those.
Future<String> readQuotePdfText(String filePath) async {
  await quotePdfInit();
  final doc = await PdfDocument.openFile(filePath);
  try {
    final pages = <String>[];
    for (final page in doc.pages) {
      final raw = await page.loadText();
      if (raw == null) continue;
      pages.add(layoutPageText(raw.fullText, raw.charRects));
    }
    return pages.join('\n\f\n');
  } finally {
    await doc.dispose();
  }
}

/// The quote's pages as PNG images, for the AI reader when a PDF is a scan
/// with no text. At most [maxPages], at [scale] times the page size.
Future<List<Uint8List>> renderQuotePages(
  String filePath, {
  int maxPages = 8,
  double scale = 2,
}) async {
  await quotePdfInit();
  final doc = await PdfDocument.openFile(filePath);
  try {
    final out = <Uint8List>[];
    for (final page in doc.pages.take(maxPages)) {
      final w = (page.width * scale).round();
      final h = (page.height * scale).round();
      final img = await page.render(
        width: w,
        height: h,
        fullWidth: w.toDouble(),
        fullHeight: h.toDouble(),
        backgroundColor: 0xffffffff,
      );
      if (img == null) continue;
      final image = await img.createImage();
      img.dispose();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (bytes != null) out.add(bytes.buffer.asUint8List());
    }
    return out;
  } finally {
    await doc.dispose();
  }
}

/// Starts the PDF engine. Tests swap in the plain Dart start, which needs no
/// Flutter plugins.
Future<void> Function() quotePdfInit = pdfrxFlutterInitialize;

/// One character and where it sits, in PDF points (y grows upward).
class _Ch {
  final int idx;
  final String ch;
  final PdfRect r;
  _Ch(this.idx, this.ch, this.r);
}

/// A run of text the PDF wrote in one go: a word or a phrase on one line.
class _Run {
  final List<_Ch> chars = [];
  double top = -double.infinity, bottom = double.infinity;
  double left = double.infinity, right = -double.infinity;
  void add(_Ch c) {
    chars.add(c);
    if (c.ch.trim().isEmpty) return;
    if (c.r.top > top) top = c.r.top;
    if (c.r.bottom < bottom) bottom = c.r.bottom;
    if (c.r.left < left) left = c.r.left;
    if (c.r.right > right) right = c.r.right;
  }

  bool get visible => right > left;
  double get height => top - bottom;
  double get mid => (top + bottom) / 2;
}

/// Lays one page's characters out as rows of text. Public for tests.
///
/// Characters are first gathered into the runs the PDF wrote them in, so a
/// decimal point or a thousands comma stays inside its price and lower-case
/// letters stay with their capitals. Runs whose middles line up become one
/// row; a description that wraps onto lines above and below the price stays
/// on rows of its own. Between runs, a gap wider than a letter is a column
/// break and reads as three spaces.
String layoutPageText(String fullText, List<PdfRect> charRects) {
  final n = fullText.length < charRects.length
      ? fullText.length
      : charRects.length;

  final runs = <_Run>[];
  _Run? cur;
  _Ch? last;
  for (var i = 0; i < n; i++) {
    final ch = fullText[i];
    if (ch == '\n' || ch == '\r') {
      cur = null;
      continue;
    }
    final c = _Ch(i, ch, charRects[i]);
    if (ch.trim().isEmpty) {
      cur?.add(c);
      continue;
    }
    final h = c.r.height > 0 ? c.r.height : 1.0;
    final breaks = cur == null ||
        last == null ||
        !cur.visible ||
        c.r.left < last.r.left - h * 0.2 ||
        ((c.r.top + c.r.bottom) / 2 - cur.mid).abs() >
            (cur.height > h ? cur.height : h) * 0.6;
    if (breaks) {
      cur = _Run();
      runs.add(cur);
    }
    cur.add(c);
    last = c;
  }
  final visible = runs.where((r) => r.visible).toList()
    ..sort((a, b) => b.mid.compareTo(a.mid));
  if (visible.isEmpty) return '';

  // Rows: a run joins the row whose middle is within a third of a line.
  final rows = <List<_Run>>[];
  final mids = <double>[];
  final hs = <double>[];
  for (final r in visible) {
    var best = -1;
    var bestD = double.infinity;
    for (var k = rows.length - 1; k >= 0 && k >= rows.length - 6; k--) {
      final d = (r.mid - mids[k]).abs();
      final h = hs[k] > r.height ? hs[k] : r.height;
      if (d <= h * 0.35 && d < bestD) {
        best = k;
        bestD = d;
      }
    }
    if (best < 0) {
      rows.add([r]);
      mids.add(r.mid);
      hs.add(r.height);
    } else {
      rows[best].add(r);
    }
  }

  final out = StringBuffer();
  for (final row in rows) {
    row.sort((a, b) => a.left.compareTo(b.left));
    final line = StringBuffer();
    _Ch? prev;
    var h = 8.0;
    for (final r in row) {
      if (r.height > 0) h = r.height;
    }
    for (final r in row) {
      var pendingSpace = false;
      for (final c in r.chars) {
        if (c.ch.trim().isEmpty) {
          pendingSpace = true;
          continue;
        }
        if (prev != null) {
          final gap = c.r.left - prev.r.right;
          if (gap > h * 1.2) {
            line.write('   ');
          } else if (pendingSpace || c.idx != prev.idx + 1) {
            line.write(gap > h * 0.9 ? '   ' : ' ');
          }
        }
        line.write(c.ch);
        prev = c;
        pendingSpace = false;
      }
    }
    out.writeln(line.toString());
  }
  return out.toString();
}
