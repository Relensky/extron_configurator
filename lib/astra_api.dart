// ============================================================================
// [FEATURE - ASTRA SCHEDULE]: Ad Astra (Astra Schedule 8, the campus room
// scheduling system at https://www.aaiscloud.com/CAStateUChico), read with
// the Astra API account. Copied from instructor_contact_flutter
// (lib/core/services/astra/astra_api.dart), itself ported from the CTS
// Dashboard - the request, the answer's format and the sign-in are the same.
//
// The API: GET ~api/calendar/calendarList with `fields`, `filter` and
// `limit`. Rows come back as arrays in the order of `fields`. Times are
// minutes from midnight. ActivityTypeCode 1 is a class section, 2 an event.
// Facts found against the live instance (2026-12-09, in the Dashboard):
//   - `start` above 0 always returns nothing, so there is no paging: one
//     request per day (a weekday is ~1,000 rows, ~1 s), limit 5000;
//   - the filter must be URL-encoded whole ("&&" inside it);
//   - a day is (StartDate >= day 00:00) && (StartDate < day 23:59) - "spans
//     the day" filters drag in semester-long series rows with no room.
//
// Sign-in: POST ~api/logon with {"username", "password"} as JSON sets the
// session cookie, with a browser-like user agent and the redirects after it
// followed on Astra's own host (never on to Shibboleth). Whether it took is
// checked with a one-row calendar call. A call answered by a redirect to
// Logon.aspx means the session ran out: sign in again once and repeat it. A
// rejected account is not tried again with the same password for
// [kAstraRejectedPause] - every 15 minutes for a day could lock it.
//
// [SECURITY - BUILD-TIME SECRETS]: the account is ASTRA_API_USER /
// ASTRA_API_PASSWORD in the untracked secrets.json the build is pointed at:
//
//   flutter run   --dart-define-from-file=secrets.json
//   flutter build windows --dart-define-from-file=secrets.json
//
// (installer\build_installer.ps1 -Build adds the flag when the repo has a
// secrets.json.) This keeps the password out of the repository, NOT out of
// the exe: a --dart-define is a constant in the build and can be read back
// out of it. A build without it simply has no Astra bookings.
// ============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Chico's Astra instance.
const String kAstraBase = 'https://www.aaiscloud.com/CAStateUChico';

const Duration kAstraRejectedPause = Duration(minutes: 30);

/// Astra busy (HTTP 429/5xx, a timeout, a dropped connection): the pauses
/// before each retry. After the last, [AstraBusy].
const List<Duration> kAstraBusyRetries = [
  Duration(seconds: 2),
  Duration(seconds: 6),
];

/// The columns asked for, in the order each row comes back.
const List<String> kAstraFields = [
  'ActivityId',
  'ActivityName',
  'StartDate',
  'EndDate',
  'StartMinute',
  'EndMinute',
  'ActivityTypeCode',
  'BuildingCode',
  'RoomNumber',
  'IsPrivate',
  'MeetingType',
  'ParentActivityName',
];

/// Shown instead of a private event's title.
const String kAstraPrivateName = 'Private event';

typedef AstraLogin = ({String user, String password});

/// The Astra API account compiled into the build (secrets.json), or null.
class AstraAccount {
  AstraAccount._();

  static const String _buildUser = String.fromEnvironment('ASTRA_API_USER');
  static const String _buildPassword = String.fromEnvironment(
    'ASTRA_API_PASSWORD',
  );

  static AstraLogin? get fromBuild =>
      _buildUser.isEmpty || _buildPassword.isEmpty
      ? null
      : (user: _buildUser, password: _buildPassword);
}

/// One booking of one room.
class AstraEvent {
  const AstraEvent({
    required this.id,
    required this.name,
    required this.date,
    required this.endDate,
    required this.startMinute,
    required this.endMinute,
    required this.typeCode,
    required this.building,
    required this.room,
    this.isPrivate = false,
    this.meetingType = '',
    this.section = '',
  });

  final String id;
  final String name;

  /// The day it starts on (date only, local).
  final DateTime date;
  final DateTime endDate;
  final int startMinute;
  final int endMinute;

  /// 1 a class section, 2 an event.
  final int typeCode;
  final String building;
  final String room;
  final bool isPrivate;

  /// LEC, LAB... for a class; empty for an event.
  final String meetingType;

  /// "ACCT 201 08" for a class.
  final String section;

  bool get isClass => typeCode == 1;
  bool get hasRoom => building.isNotEmpty && room.isNotEmpty;

  /// "BUILDING ROOM", upper case - the schedule's location key.
  String get locationKey => astraLocationKey(building, room);

  Map<String, dynamic> toJson() => {
    'i': id,
    'n': name,
    's': _day(date),
    if (!_sameDay(date, endDate)) 'e': _day(endDate),
    'a': startMinute,
    'b': endMinute,
    't': typeCode,
    'bc': building,
    'rn': room,
    if (isPrivate) 'p': true,
    if (meetingType.isNotEmpty) 'm': meetingType,
    if (section.isNotEmpty) 'pa': section,
  };

  static AstraEvent? fromJson(Object? j) {
    if (j is! Map) return null;
    final date = astraParseDay('${j['s']}');
    if (date == null) return null;
    return AstraEvent(
      id: '${j['i'] ?? ''}',
      name: '${j['n'] ?? ''}',
      date: date,
      endDate: astraParseDay('${j['e'] ?? ''}') ?? date,
      startMinute: _int(j['a']),
      endMinute: _int(j['b']),
      typeCode: _int(j['t']),
      building: '${j['bc'] ?? ''}',
      room: '${j['rn'] ?? ''}',
      isPrivate: j['p'] == true,
      meetingType: '${j['m'] ?? ''}',
      section: '${j['pa'] ?? ''}',
    );
  }
}

/// "BUILDING ROOM" as the schedule keys rooms: upper case, single spaces.
String astraLocationKey(String building, String room) =>
    '${building.trim()} ${room.trim()}'
        .toUpperCase()
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

String _day(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}'
    '-${d.day.toString().padLeft(2, '0')}';

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// The date (local midnight) at the start of [s] ("2027-01-04",
/// "2027-01-04T08:00:00"); null when it is not a date.
DateTime? astraParseDay(String s) {
  if (s.length >= 10 && s.codeUnitAt(4) == 45 && s.codeUnitAt(7) == 45) {
    final y = int.tryParse(s.substring(0, 4));
    final m = int.tryParse(s.substring(5, 7));
    final d = int.tryParse(s.substring(8, 10));
    if (y != null &&
        m != null &&
        d != null &&
        m >= 1 &&
        m <= 12 &&
        d >= 1 &&
        d <= 31) {
      return DateTime(y, m, d);
    }
  }
  final p = DateTime.tryParse(s);
  return p == null ? null : DateTime(p.year, p.month, p.day);
}

String _quote(String s) => s.replaceAll('"', '');

/// The calendarList request for every booking that starts on [day], or only
/// those in [building] [room] from [day] for [days] days.
String astraCalendarUrl(
  DateTime day, {
  int days = 1,
  String? building,
  String? room,
  String base = kAstraBase,
}) {
  final from = DateTime(day.year, day.month, day.day);
  final to = from.add(Duration(days: days - 1));
  var filter =
      '(StartDate>="${_day(from)}T00:00:00")'
      '&&(StartDate<"${_day(to)}T23:59:59")';
  if (building != null && room != null) {
    filter +=
        '&&(BuildingCode=="${_quote(building)}")'
        '&&(RoomNumber=="${_quote(room)}")';
  }
  return '$base/~api/calendar/calendarList?action=get'
      '&fields=${kAstraFields.join(',')}'
      '&filter=${Uri.encodeComponent(filter)}'
      '&sortOrder=${Uri.encodeComponent('+StartDate,+StartMinute')}'
      '&start=0&limit=5000';
}

/// The call that tells whether a sign-in took: one calendar row.
String astraSignInCheckUrl(String base) =>
    '$base/~api/calendar/calendarList?action=get&fields=ActivityName'
    '&start=0&limit=1';

/// Astra answered with something other than calendar rows.
class AstraFormatException implements Exception {
  const AstraFormatException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Astra wants a sign-in this copy cannot give it.
class AstraSignInNeeded implements Exception {
  const AstraSignInNeeded([this.reason = 'Astra needs a sign-in']);
  final String reason;
  @override
  String toString() => reason;
}

/// Astra kept timing out or answering "busy" (HTTP 429/5xx) after retries.
class AstraBusy implements Exception {
  const AstraBusy([this.reason = 'Astra is busy']);
  final String reason;
  @override
  String toString() => reason;
}

/// The bookings in a calendarList answer. A private event keeps its time and
/// room but not its title. Throws [AstraFormatException] for an error
/// answer or anything that is not the expected JSON.
List<AstraEvent> parseAstraCalendarList(String body) {
  Object? j;
  try {
    j = jsonDecode(body);
  } catch (_) {
    throw AstraFormatException(
      'Astra did not answer with JSON '
      '(${body.length > 60 ? '${body.substring(0, 60)}...' : body})',
    );
  }
  if (j is! Map) throw const AstraFormatException('Unexpected Astra answer');
  if (j['ErrorCode'] != null || j['Message'] != null && j['data'] == null) {
    throw AstraFormatException(
      'Astra error: ${j['Message'] ?? j['ErrorCode']}',
    );
  }
  final fields = '${j['fields'] ?? ''}'.split(',');
  final data = j['data'];
  if (data is! List) throw const AstraFormatException('No rows in the answer');
  int col(String name) {
    final i = fields.indexOf(name);
    // Older answers without `fields`: the order asked for.
    return i >= 0 ? i : kAstraFields.indexOf(name);
  }

  final iId = col('ActivityId'),
      iName = col('ActivityName'),
      iStart = col('StartDate'),
      iEnd = col('EndDate'),
      iFrom = col('StartMinute'),
      iTo = col('EndMinute'),
      iType = col('ActivityTypeCode'),
      iBldg = col('BuildingCode'),
      iRoom = col('RoomNumber'),
      iPriv = col('IsPrivate'),
      iMeet = col('MeetingType'),
      iSect = col('ParentActivityName');
  Object? at(List row, int i) => i >= 0 && i < row.length ? row[i] : null;
  String str(List row, int i) => (at(row, i) ?? '').toString().trim();

  final out = <AstraEvent>[];
  for (final row in data) {
    if (row is! List) continue;
    final date = astraParseDay(str(row, iStart));
    if (date == null) continue;
    final priv = at(row, iPriv);
    final isPrivate = priv == true || priv == 1 || '$priv' == '1';
    out.add(
      AstraEvent(
        id: str(row, iId),
        name: isPrivate ? kAstraPrivateName : str(row, iName),
        date: date,
        endDate: astraParseDay(str(row, iEnd)) ?? date,
        startMinute: _int(at(row, iFrom)),
        endMinute: _int(at(row, iTo)),
        typeCode: _int(at(row, iType)),
        building: str(row, iBldg),
        room: str(row, iRoom),
        isPrivate: isPrivate,
        meetingType: str(row, iMeet),
        section: isPrivate ? '' : str(row, iSect),
      ),
    );
  }
  return out;
}

/// "7:30 AM" for 450.
String formatAstraMinute(int minute) {
  final m = minute.clamp(0, 24 * 60);
  final h24 = (m ~/ 60) % 24;
  final h = h24 % 12 == 0 ? 12 : h24 % 12;
  return '$h:${(m % 60).toString().padLeft(2, '0')} ${h24 < 12 ? 'AM' : 'PM'}';
}

/// Fetches an Astra API URL with a signed-in session.
abstract class AstraTransport {
  Future<String> get(String url);
}

typedef _Answer = ({int status, String location, String body});

/// Astra's API with the Astra API account - plain HTTPS, no Shibboleth.
class AstraHttpTransport implements AstraTransport {
  AstraHttpTransport({
    required this.account,
    this.base = kAstraBase,
    this.busyRetries = kAstraBusyRetries,
    this.log,
  });

  /// The account to sign in with, or null for none.
  final AstraLogin? Function() account;
  final String base;

  /// Pauses before each retry when Astra is busy (tests use none).
  final List<Duration> busyRetries;

  /// Where sign-ins and failures are written (the debug log).
  final void Function(String message)? log;

  final HttpClient _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 20)
    // Browser-like, as the PowerShell test that worked was: ASP.NET may
    // treat an unknown agent as one without cookies.
    ..userAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)';
  final Map<String, String> _cookies = {};
  bool _signedIn = false;
  Future<void>? _signingIn;

  /// The user name signed in with, for the status line.
  String? signedInAs;

  ({String user, int passwordHash, DateTime at})? _rejected;

  Future<_Answer> _send(String method, String url, {String? json}) async {
    final req = await _client.openUrl(method, Uri.parse(url));
    req.followRedirects = false;
    req.headers.set(HttpHeaders.acceptHeader, 'application/json, */*');
    if (_cookies.isNotEmpty) {
      req.headers.set(
        HttpHeaders.cookieHeader,
        _cookies.entries.map((e) => '${e.key}=${e.value}').join('; '),
      );
    }
    if (json != null) {
      // Plain, without "; charset=utf-8" - as the test that worked sent it.
      req.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      req.add(utf8.encode(json));
    }
    final res = await req.close().timeout(const Duration(seconds: 90));
    // Read the cookies by hand: HttpResponse.cookies throws on the first
    // Set-Cookie it does not like.
    for (final h
        in res.headers[HttpHeaders.setCookieHeader] ?? const <String>[]) {
      final first = h.split(';').first;
      final eq = first.indexOf('=');
      if (eq <= 0) continue;
      final name = first.substring(0, eq).trim();
      final value = first.substring(eq + 1).trim();
      final gone =
          value.isEmpty ||
          RegExp(r'expires=[^;]*19[0-9]{2}', caseSensitive: false).hasMatch(h);
      if (gone) {
        _cookies.remove(name);
      } else {
        _cookies[name] = value;
      }
    }
    final body = await utf8.decoder.bind(res).join();
    return (
      status: res.statusCode,
      location: res.headers.value(HttpHeaders.locationHeader) ?? '',
      body: body,
    );
  }

  static bool _toSignIn(_Answer a) =>
      (a.status >= 300 &&
          a.status < 400 &&
          (a.location.contains('Logon.aspx') ||
              a.location.contains('shibboleth'))) ||
      a.body.contains('samlform');

  Future<void> _signIn() async {
    final login = account();
    if (login == null) {
      throw const AstraSignInNeeded(
        'No Astra API account in this build (secrets.json)',
      );
    }
    final hash = login.password.hashCode;
    final r = _rejected;
    if (r != null &&
        r.user == login.user &&
        r.passwordHash == hash &&
        DateTime.now().difference(r.at) < kAstraRejectedPause) {
      throw AstraSignInNeeded(
        'Astra turned down the API account ${login.user}; not trying the '
        'same password again until ${kAstraRejectedPause.inMinutes} min '
        'have passed',
      );
    }
    _cookies.clear();
    _signedIn = false;
    var a = await _sendPatiently(
      'POST',
      '$base/~api/logon',
      json: jsonEncode({'username': login.user, 'password': login.password}),
    );
    // Follow where the logon sends us while it stays on Astra's host.
    final host = Uri.parse(base).host;
    var at = Uri.parse('$base/~api/logon');
    for (var hop = 0; hop < 5 && a.status >= 300 && a.status < 400; hop++) {
      if (a.location.isEmpty) break;
      final next = at.resolve(a.location);
      if (next.host != host) break; // On to Shibboleth: stop.
      at = next;
      a = await _sendPatiently('GET', next.toString());
    }
    final check = await _sendPatiently('GET', astraSignInCheckUrl(base));
    if (check.status == 200 && check.body.contains('"data"')) {
      _signedIn = true;
      _rejected = null;
      signedInAs = login.user;
      log?.call('Signed in to Astra as ${login.user}');
      return;
    }
    _rejected = (user: login.user, passwordHash: hash, at: DateTime.now());
    signedInAs = null;
    throw AstraSignInNeeded('Astra turned down the API account ${login.user}');
  }

  Future<void> _ensureSignedIn() {
    if (_signedIn) return Future.value();
    // Calls made side by side share one sign-in.
    return _signingIn ??= _signIn().whenComplete(() => _signingIn = null);
  }

  static bool _busyStatus(int s) =>
      s == 429 || s == 500 || s == 502 || s == 503 || s == 504;

  /// [_send], retried while Astra is busy; [AstraBusy] when it stays so.
  Future<_Answer> _sendPatiently(
    String method,
    String url, {
    String? json,
  }) async {
    Object? last;
    for (var i = 0; i <= busyRetries.length; i++) {
      if (i > 0) await Future<void>.delayed(busyRetries[i - 1]);
      try {
        final a = await _send(method, url, json: json);
        if (!_busyStatus(a.status)) return a;
        last = 'HTTP ${a.status}';
      } on TimeoutException {
        last = 'no answer in time';
      } on SocketException catch (e) {
        last = e.message.isEmpty ? 'connection dropped' : e.message;
      } on HttpException catch (e) {
        last = e.message;
      }
    }
    throw AstraBusy('Astra is busy: $last');
  }

  @override
  Future<String> get(String url) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      await _ensureSignedIn();
      final a = await _sendPatiently('GET', url);
      if (_toSignIn(a)) {
        _signedIn = false;
        continue;
      }
      if (a.status == 200 || a.body.trimLeft().startsWith('{')) return a.body;
      throw HttpException('Astra answered HTTP ${a.status}');
    }
    throw const AstraSignInNeeded(
      'Astra keeps asking the API account to sign in',
    );
  }
}
