import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'quote_lines.dart';

/// The AI backup for reading a vendor quote: Azure OpenAI, the same service
/// the CTS Dashboard uses, keyed from secrets.json at build time.
///
/// ONLY WHEN ASKED. The text reader (lib/quote_reader.dart) reads every quote
/// seen so far with no AI. This is offered when it cannot balance one, or the
/// PDF is a scan with no text, and it runs only when somebody presses the
/// button, since it sends the vendor's document to Azure. What comes back is
/// held to the same check: its lines must add up to its subtotal.

const String _key = String.fromEnvironment('AZURE_OPENAI_API_KEY');
const String _endpoint = String.fromEnvironment('AZURE_OPENAI_ENDPOINT');
const String _deployment = String.fromEnvironment(
  'AZURE_OPENAI_DEPLOYMENT',
  defaultValue: 'gpt-5.4',
);

/// This build has an AI key compiled in.
bool get quoteAiAvailable => _key.trim().isNotEmpty && _endpoint.trim().isNotEmpty;

/// Why the AI reader is not offered, for a tooltip.
const String quoteAiMissing =
    'AI reading is not set up in this build (no Azure OpenAI key in '
    'secrets.json).';

const String _prompt = '''
Read this vendor quote and return a json object:
{"quoteNumber": string, "lines": [{"part": string, "description": string,
"qty": number, "unit": number, "ext": number, "kind": "part"|"freight"|"fee"}],
"subtotal": number|null, "tax": number|null, "freight": number|null,
"total": number|null}
One entry per priced line item, in order, exactly as printed. "part" is the
manufacturer part number when the quote gives one, else the vendor's item
number. "unit" and "ext" are the quoted unit and extended prices (not list
prices); credits are negative. Freight or shipping rows are kind "freight";
e-waste, recycling and environmental fees are "fee". "subtotal" is the
printed subtotal of the line items before tax. Use null for figures the quote
does not print. Do not invent lines or fix the vendor's math.''';

/// Reads a quote with the AI. [text] is the PDF's text as laid out by
/// [readQuotePdfText] ('' for a scan); [pages] are PNG images of the pages,
/// sent when there is no text or the text could not be read.
Future<QuoteReading> readQuoteWithAi({
  required String text,
  List<Uint8List> pages = const [],
  String fileName = '',
  http.Client? client,
}) async {
  if (!quoteAiAvailable) throw Exception(quoteAiMissing);
  final base = _endpoint.trim().endsWith('/')
      ? _endpoint.trim()
      : '${_endpoint.trim()}/';
  final url = Uri.parse('${base}openai/v1/chat/completions');
  final content = <Map<String, dynamic>>[
    {'type': 'text', 'text': _prompt},
    if (text.trim().isNotEmpty)
      {'type': 'text', 'text': 'The quote, as text:\n$text'},
    for (final png in pages)
      {
        'type': 'image_url',
        'image_url': {
          'url': 'data:image/png;base64,${base64Encode(png)}',
          'detail': 'high',
        },
      },
  ];
  final body = jsonEncode({
    'model': _deployment,
    'messages': [
      // JSON mode needs "json" in a plain-text message.
      {
        'role': 'system',
        'content': 'You read purchasing quotes. Reply with a json object only.',
      },
      {'role': 'user', 'content': content},
    ],
    'response_format': {'type': 'json_object'},
    'max_completion_tokens': 16000,
  });
  final c = client ?? http.Client();
  try {
    final res = await c
        .post(
          url,
          headers: {
            'Content-Type': 'application/json; charset=utf-8',
            'api-key': _key,
          },
          body: body,
        )
        .timeout(const Duration(seconds: 180));
    if (res.statusCode != 200) {
      throw Exception('Azure OpenAI answered HTTP ${res.statusCode}');
    }
    final json = jsonDecode(utf8.decode(res.bodyBytes));
    final answer = json['choices']?[0]?['message']?['content'];
    if (answer is! String || answer.trim().isEmpty) {
      throw Exception('Azure OpenAI gave an empty answer');
    }
    return readingFromAiJson(answer, fileName: fileName);
  } finally {
    if (client == null) c.close();
  }
}

/// Turns the AI's json answer into a reading. Public for tests.
QuoteReading readingFromAiJson(String answer, {String fileName = ''}) {
  final j = jsonDecode(answer);
  if (j is! Map) throw const FormatException('Not a json object');
  double? num0(Object? v) => v is num
      ? v.toDouble()
      : v is String
      ? double.tryParse(v.replaceAll(RegExp(r'[^\d.-]'), ''))
      : null;
  final lines = <QuotedLine>[];
  for (final l in (j['lines'] as List? ?? const [])) {
    if (l is! Map) continue;
    final qty = num0(l['qty']) ?? 0;
    final unit = num0(l['unit']) ?? 0;
    final ext = num0(l['ext']) ?? qty * unit;
    if (qty == 0 && ext == 0) continue;
    lines.add(
      QuotedLine(
        partNumber: l['part']?.toString().trim() ?? '',
        description: l['description']?.toString().trim() ?? '',
        qty: qty,
        unitPrice: unit,
        extended: ext,
        kind: QuotedLineKind.byName(l['kind']?.toString()),
      ),
    );
  }
  return QuoteReading(
    lines: lines,
    subtotal: num0(j['subtotal']),
    tax: num0(j['tax']),
    freight: num0(j['freight']),
    total: num0(j['total']),
    quoteNumber: j['quoteNumber']?.toString().trim() ?? '',
    readBy: QuoteReadBy.ai,
    readOn: DateTime.now(),
    fileName: fileName,
  );
}
