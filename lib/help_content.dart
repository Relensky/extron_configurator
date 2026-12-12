/// ============================================================================
///  THE HELP BOOK
/// ============================================================================
///  Every feature this app has, written down once, in the app, searchable.
///
///  WHY IT IS DART AND NOT A PDF. There is a guide in `documentation/` and it is
///  a good one, and it is also a file somebody has to find, open in another
///  window and search separately - which on a laptop with a drawing open is a
///  thing that does not get done. Somebody stuck on the Packages pane wants to
///  know what the Packages pane does, now, without leaving it. So the book lives
///  here: no asset to load, no file to ship alongside the exe, no version of it
///  on somebody's desktop that is eighteen months old.
///
///  WHAT A TOPIC IS. One feature, answered. [title] is what somebody would call
///  it, [where] is how to get to it, [body] is what it does and why it works
///  the way it does, and [keywords] are the words somebody would actually type
///  when they do not know what it is called - "RFQ" for quote requests, "RYG"
///  for the refresh plan, "MSRP" for the pricing tier.
///
///  THE SEARCH IS OVER ALL OF IT. Title, section, where, keywords and body - so
///  a search for "PO" finds the purchase order topics whether or not any of
///  their titles say PO, and a search for a phrase somebody half-remembers off
///  a button finds the topic that button belongs to. See [searchHelp].
///
///  KEEPING IT HONEST. A topic naming a control that no longer exists is worse
///  than no topic, so the keys named in [where] are the ones on screen, and
///  help_test.dart holds the shape: every topic has a section, a where and a
///  body, no two share a title, and the sections are the panes this app really
///  has.
/// ============================================================================
library;

/// One feature, answered.
class HelpTopic {
  /// What somebody would call this - the words on the button or the tab.
  final String title;

  /// Which part of the app it belongs to. Topics are grouped by it, and it is
  /// searched, so "campus" finds everything on the campus report.
  final String section;

  /// How to get to it, said as a path through the app: 'Project tab →
  /// Packages'. Never a coordinate on a screen, which changes; always the names
  /// of the things that are pressed.
  final String where;

  /// THE ANSWER IN ONE BREATH, in words somebody who does not build AV
  /// systems already uses.
  ///
  /// ============================================================================
  ///  WHO THE FIRST SENTENCE IS FOR
  /// ============================================================================
  ///  Most of this book is written for the person doing the work, and it is
  ///  dense on purpose: it says why a thing behaves the way it does, because
  ///  that is what stops somebody working around it. That is the right prose
  ///  for a technician and the wrong prose for the department head who has
  ///  been handed the app to look at one number, and for the new starter on
  ///  their second day.
  ///
  ///  So every topic opens with a plain sentence or two: what this is, and why
  ///  anybody would touch it. No jargon that the sentence does not itself
  ///  explain, no model numbers, no reference to another topic. Somebody who
  ///  reads only this should come away able to say what the feature is FOR.
  ///
  ///  The detail is still underneath and still unabridged. This is a way in,
  ///  not a replacement - a summary that quietly replaced the reasoning would
  ///  cost the reader who needs the reasoning.
  final String plain;

  /// What it does, why it works that way, and what it does NOT do. Written as
  /// prose paragraphs separated by blank lines.
  final String body;

  /// What somebody would type when they do not know what it is called.
  final List<String> keywords;

  const HelpTopic({
    required this.title,
    required this.section,
    required this.where,
    required this.plain,
    required this.body,
    this.keywords = const [],
  });

  /// Everything about this topic as one lower-cased haystack.
  ///
  /// CACHED OUTSIDE THE CLASS because the book is `const` - a const object
  /// cannot hold a lazily computed field, and the book being const is worth
  /// more than the tidiness: it is checked at compile time and costs nothing
  /// to hold. The search runs on every character somebody types, so building
  /// fifty joined strings per keystroke is the thing being avoided here.
  String get haystack => _haystacks.putIfAbsent(
    title,
    () => [
      title,
      section,
      where,
      plain,
      body,
      ...keywords,
    ].join(' ').toLowerCase(),
  );
}

/// One entry per topic, filled on first search and kept. Keyed by title, which
/// help_test.dart holds unique.
final Map<String, String> _haystacks = {};

/// Topics matching [query], best first; everything when the query is blank.
///
/// ============================================================================
///  RANKED, NOT FILTERED
/// ============================================================================
///  A word typed into this box turns up in the body of half the book - "price"
///  is in thirty topics - and a flat list of thirty in file order buries the
///  one called "Pricing tier" somewhere in the middle. So a hit in the TITLE
///  outranks a hit in the keywords, which outranks a hit in the section, which
///  outranks a hit anywhere in the prose. What somebody typed is nearly always
///  the name of the thing they want.
///
///  EVERY WORD HAS TO BE SOMEWHERE. Multi-word queries are AND, not OR: "vendor
///  quote" means both, because a search that returned everything about vendors
///  plus everything about quotes has answered a question nobody asked.
///
///  A WHOLE WORD BEATS A FRAGMENT OF ONE. Matching is substring - it has to be,
///  or "vendor" would miss "vendors" and nobody would type the singular twice -
///  and the cost of that is that "rack" is inside "tracks". So a word that
///  lands on a word BOUNDARY scores above one buried mid-word, which is what
///  puts "Rack elevations" above "Phases and tracks" for somebody who typed
///  rack.
List<HelpTopic> searchHelp(String query, {List<HelpTopic>? within}) {
  final topics = within ?? kHelpTopics;
  final words = query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return List.unmodifiable(topics);

  final scored = <({HelpTopic topic, int score})>[];
  for (final topic in topics) {
    var score = 0;
    var all = true;
    for (final word in words) {
      if (!topic.haystack.contains(word)) {
        all = false;
        break;
      }
      final title = topic.title.toLowerCase();
      if (title.contains(word)) {
        score += _wholeWord(title, word) ? 10 : 8;
      } else if (topic.keywords.any((k) => k.toLowerCase().contains(word))) {
        score += 4;
      } else if (topic.section.toLowerCase().contains(word)) {
        score += 2;
      } else {
        score += _wholeWord(topic.haystack, word) ? 2 : 1;
      }
    }
    if (all) scored.add((topic: topic, score: score));
  }

  scored.sort((a, b) {
    final byScore = b.score.compareTo(a.score);
    return byScore != 0
        ? byScore
        : a.topic.title.toLowerCase().compareTo(b.topic.title.toLowerCase());
  });
  return [for (final s in scored) s.topic];
}

/// True when [word] appears in [text] on a word boundary rather than buried
/// inside a longer one - 'rack' in 'rack elevations' but not in 'tracks'.
bool _wholeWord(String text, String word) {
  var from = 0;
  while (true) {
    final at = text.indexOf(word, from);
    if (at < 0) return false;
    // Only the START has to be a boundary. Somebody typing 'vendor' means
    // 'vendors' too, and a rule that demanded both ends would send them back
    // to the box to try the plural - while the start alone is enough to keep
    // 'rack' out of 'tracks', which is the failure this exists for.
    if (at == 0 || !_isWordChar(text.codeUnitAt(at - 1))) return true;
    from = at + 1;
  }
}

bool _isWordChar(int code) =>
    (code >= 48 && code <= 57) || // 0-9
    (code >= 97 && code <= 122) || // a-z
    (code >= 65 && code <= 90); // A-Z

/// The sections, in the order the book presents them — roughly the order
/// somebody meets them: the room first, then the drawings off it, then the
/// money, then the job, then the estate, then the machinery underneath.
List<String> get helpSections {
  final seen = <String>{};
  return [
    for (final t in kHelpTopics)
      if (seen.add(t.section)) t.section,
  ];
}

/// The topics in one section, in book order.
List<HelpTopic> helpSection(String section) => [
  for (final t in kHelpTopics)
    if (t.section == section) t,
];

/// ============================================================================
///  THE BOOK
/// ============================================================================
const List<HelpTopic> kHelpTopics = [
  // ---------------------------------------------------------------------------
  //  START HERE
  // ---------------------------------------------------------------------------
  HelpTopic(
    title: 'What this app is for',
    section: 'Start here',
    where: 'Everywhere',
    plain:
        'It designs the audio-visual system in a room: what equipment goes '
        'in, how it is wired, what it costs, and when it will need '
        'replacing. One room, a whole building, or every building on '
        'campus.',
    keywords: ['overview', 'intro', 'getting started', 'what is this'],
    body:
        'You describe a room once - what is in it, what plugs into what, when '
        'it went in - and the app writes the processor\'s config.json and '
        'draws everything else off the same description.\n\n'
        'From one room you get a control schematic, an AV signal flow, rack '
        'elevations, a floor plan, a cable schedule and a priced estimate. '
        'From a folder of rooms you get a building: a master parts list, '
        'buying packages, purchase orders, a delivery log and a refresh plan. '
        'From a folder of buildings you get an estate.\n\n'
        'Nothing on any of those is typed twice. A model changed on the '
        'drawing changes the quote, the rack, the cable schedule and the '
        'twenty-year plan, because all five are readings of one description '
        'rather than five documents to keep in step.',
  ),
  HelpTopic(
    title: 'Getting back to a file you had open',
    section: 'Start here',
    where: 'Open Recent, beside Open in the title bar - and the start screen',
    plain:
        'The app remembers the last ten rooms, the last ten jobs and the last '
        'ten campuses it opened or saved, so getting back to one is a click '
        'instead of a hunt through folders.',
    keywords: [
      'recent',
      'open recent',
      'history',
      'last opened',
      'reopen',
      'start screen',
    ],
    body:
        'THREE LISTS, NOT ONE. A room, a job and a campus all live as .json '
        'files in the same folders, and one mixed list of thirty is a list '
        'that has to be read rather than glanced at. Each kind keeps its own '
        'ten, headed and in order, so the job somebody was quoting on Friday '
        'and the room they were drawing on Friday are two different short '
        'lists.\n\n'
        'Every open counts, not just the ones that went through the file '
        'dialog: a room reached from the Project tab lands on the list the '
        'same way as one picked by hand.\n\n'
        'SAVING COUNTS TOO, because half the documents here are never opened '
        'at all - a room comes out of the wizard, a job out of New Project, '
        'an estate out of a list assembled by hand. Each of those goes on the '
        'list the first time it is written, and a Save As moves the entry to '
        'the file you are now working from. The one exception is Save All to '
        'a room folder: that walks every room of the job on your behalf, and '
        'nine rooms swept through in one press would push a week of real work '
        'off the list, so the walk is not recorded.\n\n'
        'An entry is a POINTER, never a copy. Choosing one re-reads the file '
        'off disk exactly as Open would - same conversion check, same '
        'drawings beside it - so a room somebody else has edited since comes '
        'up as it stands now.\n\n'
        'A file that has been moved, renamed or archived stays on the list, '
        'drawn struck through; choosing it offers to drop the line rather '
        'than pretending it opened. Clear the list forgets all of them and '
        'touches no file. The lists are kept in app_config.json alongside '
        'every other setting on this machine, so they survive an update.',
  ),
  HelpTopic(
    title: "What's new and the app version",
    section: 'Start here',
    where: "Help - What's new, at the top of the list",
    plain:
        'Which version of the app you are running, and a list of what has '
        'changed in each release.',
    keywords: [
      'version',
      'changelog',
      'release notes',
      'updates',
      'what changed',
    ],
    body:
        'The version number is beside the word Help at the top of this '
        "window. What's new, the first entry in the list, shows every release "
        'newest first, with what each one added or fixed.\n\n'
        'Builds before 0.2.0 all carried version 0.1.0, so those entries are '
        'grouped by date instead.',
  ),
  HelpTopic(
    title: 'Where the app keeps your rules',
    section: 'Start here',
    where: 'App Config tab, and the Schema, Flow Rules and Catalog tabs',
    plain:
        'Prices, labor rates, supplier names and the equipment list live in '
        'shared files rather than inside each job, so everybody works off '
        'the same numbers. Point them at a shared drive once and the team '
        'stays in step.',
    keywords: [
      'json',
      'settings',
      'files',
      'ui_schema',
      'av_flow_rules',
      'av_devices',
      'configuration',
    ],
    body:
        'Almost nothing about YOUR rooms is compiled into the program. It is '
        'in plain JSON files beside it, and every one has an editor in the '
        'app:\n\n'
        'ui_schema.json decides how each config key looks on screen - its '
        'label, its description, whether it is a dropdown or a switch. Edited '
        'on the Schema tab.\n\n'
        'av_flow_rules.json decides how a room turns into a drawing: which '
        'box a config key means, what goes between two ends that do not '
        'match. Edited on the Flow Rules tab.\n\n'
        'av_devices.json is the equipment catalog - connectors, rack units, '
        'power draw, price, life. Edited on the Catalog tab.\n\n'
        'base_costs.json and labor_rates.json are what the estimate falls back '
        'to when no model has been chosen yet. Edited from the Cost tab.\n\n'
        'delivery_locations.json is the docks kit is dropped at and the '
        'rooms gear is held in. Edited from App Config, and offered on every '
        'delivery.\n\n'
        'vendor_list.json is the companies the shop asks to quote. Edited '
        'from App Config, and every new job starts with them on its '
        'Quotes tab.\n\n'
        'If the app does something you do not want, the fix is usually a rule '
        'or a schema entry rather than a new build.',
  ),
  HelpTopic(
    title: 'Pricing tier - list or education',
    section: 'Start here',
    where: 'App Config tab → Pricing',
    plain:
        'Switches every price in the app between the manufacturer list '
        'price and the discounted education price. Pick the one your '
        'institution actually pays and every estimate follows.',
    keywords: ['msrp', 'list price', 'education', 'edu', 'tier', 'discount'],
    body:
        'Every price in this app is published at two tiers: MSRP (list) and '
        'the education / institutional price. The tier you pick here is the '
        'one every estimate, every replacement figure and every report is '
        'quoted at.\n\n'
        'A catalog entry or a base cost card with only one of the two figures '
        'filled in falls back to the other rather than reading as free, and '
        'says it fell back. That is deliberate: a missing price is a gap '
        'somebody has to close, and costing it at nothing hides it.',
  ),

  // ---------------------------------------------------------------------------
  //  THE ROOM
  // ---------------------------------------------------------------------------
  HelpTopic(
    title: 'Estimate-only rooms',
    section: 'The room',
    where: 'New room - "Not yet - estimate only"; Cost tab - Convert to '
        'programmed room',
    plain:
        'A room you are pricing before anyone programs it. Only the tabs '
        'needed to draw and price the room are shown until you convert it.',
    keywords: [
      'estimate only',
      'av only',
      'budget',
      'convert',
      'programmed room',
      'hidden tabs',
    ],
    body:
        'Choose "Not yet - estimate only" when creating a room. The Wizard, '
        'Devices, System and Raw JSON tabs are hidden; the Cost tab, the '
        'schematic, the AV flow, the floor plan, cabling and racks all work '
        'as normal. The building and room number are set at the top of the '
        'Cost tab.\n\n'
        'When the room is ready to be programmed, press Convert to programmed '
        'room on the Cost tab. The hidden tabs come back and the Wizard '
        'opens. If the drawing has devices with no control block yet, you '
        'can build them from the drawing in the same step.\n\n'
        'An estimate starts empty. The template\'s devices are left out and '
        'nothing is drawn automatically - no PC, document camera or receivers '
        '- so every item is one you picked. Recreate from config on the AV '
        'flow still draws from the config if you ask it to.\n\n'
        'Rooms saved as "AV only" by earlier versions open as estimates.',
  ),
  HelpTopic(
    title: 'Building a room from a preset',
    section: 'The room',
    where: 'Wizard tab',
    plain:
        'Most rooms are the same handful of designs over and over. Pick the '
        'type of room you are building and the app fills in the usual '
        'equipment, wiring and labelling, ready for you to adjust.',
    keywords: ['new room', 'preset', 'template', 'start', 'wizard'],
    body:
        'The wizard walks the settings a room actually needs, in the order '
        'somebody thinks about them, and writes the config.json at the end. '
        'Presets are whole starting points - an active learning room, a '
        'standard classroom - that you then edit rather than build from '
        'nothing.\n\n'
        'Everything the wizard writes is editable afterwards on the ordinary '
        'tabs. It is a faster start, never a separate kind of room.',
  ),
  HelpTopic(
    title: 'Opening and converting an older config',
    section: 'The room',
    where: 'Open, from the title bar',
    plain:
        'Opens a room file made by an older version of the app and brings '
        'it up to date. Nothing is thrown away, and you see what changed '
        'before you keep it.',
    keywords: ['load', 'legacy', 'key map', 'migrate', 'convert', 'old file'],
    body:
        'A config written against an older key set is translated on load using '
        'key_map.json, and what was translated is shown rather than done '
        'quietly - the Conversion preview lists every key that changed name so '
        'you can see what the app did before saving over anything.\n\n'
        'Keys the app does not recognize are KEPT, not dropped. A room can '
        'carry settings this app has never heard of and still round-trip '
        'through it unharmed.',
  ),
  HelpTopic(
    title: 'Devices in a room, and their drivers',
    section: 'The room',
    where: 'Devices tab',
    plain:
        'Every piece of equipment in the room, and the small piece of '
        'software the control system needs in order to talk to it. '
        'Equipment with no driver is flagged, because it will not work '
        'until somebody supplies one.',
    keywords: ['driver', 'module', 'python', 'control', 'model'],
    body:
        'Each device in the room has a model and, where something drives it, a '
        'python module. Where the two disagree - a model swapped without the '
        'driver following it - the app says so rather than writing a config '
        'that will not commission.\n\n'
        'Some equipment is never driven by anything: a USB capture stick, a '
        'passive splitter, a wall plate. Those are marked on the CATALOG entry '
        'rather than on each room, so the control-gap report stops nagging '
        'about a thing that can never be fixed.',
  ),
  HelpTopic(
    title: 'Converting an Extron driver to a python module, and back',
    section: 'The room',
    where: 'Devices tab → Convert driver... (beside Pick .py File); Windows '
        'and Mac',
    plain:
        'Turns an Extron driver file (.pkp) into a python module this app '
        'can use, with its manual as a PDF, or makes a new driver from a '
        '.pkp with your edited copy of its own script.',
    keywords: [
      'pkp', 'convert', 'driver', 'global configurator', 'gc', 'controlscript',
      'module', 'comm sheet', 'command sheet', 'pdf', 'qualifier',
    ],
    body:
        'Needs Python 3.9 or later on the computer (python.org; on Windows '
        'tick "Add python.exe to PATH").\n\n'
        '.PKP TO PYTHON MODULE: pick the .pkp. The module goes to the Python '
        'Modules folder, and its command sheet PDF goes to the Documentation '
        'folder under the module\'s name, so the Module manual button opens '
        'it. The sheet is laid out like the ones Extron ships with its '
        'modules: the connection classes with examples, then each Set and '
        'status command with its values, qualifier keys and qualifier '
        'values, and an example call. The comm sheet the driver carries, with '
        'its wiring and notes, is saved beside it as '
        '<module>_comm_sheet.pdf. Either folder can be changed first. Use for '
        'this device then puts the new module on the device. The log lists '
        'what the conversion could not carry over; read it before the module '
        'goes on a processor.\n\n'
        'DRIVER SCRIPT TO .PKP: a .pkp runs Global Configurator\'s own kind '
        'of script (a BaseDriver class for each model), not a ControlScript '
        'module, so a module cannot go back in. Pick the original .pkp, then '
        'Save its script to edit... saves that script; edit it, and pick it '
        'as the edited driver script. The new driver is a copy of the '
        'original with your script in it; the original is not changed. It '
        'gets a driver number not used in its folder or in Global '
        'Configurator\'s library (for example extr_17_90001_v1_0_0.pkp), '
        'every model name ends with the word you give (Custom unless you '
        'change it) and is set to version 1.0, so it never replaces or is '
        'mistaken for an installed driver. Each build takes the next number. '
        'It goes beside the original, or in Documents when the original is '
        'in the driver library; Change... picks another folder. The result '
        'is checked, and its manual PDF is saved beside it. To try it, close '
        'Global Configurator, back up DataFile.dat and DriverLookup.dat in '
        'its driver library, copy the driver in, and start it again.\n\n'
        'Nothing is replaced without asking, and a copy of each replaced file '
        'is kept in driver_backups in the app\'s own folder.',
  ),
  HelpTopic(
    title: 'Manuals, and finding the missing ones',
    section: 'The room',
    where: 'Devices tab → Manuals (beside the device tabs); one device: '
        'Devices tab → Device manuals',
    plain:
        'Two kinds of manual. Device manuals are the equipment maker\'s own '
        'guides. Module manuals explain the control driver for that equipment. '
        'The Manuals window lists both and shows which ones are missing.',
    keywords: [
      'manual', 'manuals', 'missing manual', 'user guide', 'setup guide',
      'pdf', 'documentation', 'module manual', 'driver manual', 'spec',
    ],
    body:
        'DEVICE MANUALS come from the Manuals catalog that the CTS Dashboard '
        'also reads. App Config → Manuals Folder says where it is: blank means '
        'the dashboard share, or press "Use the git folder" to read a clone '
        'of the Manuals repo instead. A model is matched however it is spelled '
        '(TR311, AVer TR311 and AVER - TR311 are the same camera).\n\n'
        'MODULE MANUALS are the PDF for each python driver: <module name>.pdf '
        'in App Config → Documentation Path. The Module manual button on a '
        'device opens it.\n\n'
        'THE MANUALS WINDOW has three tabs. This room lists every device in '
        'the open config with its manuals. Device manuals lists every model '
        'the drivers support and says which have no manual in the catalog. '
        'Module manuals lists every python driver and the file name its '
        'missing manual should be saved under. "Missing only" hides the ones '
        'that are fine; "Copy missing list" puts the gaps on the clipboard as '
        'a table that pastes into Excel.\n\n'
        'To fill a device manual, add it to the Manuals catalog and publish it '
        'to the share (see the Manuals repo README), then press refresh in the '
        'Manuals window. To fill a module manual, save the PDF under the name '
        'shown into the Documentation Path.',
  ),
  HelpTopic(
    title: 'How long the room takes to come up',
    section: 'The room',
    where: 'Devices tab (per projector, display and camera), System '
        'Settings (the whole room), and Edit module default settings (every '
        'room that picks a model)',
    plain:
        'How many seconds a screen or a camera needs before it is usable, '
        'and how long the startup and shutdown animation on the panel runs. '
        'Set them where the equipment in the room is slower or faster than '
        'its driver claims.',
    keywords: [
      'warm up',
      'warm_up_time',
      'cool down',
      'cool_down_time',
      'startup_time',
      'shutdown_time',
      'startup time',
      'shutdown time',
      'loading bar',
      'animation',
      'lamp',
      'timer',
      'seconds',
    ],
    body:
        'Every driver carries the manufacturer\'s figure for how long its '
        'kind of device takes to warm up and cool down. That is a number for a '
        'FAMILY of products, not a measurement of the one hanging in this room: a '
        'lamp projector at the end of its life is slower than the datasheet, a '
        'laser panel is usually faster, and correcting either used to mean editing '
        'a driver that the next module refresh writes over.\n\n'
        'So each projector, display and camera can name its own. The processor '
        'asks the room first, the driver second, and falls back to a built-in '
        'figure only when neither says anything - so a room nobody has touched '
        'behaves exactly as it did before.\n\n'
        'LEAVE THEM BLANK unless the room needs correcting. Blank means ask the '
        'driver; zero is a real answer meaning no wait at all, so clear the field '
        'with the trash button rather than typing 0.\n\n'
        'WHEN A WHOLE LINE IS WRONG, not one unit, the correction can go in the '
        'driver\'s own defaults instead - Edit module default settings offers '
        'warm_up_time and cool_down_time on a projector, display or camera '
        'driver, and every room that picks one of its models is written the '
        'number. The editor shows the driver\'s own WarmUpTime and CoolDownTime '
        'beside them, which is the figure you would be overriding. Leave them '
        'out where that figure is right: a default that only repeats it pins '
        'every room to today\'s number, and they stop following the driver when '
        'it is corrected.\n\n'
        'THE WHOLE ROOM has a pair of its own on System Settings - how long the '
        'loading bar runs at startup and at shutdown. Left blank the processor '
        'works it out from the room\'s PROJECTORS, floored at five seconds and '
        'capped at ten for startup and twenty for shutdown. That cap is the reason '
        'to set one: a room whose projector genuinely takes twenty-five seconds '
        'was being held to ten, dropping the user onto a live panel in front of a '
        'screen that had not lit yet. A number here answers outright, cap and '
        'all.\n\n'
        'None of this is the power SCHEDULE. The times the room brings itself up '
        'in the morning and shuts itself down at night are written by the '
        'processor as the schedule shifts, and are shown on the same page for '
        'reference only.',
  ),
  HelpTopic(
    title: 'Which camera pages a camera gets, and how fast it moves',
    section: 'The room',
    where: 'Devices tab (per camera) and Edit module default settings (every '
        'room that picks a model)',
    plain:
        'The touch panel has one set of camera pages for a tracking camera and '
        'another for a plain pan-tilt-zoom camera. These settings choose which '
        'set each camera uses, and how fast it moves at each step of its speed '
        'button.',
    keywords: [
      'camera_pages',
      'camera pages',
      'presenter',
      'audience',
      'tracking',
      'ptz',
      'ptz_speeds',
      'ptz_default_speed',
      'pan',
      'tilt',
      'speed',
      'ptzoptics',
    ],
    body:
        'THE PAGES. The panel carries two complete sets of camera pages. The '
        'presenter set is built around a tracking camera - auto and manual '
        'tracking, tracking size, switch presenter. The audience set is a plain '
        'PTZ page with focus, PIP and the Cam570 tracking modes. camera_pages '
        'says which set controls a camera, presenter or audience, whichever slot '
        'it is in. A PTZOptics on CAMERADEVICE_1 belongs on the audience pages: '
        'the presenter pages would be a page of tracking buttons it cannot '
        'answer. Only the control pages move - the slot keeps its own nav '
        'button, power button, power prompts and connection label.\n\n'
        'There is one set of each, so two cameras cannot share one. If both ask '
        'for the same set the one that asked explicitly in the room keeps it, '
        'the other is given the remaining set, and the processor logs an '
        'error.\n\n'
        'THE SPEED. ptz_speeds is seven pan/tilt speeds, slowest to fastest, '
        'one per step of the speed button (1x to 7x), written as numbers '
        'separated by commas - 3,5,7,9,11,13,15. The range belongs to the '
        'camera: a CAM570 accepts 0-15, a TR311 1-24, a PTZOptics 24 across but '
        'only 20 up and down. The same number is sent for pan and tilt, so the '
        'fastest one has to fit inside both or the driver refuses it. '
        'ptz_default_speed is the step (1-7) the button starts on and goes back '
        'to when the camera is reset.\n\n'
        'WHERE THE ANSWER COMES FROM. All three are in each camera driver\'s '
        'own defaults, so picking a model writes them into the room - set them '
        'there, in Edit module default settings, when a whole line of cameras '
        'is wrong. Change them on the Devices tab for one room. Left blank the '
        'processor asks the driver, and a driver with nothing to say falls back '
        'to the old behavior: camera 1 on the presenter pages and camera 2 on '
        'the audience pages, each with that page\'s speed scale (presenter '
        'starting at 3x, audience at 7x). A value the processor cannot read is '
        'logged and ignored rather than stopping the room.',
  ),
  HelpTopic(
    title: 'A driver that lists no models',
    section: 'The room',
    where: 'Devices tab, beside the module box, and App Config → Python '
        'Modules Path',
    plain:
        'A driver file can carry a short description of itself: which '
        'products it drives, and how they are reached. Without one it still '
        'loads, but none of its equipment appears in the Model list - so it '
        'looks like the app has never heard of the product.',
    keywords: [
      'device_info',
      'driver',
      'module',
      'python',
      'models missing',
      'model dropdown empty',
      'connection defaults',
      'annotate',
    ],
    body:
        'At the top of each python driver is a short block naming the models '
        'it drives, the kind of equipment they are, and how the box is '
        'reached - the port, the protocol, the poll, the panel object names. '
        'That block is where the Model list comes from, what picking a model '
        'fills a device in with, and what "check module defaults" measures a '
        'room against.\n\n'
        'A driver without one is SILENT RATHER THAN BROKEN: it loads, it '
        'answers, and its products simply never appear anywhere - which looks '
        'exactly like the app not supporting them. The editor lists every '
        'driver the app has read and marks the ones with no block.\n\n'
        'THE FOLDER THOSE DRIVERS COME FROM is named at the top of the '
        'editor and can be changed there - it is the same Python Modules '
        'Path App Config carries, so the whole app follows it. A short '
        'list, or a driver that is not in it at all, is usually the app '
        'reading the wrong folder rather than a driver with no block.\n\n'
        'READ THE FILE fills the form in from what the driver actually says '
        'about itself: the models out of its own model list, and the baud '
        'rate, protocol and connection styles out of the wrapper classes at '
        'the bottom of it. Anything already typed in is left alone.\n\n'
        'ONE THING A DRIVER CAN NEVER SAY IS ITS NETWORK PORT. Every driver '
        'is TOLD which port to use rather than declaring one, so the port is '
        'left blank and has to come off the manufacturer\'s communication '
        'sheet. The rest of the blanks are site facts - an address, a COM '
        'port, a password - and are deliberately left for the room.\n\n'
        'The exact python is shown before anything is written, only that one '
        'block in the file is touched, and the whole folder is read again '
        'afterwards so the Model list is looking at the file as it is now.',
  ),
  HelpTopic(
    title: 'Building the control side from the drawing',
    section: 'The room',
    where: 'Cost tab, the System tab placeholder, and the missing-modules '
        'banner',
    plain:
        'A room is usually drawn and priced long before anybody sets up the '
        'control system, which used to mean typing every piece of equipment '
        'in a second time. This does it off the drawing instead, in one '
        'press.',
    keywords: [
      'control side',
      'build control',
      'control blocks',
      'prefill',
      'missing modules',
      'second time',
      'retype',
    ],
    body:
        'Somebody walks the space, lists the gear, draws a rack and puts a '
        'number on it. That leaves a full diagram and a priced estimate and '
        'no control setup at all - so building the control side has meant '
        'entering every device again by hand.\n\n'
        'This creates one control block per device on the drawing, in the '
        'right family, with the same defaults the Setup Wizard writes, and '
        'named in order per family - "Projector 1", "Projector 2" - rather '
        'than from whatever was typed on the canvas. The box on the drawing '
        'and the block become one device, and the cables come with it.\n\n'
        'EVERYTHING IS SHOWN BEFORE ANYTHING IS WRITTEN, with two things '
        'called out: equipment no driver claims, which is created with the '
        'driver left blank rather than guessed, so it stays on every '
        'missing-driver list until somebody answers it; and equipment that '
        'fits no device family, which usually means a speaker or a wall plate '
        'that never had a control block - though a projector on that list '
        'means its catalog category is what needs fixing.\n\n'
        'Nothing is destructive. Blocks that already exist are left alone, '
        'and the counts per family are raised rather than reset.',
  ),
  HelpTopic(
    title: 'Pushing a config to the processor',
    section: 'The room',
    where: 'Title bar → Send',
    plain:
        'Sends the finished settings over the network to the control '
        'processor in the room. This is the step that makes the design '
        'real.',
    keywords: ['sftp', 'upload', 'deploy', 'processor', 'push', 'send'],
    body:
        'The finished config.json goes to the processor over SFTP. The app '
        'writes the file it has just shown you - there is no separate export '
        'step and no second copy that can drift from what is on screen.',
  ),
  HelpTopic(
    title: 'Building rooms for deployment',
    section: 'The room',
    where: 'File menu → Build for Deployment',
    plain:
        'Builds the whole control program for one or more rooms from the '
        'ControlScript template, checks the Python in it, and puts each room '
        'that passes in a folder ready to send out.',
    keywords: [
      'build', 'deploy', 'distribution', 'dist', 'local_build', 'template',
      'platform check', 'python',
    ],
    body:
        'Runs the template\'s own local_build.py, so it is the same build as '
        'one from a terminal: base assets, the room\'s layout and files, '
        'only the device drivers the room uses (switch that off to copy '
        'every driver), and the check of every Python file against the '
        'room\'s processor, Pro or Pro xi. The template folder is found from '
        'the open room, or picked once.\n\n'
        'Each room builds into the template\'s dist folder. Rooms that pass '
        'are copied to the distribution folder when one is set. A room that '
        'fails its check is not copied out; the output says why. The build '
        'uses what is saved, so save the open room first.',
  ),

  // ---------------------------------------------------------------------------
  //  THE DRAWINGS
  // ---------------------------------------------------------------------------
  HelpTopic(
    title: 'Control schematic',
    section: 'The drawings',
    where: 'Schematic tab',
    plain:
        'A picture of what controls what: which processor talks to which '
        'piece of equipment, and over what sort of connection. It is the '
        'drawing you hand to whoever has to fix the room later.',
    keywords: ['control', 'diagram', 'processor', 'topology'],
    body:
        'What talks to the processor and how - IP, serial, relay, IR. Drawn '
        'from the config rather than laid out by hand, so a device added on '
        'the Devices tab appears here without anybody redrawing anything.\n\n'
        '"Recreate from config" rebuilds the whole picture from the room as it '
        'stands now, which is what to reach for after a big edit.\n\n'
        'The schematic is drawn around the processor, so it waits until the '
        'room has one: a control processor drawn on the AV flow, one quoted on '
        'the Cost tab, or a deployment processor chosen on the File menu. Until '
        'then the tab offers to add a processor from the catalog.',
  ),
  HelpTopic(
    title: 'AV signal flow',
    section: 'The drawings',
    where: 'AV Flow tab',
    plain:
        'A diagram of how picture and sound travel through the room, from '
        'the laptop or camera to the screens and speakers. Drag the boxes '
        'around and draw the connections between them.',
    keywords: ['signal', 'flow', 'hdmi', 'switcher', 'routing', 'diagram'],
    body:
        'What plugs into what, drawn from the switcher input and output '
        'numbers already typed on the config. Where two ends do not match - a '
        'display on the far side of a building, a USB device on the wrong side '
        'of a switcher - the flow rules decide what goes between them, and the '
        'routing report says what it chose and why.\n\n'
        'Rooms with no switcher, and rooms with a USB switcher hanging off the '
        'main one, are both drawn correctly; they are the two shapes the rules '
        'spend most of their effort on.\n\n'
        'The drawing can be edited by hand where the rules get it wrong, and '
        'what you moved survives a redraw.',
  ),
  HelpTopic(
    title: 'Rack elevations',
    section: 'The drawings',
    where: 'Racks tab',
    plain:
        'A front-on drawing of the equipment rack showing what sits on '
        'which shelf. It also warns you when things will not fit or will '
        'run too hot.',
    keywords: ['rack', 'ru', 'elevation', 'shelf', 'blank', 'vent'],
    body:
        'Every racked box on its rails, at the height the catalog says it is. '
        'Boxes can be dragged between rails and between racks.\n\n'
        'A catalog entry can also declare CLEARANCE - rails it wants kept '
        'empty above or below, for an amplifier that vents upwards or a shelf '
        'whose lid opens. The rack shades those rails and still lets you drop '
        'something there: the person in front of the frame knows things the '
        'catalog does not, and a tool that refuses a placement is a tool people '
        'stop recording placements in.',
  ),
  HelpTopic(
    title: 'Wall elevations',
    section: 'The drawings',
    where: 'Walls tab',
    plain:
        'A wall straight on, drawn to scale, for working out where a display, '
        'its mount and everything around it go, and whether anything clashes.',
    keywords: [
      'wall', 'elevation', 'mount', 'display', 'vesa', 'clash', 'tv',
      'protrude', 'ada', 'outlet', 'section', 'q pro',
    ],
    body:
        'Add a wall (its length and ceiling can come from the floor plan), '
        'then Add item. Drag things to move them, or pick one and type its '
        'place and size on the right: a bare number is inches, and 3\' 6" '
        'works too. Arrow keys nudge; Shift nudges 6".\n\n'
        'A display sets its VESA pattern and where the holes are: the left '
        'holes in from its left edge and the low holes up from its bottom, '
        'the way a dimensional drawing gives them. It picks the mount it '
        'hangs on, and the mount\'s size, VESA range, tilt and load can be '
        'set from the display\'s panel. The mount sits on the display\'s '
        'VESA holes and stands it off the wall by its own depth. A mount\'s '
        'panel picks the display it holds, or drag a mount onto a display. '
        'Its arm width and how far apart the arms go are checked against '
        'the display\'s holes.\n\n'
        'Add item, From the catalog puts on any product whose Wall mounting '
        'section is filled in on the Catalog tab: its size, VESA and hole '
        'location for a display, its plate and arms for a mount. '
        'The section beside the wall shows how far everything sticks out.\n\n'
        'The check lists: two things in the same place at the same depth; a '
        'mount whose VESA, arms, weight or tilt the display is past; anything '
        'over a door, a fire alarm or a thermostat; a switch hidden behind '
        'something; anything that sticks out more than 4" with its bottom '
        'between 27" and 80" and nothing under it a cane would find; touch '
        'areas above 48"; and a display with no power or data box behind it.\n\n'
        'Accessibility findings (ADA and California CBC 11B) are listed in '
        'their own box with a recommendation. For something sticking out '
        'too far, Add cane rail puts a rail under it with its bottom at 27" '
        'or lower, reaching to within 4" of its face.',
  ),
  HelpTopic(
    title: 'Floor plan',
    section: 'The drawings',
    where: 'Floor Plan tab',
    plain:
        'Marks where things physically are in the room: screens, speakers, '
        'wall plates, the rack. Drop them onto the architect drawing, or '
        'onto a blank sheet if there is not one yet.',
    keywords: [
      'plan', 'layout', 'location', 'room drawing', 'annotate',
      'readable', 'viewing distance', 'content type', 'paste', 'ctrl+v',
      'screenshot',
    ],
    body:
        'A picture of the room with the equipment placed on it. Import the '
        'drawing from a file, or copy it (a screenshot, or Copy image in a '
        'browser or PDF viewer) and press Ctrl+V on the tab.\n\n'
        'Right-click a device, location or callout for its details. To take '
        'one off, click it and press Delete.\n\n'
        'Place a device lists everything in the room: what the estimate '
        'buys, what it leaves off, and the Devices tab\'s devices, so a room '
        'with no estimate can be laid out too. Opening the tab draws the AV '
        'Flow from the Devices tab if nothing is drawn yet.\n\n'
        'Locations '
        'defined here are what the cable schedule measures between and what '
        'the lifecycle report names a position by, so a box placed on the plan '
        'stops being "Display 2" and starts being "Display 2, north wall".\n\n'
        'Readable from on a selected screen or display checks a seat: click '
        'it on the plan or type a distance. It needs the sheet\'s scale, and '
        'starts setting one if there is none. '
        'How far an image reads depends on what is on it, the same content '
        'types as the CTS dashboard: video and photos to 8 image heights, '
        'slides and large text 6, documents and web pages 5, spreadsheets '
        'and CAD 4, all within 60° either side of straight on. The plan '
        'shades where the content picked reads, marks where each other '
        'type stops, and says which types a seat reads. Out to 8 image '
        'heights an image can be watched but not read.',
  ),
  HelpTopic(
    title: 'Cabling and the cable schedule',
    section: 'The drawings',
    where: 'Cabling tab',
    plain:
        'Every cable the room needs, how long it is, and where each end '
        'goes. It comes out as a list an installer can pull and label from.',
    keywords: ['cable', 'schedule', 'run', 'length', 'pull', 'conduit'],
    body:
        'Every run on the AV flow, with the type it carries and the length it '
        'needs, worked out from the locations on the floor plan. Runs can be '
        'routed by hand where the straight line is wrong.\n\n'
        'The schedule prices itself off the catalog: a made-up lead of the '
        'right length where the catalog has one, and bulk cable where it does '
        'not. Cable colors are yours to set and travel with the drawing.',
  ),

  // ---------------------------------------------------------------------------
  //  THE MONEY
  // ---------------------------------------------------------------------------
  HelpTopic(
    title: 'The cost estimate',
    section: 'The money',
    where: 'Cost tab',
    plain:
        'What one room comes to: equipment, labor, fees and tax. Change a '
        'price or a quantity and the total follows.',
    keywords: ['estimate', 'quote', 'price', 'money', 'total', 'bid'],
    body:
        'What this room costs, built from the boxes on the drawing, the cable '
        'schedule and the labor rates.\n\n'
        'Every line says where its price came from: the catalog\'s figure for '
        'that model, a base cost card figure for its category, or a price '
        'typed on the line itself. A price the app had to guess at is marked '
        'as an estimate rather than mixed in with the ones that are real - a '
        'typical price presented as a quote is how a budget goes wrong '
        'quietly.',
  ),
  HelpTopic(
    title: 'Scope of work and estimate notes',
    section: 'The money',
    where: 'Cost tab - Scope of Work, under the heading; Estimate Notes, under '
        'the totals',
    plain:
        'Two free-text boxes on the estimate: what the job covers, and the '
        'assumptions, exclusions and terms that go with the price.',
    keywords: ['scope', 'scope of work', 'notes', 'terms', 'exclusions'],
    body:
        'Both are saved with the room, and both print on the PDF estimate - '
        'the scope of work near the top, the notes after the totals. A box '
        'left empty is left off the PDF and the screenshot.\n\n'
        'Typing in either one is a single undo step per run of keystrokes, '
        'like the other boxes on the Cost tab.\n\n'
        'A NEW ESTIMATE STARTS WITH THE STANDARD QUALIFICATIONS in the notes - '
        'that equipment costs are preliminary and may vary with final product '
        'selection, availability, shipping and tax; what the miscellaneous '
        'materials allowance covers; and that work beyond the scope described '
        'may cost more. Edit or delete them like any other text. They are put '
        'in only when the box is empty, so they never write over notes '
        'somebody typed.',
  ),
  HelpTopic(
    title: 'The estimate PDF',
    section: 'The money',
    where: 'Cost tab - Export - PDF estimate; Your profile - Estimate PDF',
    plain:
        'A finished estimate to send out: your logo, who prepared it, the '
        'scope of work, every priced line, the totals and your notes.',
    keywords: [
      'pdf', 'export', 'logo', 'prepared by', 'quote', 'print', 'accent',
      'color',
    ],
    body:
        'The logo and the name under "Prepared by" are set once in your profile '
        'under Estimate PDF, with an optional contact line such as an email '
        'address. The logo can be a PNG or a JPEG and prints in the top right '
        'corner of the first page, or the top left if you pick Left under Logo '
        'corner - the Estimate title and room name move to the other side. '
        'The accent color for the headings, rules and total band can be one '
        'of the swatches or anything off the color wheel.\n\n'
        'The PDF lists equipment, rack hardware, cabling, labor and other '
        'items with their quantities and amounts, then the subtotal, fees, '
        'tax and total. Lines furnished by somebody else say so instead of '
        'showing an amount, and a line with no price yet shows TBD. Where the '
        'prices came from is not printed - that is working information, not '
        'part of the quote.\n\n'
        'If the room is on the open project, the project name is printed too.\n\n'
        'Every page is footed with "Estimate for" and the room - the building '
        'and room number - so a page read on its own says which room it '
        'belongs to. Who prepared it is printed on the first page, beside the '
        'date.',
  ),
  HelpTopic(
    title: 'Adding equipment from the catalog',
    section: 'The money',
    where: 'Cost tab - Equipment - Add from catalog',
    plain:
        'Pick a product for the estimate and choose where it goes: onto the '
        'drawing and the room setup, onto the drawing only, or just onto the '
        'price.',
    keywords: [
      'add equipment',
      'av flow only',
      'not in config',
      'estimate only',
      'placement',
    ],
    body:
        'AV flow and room config draws the device on the AV flow and, if it is '
        'something the processor drives, adds its control block. In an '
        'estimate-only room the block waits until the room is converted.\n\n'
        'AV flow only draws the device and marks it as never part of the room '
        'config - a network switch, an owner-furnished display, a passive '
        'splitter. It is still cabled, racked and priced, and it is never '
        'flagged as missing from the config.\n\n'
        'Estimate only puts a priced line on the estimate without drawing it. '
        'A product the processor cannot drive starts on this choice.',
  ),
  HelpTopic(
    title: 'Base costs - the category rate card',
    section: 'The money',
    where: 'Cost tab → Base costs',
    plain:
        'A typical price for each kind of equipment, used when a room has, '
        'say, a projector on the drawing but nobody has chosen which '
        'projector yet. It means an early budget still has a real number in '
        'it.',
    keywords: [
      'base cost',
      'rate card',
      'typical price',
      'category price',
      'fallback',
      'budget',
    ],
    body:
        'One typical unit price per kind of device, at both tiers. What the '
        'estimate falls back to when a room has a switcher on the diagram but '
        'no model chosen yet, and what the refresh plan budgets a position at '
        'when the catalog has no price for its model.\n\n'
        'A card can also record WHICH product its figure was benchmarked on '
        'and when - see "Current models", on the campus, on a job\'s Lifecycle '
        'pane and in any room, which is where that gets set. A figure with a model and a date behind it is one a '
        'finance office can argue with; one without is a number.\n\n'
        '0 means "not set" and is reported as an unpriced line rather than '
        'costed at nothing.',
  ),
  HelpTopic(
    title: 'Labor rates',
    section: 'The money',
    where: 'Cost tab → Labor rates',
    plain:
        'What an hour of each trade costs, set once and used by every job. '
        'Change a rate here and every estimate in the app follows.',
    keywords: ['labor', 'labor', 'hours', 'rate', 'install', 'engineer'],
    body:
        'What an hour of each role costs, and how many hours the estimate '
        'assumes per kind of work. A role nobody has priced reports as '
        'unfilled rather than as free.',
  ),
  HelpTopic(
    title: 'Project labor',
    section: 'The money',
    where: 'Projects → Labor',
    plain:
        'Every room on the job with its labor cost, hours and the labor rates '
        'it is costed from, plus totals by job type and by who provides it.',
    keywords: ['labor', 'crew', 'hours', 'rate', 'department', 'contractor'],
    body:
        'Press the Labor figure at the top of a project, or the Labor tab. '
        'Each room opens to its crew lines. Below the rooms, the same hours '
        'are added up by job type (department / contractor) and by who '
        'provides them: paid by the job, our staff in kind, or another '
        'department. The workbook and the Google Sheet carry the same '
        'breakdown on their Labor tab. Crews are edited on each room\'s Cost '
        'tab.',
  ),
  HelpTopic(
    title: 'Labor charges',
    section: 'The money',
    where: 'Cost tab → tag button → Charge to labor',
    plain:
        'Charge a line - lumber, parts for a contractor - to one of the room '
        'crews, and choose whether those charges count in the total.',
    keywords: ['labor', 'charge', 'fee', 'lumber', 'contractor', 'department'],
    body:
        'Open the tag button on a line and pick a crew under Charge to labor. '
        'The line moves to the Labor charges section with the crew it goes '
        'with. The switch on that section counts the charges in the room '
        'total or leaves them out; on a project, the With labor charges chip '
        'does the same for every room. The project Labor tab adds the charges '
        'to each crew by job type and by who provides it.',
  ),
  HelpTopic(
    title: 'Buildings and departments',
    section: 'The money',
    where: 'Projects → Buildings drop-down; Priorities and funding',
    plain:
        'See every building on a job with its total, show only some of them, '
        'and give each room a department to see how the budget splits.',
    keywords: ['building', 'department', 'filter', 'breakdown', 'budget'],
    body:
        'The arrow beside the Buildings field lists every building on the '
        'job with its rooms and total. Untick one to leave it off the project '
        'page; every building is shown again when the project is reopened. '
        'Exports always cover the whole job. On Priorities and funding, type a '
        'Department for each room; the tables under the budget split the '
        'money by building and by department.',
  ),
  HelpTopic(
    title: 'Spares',
    section: 'The money',
    where: 'Cost tab → Spares',
    plain:
        'Extra units bought alongside the job, so a failure in two years '
        'does not mean the room waits weeks for a replacement. They are '
        'priced separately so the spend is visible rather than buried.',
    keywords: ['spare', 'attic stock', 'extra', 'shelf'],
    body:
        'Parts bought for the shelf rather than for a position on the drawing. '
        'They keep their place on the quote and on the master parts list, and '
        'they are counted separately everywhere it matters - a spare is not a '
        'room that has been done.',
  ),
  HelpTopic(
    title: 'Swapping a unit for another',
    section: 'The money',
    where: 'Cost tab → the swap control on a line',
    plain:
        'Quote a different product on a line without redrawing the room. '
        'For the like-for-like substitution you make when the first choice '
        'is unavailable or too expensive.',
    keywords: ['swap', 'substitute', 'change model', 'alternative'],
    body:
        'Quote a different part on a line without redrawing the room. The swap '
        'is recorded, so what was originally specified and what was actually '
        'quoted are both still readable later.\n\n'
        'To change a product everywhere on a whole job at once, use the '
        'project-level swap on the Project tab instead.',
  ),

  // ---------------------------------------------------------------------------
  //  THE JOB
  // ---------------------------------------------------------------------------
  HelpTopic(
    title: 'Spec sheets',
    section: 'The money',
    where: 'Catalog tab → the shared-folder icon beside the catalog path, and '
        'the Spec sheet line on each device',
    plain:
        'Each catalog device can have its spec sheet attached, kept in one '
        'shared folder so everybody opens the same sheet.',
    keywords: ['spec sheet', 'datasheet', 'data sheet', 'pdf', 'cut sheet',
      'specification', 'shared folder'],
    body:
        'Set the Spec Sheet Folder once (Catalog tab or App Config) to a '
        'shared folder. Attach on a device copies the file into it as '
        '<maker>/<model>.pdf and stores the name RELATIVE to the folder, so '
        'the catalog works whether the share is S:\\ on one desk or '
        '\\\\server\\av on the next.\n\n'
        'A file already in the folder under that naming is found without '
        'attaching it. A web address works too. PDFs open in the app\'s own '
        'viewer.',
  ),
  HelpTopic(
    title: 'What a project is',
    section: 'The job',
    where: 'Project tab',
    plain:
        'A job: one building, its rooms, its budget, and everything that '
        'has to be bought and delivered for it. Rooms are linked in rather '
        'than copied, so editing a room updates the job as well.',
    keywords: ['project', 'building', 'job', 'rollup'],
    body:
        'A building, quoted as one job: a list of rooms, everything they need '
        'merged into one parts list, and the packages, quotes, orders, '
        'deliveries, '
        'dates and refresh plan that go with it.\n\n'
        'The panes across the top are readings of the same job. Whichever one '
        'is open, the figure in the header is what the building costs.',
  ),
  HelpTopic(
    title: 'Rooms on a job',
    section: 'The job',
    where: 'Project tab → Rooms',
    plain:
        'Which rooms are on this job and what each one costs. Rooms nobody '
        'has designed yet can still be listed with a name, a date and a '
        'rough figure, so the budget covers the whole building rather than '
        'the part of it somebody has drawn.',
    keywords: ['rooms', 'add room', 'alternate', 'included', 'line item'],
    body:
        'Which configs are on the job and what each comes to. A room can be '
        'excluded from the rollup without being removed - two versions of one '
        'lecture hall, both priced, one chosen.\n\n'
        'Rooms that have never been through this app can be typed in as LINE '
        'ITEMS: a name, a date, a life and a figure. Most of an estate has '
        'never been drawn, and a refresh plan covering only the rooms that '
        'have is a plan for a fraction of the building.',
  ),
  HelpTopic(
    title: 'The master parts list',
    section: 'The job',
    where: 'Project tab → Equipment',
    plain:
        'Everything the whole job has to buy, in one list, with the same '
        'part in three rooms added up into one line. This is what goes out '
        'to suppliers.',
    keywords: [
      'parts',
      'master list',
      'equipment',
      'bom',
      'bill of materials',
      'filter',
    ],
    body:
        'Every part on the job once, with quantities merged across rooms, in '
        'the buying PACKAGE it will be quoted on.\n\n'
        'The Vendor column stays BLANK until that package is awarded. While it '
        'is out, three companies may be quoting the same lines and naming one '
        'of them would be a guess; the moment a bid wins, every part in the '
        'package says who is supplying it.\n\n'
        'The chips across the top narrow the list: to one package, to the '
        'parts nothing has claimed, to the ones with no price, to the devices '
        'nothing can drive, to spares. The counts on those chips are the job\'s '
        'own to-do list - a building is not ready to go out for quotes while '
        'anything is untagged or unpriced.\n\n'
        'Rows can be selected in bulk to set a lead time, or moved onto '
        'another package, many at once.',
  ),
  HelpTopic(
    title: 'Packages and the rules that fill them',
    section: 'The job',
    where: 'Project tab → Quotes',
    plain:
        'Splits the shopping list into batches that go to different '
        'suppliers, screens from one and cabling from another. Rules decide '
        'which parts land in which batch, so you are not sorting hundreds '
        'of lines by hand.',
    keywords: [
      'package',
      'lot',
      'split',
      'rules',
      'manufacturer',
      'category',
      'tag',
      'group',
    ],
    body:
        'A PACKAGE is a set of parts the job buys as one lot: what goes out as '
        'one quote request and comes back as one purchase order. Each one '
        'carries the MANUFACTURERS and CATEGORIES it claims.\n\n'
        'A part joins the FIRST package whose rules claim it. Manufacturer '
        'rules are checked before category rules, so an Extron rule beats "the '
        'reseller lot does speakers" on an Extron speaker. Order matters: drag '
        'a package up its list to give it priority.\n\n'
        'Both rule boxes offer a TICK-LIST built from what the job actually '
        'holds, with a count beside each - "Display (18)" against "Screen '
        '(2)". Rules are matched exactly, so typing "Extron Electronics" '
        'against a catalog that says "Extron" writes a rule that claims '
        'nothing and says nothing about it; ticking cannot go wrong that way. '
        'The typed box is still there for a maker or category the job has no '
        'parts in yet.\n\n'
        'Any part can also be pinned to a package by hand from the Equipment '
        'list, which beats every rule.\n\n'
        'The count chip on a package card - "19 lines, \$18,400" - opens the '
        'Equipment list already narrowed to exactly those parts.',
  ),
  HelpTopic(
    title: 'Vendors - the companies you ask',
    section: 'The job',
    where: 'Project tab → Quotes, below the packages',
    plain:
        'The suppliers on this job. Each one can be invited to quote on one '
        'or more of the batches above.',
    keywords: [
      'vendor',
      'supplier',
      'reseller',
      'distributor',
      'company',
      'contact',
      'directory',
    ],
    body:
        'A vendor is a company: a name, who the request goes to, and anything '
        'worth knowing about dealing with them.\n\n'
        'That is ALL it is. A vendor claims no parts and holds no rules - what '
        'it is being asked to price is a property of the PACKAGE that invited '
        'it. The same company can be bidding three packages at once and have '
        'won none of them, which is the ordinary state of a job halfway '
        'through pricing.\n\n'
        'The line at the end of each row says where the company stands: '
        '"bidding 2, won 1". A vendor that lost every bid is still worth '
        'keeping a phone number for.\n\n'
        'Deleting a company takes its bids off every package and hands back '
        'any award it held. The purchase orders it won are LEFT ALONE - they '
        'record something that happened.',
  ),
  HelpTopic(
    title: 'Sending one package to several vendors',
    section: 'The job',
    where: 'Project tab → Quotes → Invite a vendor',
    plain:
        'Sends the same request for a price to several suppliers at once, '
        'so what comes back can be compared like for like.',
    keywords: [
      'rfq',
      'quote request',
      'invite',
      'bid',
      'bidder',
      'send',
      'multiple vendors',
      'competitive',
      'tender',
    ],
    body:
        'Open a package and INVITE as many vendors as you want prices from. '
        'Each gets an identical copy of the request - the same parts, the same '
        'terms, the same due date - because three vendors pricing three '
        'slightly different requests come back with three numbers nobody can '
        'compare.\n\n'
        'Sent is ONE action for the whole package, because that is how it '
        'happens: the file is written once and emailed to four companies in '
        'one sitting. A vendor invited a week later gets a send date of their '
        'own, so a quote that arrived after the decision is explainable.\n\n'
        'OUR OWN ESTIMATE is left OFF the sheet once more than one vendor is '
        'bidding. Handing every bidder the figure the job holds anchors all of '
        'them to it and collapses the spread that makes running a competition '
        'worth anything. A single-source package still shows it, because there '
        'the argument is whether the line is right. The switch on the card '
        'overrides either way.\n\n'
        'Exporting the quote requests writes one file per bidder, named for '
        'the job, the package and the company, so a folder of them can be read '
        'without opening any.',
  ),
  HelpTopic(
    title: 'Comparing the quotes that come back',
    section: 'The job',
    where: 'Project tab → Quotes, and the Timeline',
    plain:
        'Puts the quotes side by side, line by line, so you can see who is '
        'cheaper on what, and where a quote has quietly left something out.',
    keywords: [
      'quote',
      'compare',
      'comparison',
      'quoted',
      'price',
      'declined',
      'no bid',
      'waiting',
      'chase',
      'lowest',
    ],
    body:
        'Every vendor asked is a row on the package card, cheapest first, '
        'against the figure the job holds for those lines. Four columns, '
        'because four things decide an award and were never on one screen '
        'together: WHO, HOW MUCH, HOW FAR OFF our number, and WHEN they can '
        'deliver. A quote four hundred cheaper that lands three weeks after '
        'the deadline is not a cheaper quote.\n\n'
        'The vendors who have NOT answered are on the table too, at the '
        'bottom. Leaving them off would make a comparison of two look complete '
        'when four were asked - the state most worth seeing before awarding, '
        'because a phone call can still fix it.\n\n'
        'A vendor who wrote back to say no is marked DECLINED. That is an '
        'answer, not silence: without it the package never reads as fully '
        'quoted and somebody chases a company that already replied.\n\n'
        'Recording a quote takes the date, the amount, the vendor\'s own quote '
        'number, what they promised, and the exclusions - "excludes freight" '
        'is what makes two prices four hundred apart actually the same price. '
        'The quote PDF is attached in the same dialog, at the moment somebody '
        'has it in front of them. Nothing is copied: the project stores where '
        'the file IS, so moving it moves what this opens.\n\n'
        'Recording a quote changes no price on the job. The estimate stays '
        'what the parts say.\n\n'
        'The stage chip on a closed card says where the round has got to - '
        'Draft, Out, "2 of 4 in", Quoted, Awarded - so a list of six packages '
        'answers "which of these are we still waiting on" without any of them '
        'being opened. The Timeline says the same thing, with the prices side '
        'by side and each quote one press away.',
  ),
  HelpTopic(
    title: 'Adding quote PDFs and checking them',
    section: 'The job',
    where: 'Project tab → Quotes → Add quotes, or a package → Add a quote '
        'PDF...',
    plain:
        'Takes the quote PDFs vendors send back, reads them, files each one '
        'under the right package and vendor, and checks it against what the '
        'package asked for.',
    keywords: [
      'quote',
      'pdf',
      'add quote',
      'upload',
      'import',
      'check',
      'read',
      'best bid',
      'like for like',
      'missing',
    ],
    body:
        'Pick one PDF or several. Each is read on this computer, line by '
        'line, and the app says whether the lines add up to the quote\'s own '
        'subtotal. It then guesses the vendor (from the file name and the '
        'letterhead) and the package (the one that vendor still owes, or the '
        'one whose parts the quote matches most). Both can be changed before '
        'adding. A vendor on the job who was not asked is invited; a company '
        'not on the job yet can be typed in.\n\n'
        'Adding fills in the total and the quote number, links the PDF where '
        'it sits, and opens the check: parts left out, short or extra '
        'quantities, prices more than 10% off the estimate, and rows whose '
        'math is wrong. Any line can be matched to a part by hand.\n\n'
        'On a vendor\'s row, one button adds their PDF when there is none, or '
        'reads the one already attached. Once quotes are read, the package '
        'names the best bid like for like.\n\n'
        'When a quote will not add up, or is a scan with no text, "Read with '
        'AI" sends it to Azure OpenAI instead. Only when you press it.',
  ),
  HelpTopic(
    title: 'Scanning a quote into lines',
    section: 'The job',
    where: 'Project tab → Quotes → Scan quotes, or the menu under your '
        'picture → '
        'Scan quote PDFs',
    plain:
        'Turns a quote PDF into a list of lines you can copy, or save as '
        'Excel, CSV or text.',
    keywords: [
      'scan',
      'quote',
      'pdf',
      'excel',
      'xlsx',
      'csv',
      'copy',
      'text',
      'convert',
      'extract',
      'cost file',
    ],
    body:
        'Pick any number of quote PDFs; no project needs to be open. Each '
        'shows as a table of part number, description, quantity, unit price '
        'and extended price, with the quote\'s subtotal, tax, freight and '
        'total under it.\n\n'
        'Every line has its own copy button, and the text can be selected. '
        '"Copy all" copies the whole table with tabs between the columns, so '
        'it pastes into Excel as columns. "Save as..." writes an Excel '
        'workbook (one sheet per quote, prices as numbers Excel can add), a '
        'CSV, or plain text.\n\n'
        'With a project open, "Add to the project..." files the quote showing '
        'under a package and vendor, as Add quotes does.',
  ),
  HelpTopic(
    title: 'Awarding a package',
    section: 'The job',
    where: 'Project tab → Quotes → Award...',
    plain:
        'Records which supplier won a batch. From that moment every part in '
        'it says who is supplying it.',
    keywords: [
      'award',
      'order',
      'po',
      'purchase order',
      'raise',
      'buy',
      'winner',
      'chosen',
    ],
    body:
        'Pick the winning bid, and one action makes four things true: it '
        'raises the purchase order, points it at that vendor, puts every part '
        'in the package onto it, and finally gives those parts a supplier at '
        'all.\n\n'
        'The third one is the link back from a PO number to the equipment it '
        'bought. Before it existed the first two got done and the third did '
        'not, which leaves a PO nobody can trace to any equipment and nineteen '
        'parts reading on the timeline as things nobody has bought.\n\n'
        'THE LOSING QUOTES STAY ON THE PACKAGE. That is the point of running a '
        'competition: six months later, "why did we not take the cheapest" has '
        'to be answerable, and the card says which bid was lowest even when it '
        'did not win. Awarding above the lowest is allowed and is written into '
        'the history at the moment it is done.\n\n'
        'The parts default to the WHOLE package, because that is what a '
        'purchase order almost always is. Awarding only HALF of one to a '
        'different vendor? Move those lines onto a package of their own first, '
        'then award each - one part belongs to one package, one PO and one '
        'delivery, and every color, filter and delivery link on the job rests '
        'on that.\n\n'
        'The signed order is attached here too, at the one moment somebody has '
        'the PDF. Un-awarding hands the package back to the competition and '
        'LEAVES the PO, the parts and every bid exactly as they were.',
  ),
  HelpTopic(
    title: 'Purchase orders and the delivery log',
    section: 'The job',
    where: 'Project tab → Deliveries',
    plain:
        'Tracks what has been ordered, what has actually turned up, and '
        'where it is being kept until it goes into the room.',
    keywords: [
      'po',
      'purchase order',
      'delivery',
      'received',
      'arrived',
      'shipment',
      'log',
      'storage',
    ],
    body:
        'A row per purchase order, what is on it, and how much of that has '
        'landed. Each PO can carry the order document itself - a PDF, a scan, '
        'the vendor\'s acknowledgement as a .msg - and the app opens what it '
        'can draw in-app and hands the rest to the machine.\n\n'
        'Deliveries are logged against a PO or as one-offs. A delivery says '
        'where it went: a dock, an address, or general storage. Gear held '
        'rather than installed is tracked as held, so "we have it, it is just '
        'not in the room yet" is a state the job can be in.\n\n'
        'Every PO number the job mentions ANYWHERE - on a package, on a part, '
        'on an earlier delivery - is one click away in the PO boxes rather '
        'than something to retype and mistype. Numbers the job knows but has '
        'no row for are offered when adding one. Picking a part that has '
        'already gone out on a PO fills its number in for you, off the order '
        'record; type over it when the packing slip disagrees.\n\n'
        'A whole load is logged in one pass. "Log several" ticks off everything '
        'that came together, with the place it went and the day it landed said '
        'once for all of them - and each row still keeps the PO that bought '
        'that part.\n\n'
        'Kit that MOVES is moved in one pass too. Tick the rows that came off '
        'the dock together, press "Move these", and they all go to the same '
        'place on the same day - each one keeping a signed note of where it '
        'moved from and to. See "Saved delivery locations".',
  ),
  HelpTopic(
    title: 'Saved delivery locations',
    section: 'The job',
    where: 'App Config tab -> Delivery locations, and every delivery log',
    plain:
        'The loading docks and store rooms you receive equipment at, typed '
        'in once and then picked from a list. It stops one store room being '
        'spelled four different ways across a year of deliveries.',
    keywords: [
      'delivery location',
      'storage',
      'dock',
      'warehouse',
      'address',
      'stores',
      'held',
      'move',
    ],
    body:
        'The docks kit is dropped at and the rooms gear waits in, set up '
        'once and then one click away on every delivery. A loading dock is a '
        'fact about the estate rather than about one job, and retyping '
        '"MLIB basement, rack 3" per delivery is how one shelf becomes four '
        'spellings that no filter can put back together.\n\n'
        'Each place carries a name, what it is used for - deliveries, '
        'storage, or both - an address, and notes on the room itself. The '
        'NAME is what gets written onto a delivery; the address is looked up '
        'here rather than retyped onto every row.\n\n'
        'They live in delivery_locations.json. Point the path at a shared '
        'drive and the whole shop logs deliveries against the same names, '
        'which is what makes "everything at Central Stores" a question a job '
        'can answer.\n\n'
        'It never restricts anything. A delivery can still be logged to a '
        'place that is not on the list, because the delivery worth writing '
        'down carefully is usually the one that went somewhere new.\n\n'
        'To move several lots at once, tick them in the delivery log and '
        'press "Move these". Every row moved keeps a signed note saying where '
        'it came from and where it went, so the log can still answer "where '
        'was it in March" after somebody has moved it twice.',
  ),
  HelpTopic(
    title: 'The default vendor list',
    section: 'The job',
    where: 'App Config tab -> Default vendors, and Project tab -> Quotes',
    plain:
        'Your usual suppliers, kept in one place, so every new job starts '
        'with them already listed instead of being typed in again.',
    keywords: [
      'vendor',
      'supplier',
      'default',
      'directory',
      'company',
      'rep',
      'quote',
      'packages',
      'shared',
    ],
    body:
        'The companies this shop asks to quote, set up once and then on every '
        'job without being retyped. Who the department buys from is a fact '
        'about the department rather than about one building.\n\n'
        'Each company carries a name, who a request goes to, and anything '
        'worth knowing about them - the account number, the terms, what they '
        'are slow on.\n\n'
        'They live in vendor_list.json. Point the path at a shared drive and '
        'everybody starts from one directory, which is what stops the same '
        'supplier being spelled three ways across three quote comparisons.\n\n'
        'A NEW JOB ARRIVES WITH THEM on its Quotes tab. A job started before '
        'a company was added can take it from "Add saved vendors" beside Add '
        'vendor on the same tab, which only ever offers what the job has not '
        'got. It opens the list and you TICK the ones you want: a shop with '
        'nineteen suppliers on the share is not asking eleven of them to '
        'quote a two-room refresh, and adding all of them so nine can be '
        'deleted is not a shortcut. "Tick all" is there for the job that has '
        'never been seeded.\n\n'
        'What lands on a job is a COPY. Renaming a vendor there, or dropping '
        'the ones this job is not using, changes nothing on the share - and '
        'changing the share does not rewrite a job that has already been '
        'quoted.',
  ),
  HelpTopic(
    title: 'The delivery timeline',
    section: 'The job',
    where: 'Project tab → Timeline',
    plain:
        'A calendar view of when equipment is due to arrive and when the '
        'work is booked, so a clash shows up before it becomes a problem on '
        'site.',
    keywords: [
      'timeline',
      'schedule',
      'lead time',
      'order by',
      'deadline',
      'late',
      'calendar',
      'graph',
    ],
    body:
        'When each part has to be BOUGHT, worked back from the day the '
        'building has to be finished and how long each part takes to arrive.\n\n'
        'Parts that have to arrive earlier than the rest - screens, mounts, '
        'floor boxes, conduit - carry their own need-by date, which is why an '
        'order date can fall two months before a job whose deadline is in '
        'June.\n\n'
        'Read as a list of DAYS rather than a list of parts: an order date is '
        'a trip to the purchasing office, and eleven parts sharing one is one '
        'trip.\n\n'
        'Above the list, the whole job is drawn on one rail - today, the first '
        'order, each phase\'s on-site day, every order date as a dot, each '
        'package\'s quote round, and the delivery deadline. Nothing on it is '
        'a new fact; it is the same schedule seen from far enough away to have '
        'a shape.',
  ),
  HelpTopic(
    title: 'Zooming the date rail',
    section: 'The job',
    where: 'Project tab → Timeline → the arrows on THE DATES card',
    plain:
        'Changes how much time the timeline shows at once, from a few weeks '
        'to the whole job.',
    keywords: ['zoom', 'fit', 'multi year', 'rail', 'graph', 'scroll'],
    body:
        'Fitted, the rail shows the whole job. On a three-year refresh that is '
        'about four days per pixel, which makes every date in a fortnight one '
        'dot - so it zooms, as far as thirty-two times, at which point three '
        'years of rail is about six weeks in the frame.\n\n'
        'The readout between the arrows says how much of the job is in front '
        'of you - "3.0 yr", "9 mo", "6 wk" - rather than a percentage, because '
        'a stretch of time is the number somebody wants off a calendar.\n\n'
        'Zooming holds the middle of the frame rather than jumping back to the '
        'start, and the fit button brings the whole job back from wherever you '
        'had got to.',
  ),
  HelpTopic(
    title: 'Phases and tracks',
    section: 'The job',
    where: 'Project tab → Timeline → the phase strip',
    plain:
        'Splits a long job into stages, and into strands of work that run '
        'alongside each other, so the timeline reads as a plan rather than '
        'as one very long bar.',
    keywords: ['phase', 'track', 'infrastructure', 'sequence', 'stage'],
    body:
        'A job is rarely one delivery. Infrastructure goes in while the walls '
        'are open, weeks before the rack arrives, so phases each carry their '
        'own delivery date and the parts on them are scheduled against it.\n\n'
        'The reading this exists for is whether the infrastructure order going '
        'in months before the tech order actually lines up with when the walls '
        'close.',
  ),
  HelpTopic(
    title: 'The responsibility matrix',
    section: 'The job',
    where: 'Project tab → Responsibility',
    plain:
        'Who is doing what: which parts your team supplies and installs, '
        'and which the contractor or the department handles. It settles on '
        'paper the arguments that otherwise happen on site.',
    keywords: [
      'responsibility',
      'matrix',
      'furnished by',
      'installed by',
      'scope',
      'contractor',
      'owner',
      'division of work',
    ],
    body:
        'Who furnishes and who installs each line of scope, room by room. The '
        'document that settles "we thought you were pulling that conduit".\n\n'
        'Each party carries its own color, the same one wherever its name '
        'appears, so one contractor\'s share of the sheet is visible without '
        'reading a cell. A line nobody has been named on reads NOBODY in the '
        'error color - a blank is the exact thing this sheet exists to '
        'catch.\n\n'
        'Hovering any cell lights the whole line right across the sheet, '
        'frozen room column included. The sheet zooms and fits, and each scope '
        'column can carry a cutsheet that opens in the app.\n\n'
        'It goes out two ways: a spreadsheet for the people who work from it, '
        'and a picture for the people who only have to see it.',
  ),
  HelpTopic(
    title: 'To-dos, notes and reminders on a job',
    section: 'The job',
    where: 'Project tab → To-do and Notes',
    plain:
        'Loose ends recorded against the job itself rather than in somebody '
        'notebook, so they survive that person being on leave.',
    keywords: ['todo', 'to do', 'note', 'reminder', 'ics', 'calendar', 'task'],
    body:
        'Open questions and decisions recorded against the job. Notes are '
        'signed and dated for you, so who said what and when survives the '
        'person who said it moving on.\n\n'
        'Order dates can be exported as an ICS calendar - one all-day event '
        'per order date with an alarm a week before - because the purchase '
        'order is raised by somebody who lives in Outlook and will never open '
        'this app.',
  ),
  HelpTopic(
    title: 'Project history',
    section: 'The job',
    where: 'Project tab → History',
    plain:
        'A log of what was changed on this job, when, and under whose '
        'login.',
    keywords: ['history', 'audit', 'log', 'who changed', 'undo', 'provenance'],
    body:
        'Every edit to the job, under the thing it was about. "This says '
        'bought - who said so, and when" is asked of the PART, and a single '
        'line on the package cannot answer it, so orders, quotes, prices and '
        'dates are all logged against both.',
  ),

  // ---------------------------------------------------------------------------
  //  THE REFRESH PLAN
  // ---------------------------------------------------------------------------
  HelpTopic(
    title: 'Project budget',
    section: 'The job',
    where: 'Project tab → Budget',
    plain:
        'Set what the job has to spend and add lines against it as the job '
        'goes; the card shows what is left and how the rooms\' estimate '
        'compares.',
    keywords: ['budget', 'spend', 'funding', 'allocation', 'remaining',
      'committed', 'invoice', 'forecast'],
    body:
        'Type the total budget, then add a line for each quote, purchase order '
        'or invoice as it happens. Each line is Planned, Committed or Spent. '
        'Remaining is the budget less everything committed or spent; '
        '"Remaining after planned" takes the planned lines off too.\n\n'
        'The rooms\' estimate is shown beside it, so "are we inside the '
        'budget" can be asked on day one, before anything is ordered. "Add '
        'the rooms estimate" drops that figure in as a line.',
  ),
  HelpTopic(
    title: 'Maintenance windows',
    section: 'The job',
    where: 'Project tab → Timeline → Maintenance windows → Find maintenance windows...',
    plain:
        'When each room on the job is free to work in, read off the class '
        'schedule, drawn as a timeline of classes and free time. Click a '
        'free window to put it on the timeline.',
    keywords: ['maintenance window', 'class schedule', 'free time', 'gap',
      'calendar', 'when is the room free', 'facilities', 'cts dashboard',
      'astra', 'events', 'bookings'],
    body:
        'Reads the Facilities class schedule export '
        '(FacilitiesLinkClassScheduleDaily.csv, the same file the CTS-Dashboard '
        'uses; set it in Settings or from the finder). For each room on the job '
        'it lists the stretches between classes and the whole days with nothing '
        'booked, between the dates you choose and no shorter than the length '
        'you pick. Online and TBA sections are ignored.\n\n'
        'Astra\'s bookings for the job\'s rooms are added over the same '
        'dates: events, make-ups, finals and moves the class schedule does '
        'not have. A class both have shows once. Astra bookings show the '
        'term "Astra"; a line under the toolbar says how many were added, '
        'or why none were.\n\n'
        'The Timeline view draws each day as a row: classes are colored '
        'blocks (hover for the course and times) and free stretches are '
        'green. Several free days in a row share one row. The List view '
        'lists the same windows by day.\n\n'
        'The camera button at the top takes a picture of the whole timeline '
        '(every room and day, not just what is on screen) to copy or '
        'annotate and save. Export saves the classes, free windows and '
        'planned windows as Excel or text, or copies them.\n\n'
        'Click a window to add it to the job; it shows on the Timeline pane, '
        'as "Maintenance - <room number>" on the dates line, and in the Order '
        'Timeline sheet of the project workbook, and is saved with the '
        'project. Click it again, or the X on the '
        'timeline, to take it off. A room the schedule does not know is marked '
        'with a question mark and shows as free every day.',
  ),
  HelpTopic(
    title: 'How old the gear is, and when it falls due',
    section: 'The refresh plan',
    where: 'Lifecycle tab, and Project tab → Lifecycle',
    plain:
        'How old everything in a room is, and the year it will need '
        'replacing, colored green through amber to red. This is the picture '
        'a refresh budget gets written from.',
    keywords: [
      'lifecycle',
      'refresh',
      'ryg',
      'replacement',
      'age',
      'due',
      'red amber green',
      'life',
    ],
    body:
        'Every position in a room, how long it has been in, and the year it '
        'falls due. The install year is year one.\n\n'
        'The bands are the RYG sheet\'s bands: on an eight-year cycle, green '
        'for years one to five and amber for six to eight, then red. Amber is '
        'graded rather than flat, because three years of it are not one '
        'state.\n\n'
        'The life a position is held to comes from three places, most specific '
        'first: the position itself ("this one, sooner"), the catalog entry '
        'for its model ("this product does six"), and the blanket cycle for '
        'anything nobody has said. Each row says which of the three it '
        'used.\n\n'
        'A position with no install date reads UNKNOWN and says so. Jack '
        'fields, patch panels, mounts and poles can be taken off the cycle by '
        'hand - they are still tracked, just not on the plan.',
  ),
  HelpTopic(
    title: 'What a replacement costs',
    section: 'The refresh plan',
    where: 'Lifecycle tab',
    plain:
        'What it would cost to replace a piece of equipment today. Where '
        'the exact product is no longer sold, the figure used is the price '
        'of whatever replaced it.',
    keywords: [
      'replacement cost',
      'budget',
      'refresh cost',
      'typical price',
      'retired',
      'discontinued',
    ],
    body:
        'The catalog\'s price for the model, and failing that the base cost '
        'card\'s figure for its category. A figure off the card is marked as a '
        'typical price rather than mixed in with the ones that are the box\'s '
        'own.\n\n'
        'A RETIRED MODEL IS PRICED AT WHAT REPLACES IT. The drawing says what '
        'is in the room; this figure is what it costs to take that out and put '
        'something in, and for a discontinued product those are two different '
        'numbers - often a third apart, always in the same direction. When the '
        'catalog entry names a successor, that successor\'s price is what the '
        'plan uses, and the row says whose price it is. The chain is followed '
        'all the way: a 2012 model replaced by a 2016 one replaced by a 2024 '
        'one prices at the 2024 one.\n\n'
        'A retired entry that names nothing keeps its own price, because that '
        'is still the best figure anybody has.',
  ),
  HelpTopic(
    title: 'Setting a replacement model on a retired product',
    section: 'The refresh plan',
    where: 'Catalog tab → tick Retired → Replaced by...',
    plain:
        'When a product stops being sold, record what replaces it. Every '
        'room still holding the old one is then costed at a price you can '
        'actually buy at.',
    keywords: [
      'replaced by',
      'successor',
      'retire',
      'discontinued',
      'end of life',
      'eol',
      'catalog',
    ],
    body:
        'Retiring a catalog entry keeps it out of the pickers that specify new '
        'work, and keeps everything it knows - ports, price, rack height - for '
        'the rooms that already have one.\n\n'
        'On its own that answers "do not specify this any more" and leaves '
        '"what does it cost to replace the forty already on the estate" '
        'answered with a discontinued product\'s list price. Naming the '
        'successor fixes it in every reader at once: the room\'s cost page, '
        'the project report and the campus report all price a replacement '
        'through the same ladder.\n\n'
        'The successor is PICKED from the catalog rather than typed, because a '
        'name the catalog does not have is a chain that stops silently at the '
        'price it was trying to get away from.',
  ),
  HelpTopic(
    title: 'What is in a room nobody has drawn',
    section: 'The refresh plan',
    where: 'Project tab -> Rooms or Lifecycle -> the box icon on a line item',
    plain:
        'For rooms nobody has designed in the app, this shows what is '
        'actually installed today, read off the control systems that run '
        'them. You can correct it by hand wherever the reading is wrong.',
    keywords: [
      'survey',
      'inventory',
      'what is in',
      'gve',
      'line item',
      'installed',
      'equipment',
      'poll',
    ],
    body:
        'A line item is a date, a life and a figure, and the first question '
        'anybody asks about a red row is the one it could not answer: what is '
        'actually in there? The room type in its notes - "2 Projector" - is '
        'what the estate sheet PRICED it against, which is a different '
        'sentence from what a technician would find on the wall.\n\n'
        'A survey of the control systems answers it. The row says what the '
        'room is made of - "in the room: 2 Projector, 1 Switcher, 1 Camera" - '
        'and the box icon opens the models, with what each would cost to buy '
        'today. Prices go down the same ladder a drawn room boxes do: the '
        'catalog price for the model, following a retired part to whatever '
        'replaced it; then the base cost card typical figure for what the box '
        'does, marked est.; then nothing at all, and the room says how many '
        'lines it could not price rather than counting them as free.\n\n'
        'TWO FIGURES, AND THEY ARE NOT THE SAME FIGURE. The survey total is '
        'what the boxes currently on the wall cost to buy - no labor, no '
        'cabling. The plan cost is a REFRESH: a new room, gear, cabling, '
        'mounting and labor. The report shows both and says which is which, '
        'and the difference between them is not labor.\n\n'
        'THE SURVEY DOES NOT AGE. It records models, not install dates, so a '
        'line item with eleven surveyed boxes is still ONE thing falling due '
        'on the year grid, at the estate own figure. It is an inventory '
        'behind a number, not a parts list anybody can re-total.\n\n'
        'IT IS EDITABLE, because a poll is a machine reading of a room and a '
        'machine gets rooms wrong. Correct a model, what it does, or how many '
        'there are, and Save. The correction is written to the job history, '
        'so if a later import overwrites it the overwrite is visible rather '
        'than silent.',
  ),
  HelpTopic(
    title: 'Turning line items into rooms',
    section: 'The refresh plan',
    where: 'Project tab -> Rooms -> the icons on a line item, and "Attach '
        'rooms already drawn"',
    plain:
        'A room that is only a rough estimate becomes a properly designed '
        'room here, either built fresh from a room type or linked to a '
        'design somebody has already drawn.',
    keywords: [
      'line item',
      'build room',
      'swap',
      'attach',
      'drawn',
      'estimate',
      'replace',
      'config',
    ],
    body:
        'A refresh plan starts as four hundred estimates and becomes, one room '
        'at a time over three years, four hundred drawn rooms. Two ways '
        'across, both on the line.\n\n'
        'BUILD A ROOM FROM THE LINE, for the room nobody has drawn yet - which '
        'on a refresh plan is nearly all of them. The room type the line was '
        'priced against is already known, so the new-room dialog opens on that '
        'preset instead of on a list of twenty-seven. Once the room is drawn, '
        'the survey is offered on top of it: the type keeps the drawing, the '
        'cabling and the jack numbering, and the survey supplies the MODELS. '
        'Matched by what a box does, never by name or position. A surveyed box '
        'with no position on that room type is reported and NOT added - an '
        'unwired box on a diagram is worse than one that is not there - and a '
        'position the poll never saw keeps the type model, because a poll '
        'cannot see a screen.\n\n'
        'ATTACH THE ROOMS ALREADY DRAWN, for the folder of configs that exists '
        'eighteen months in. It scans the job folder and matches each config '
        'to a line on the ROOM CODE THE CONFIG STATES - not its file name, '
        'which is the one fact about a file nobody maintains - then shows the '
        'list before swapping any of them. Two files claiming one room are '
        'reported and skipped rather than guessed between: picking either ends '
        'with a budget pointing at somebody working copy. Swap on the line is '
        'still there for the one you know.\n\n'
        'EITHER WAY THE ESTIMATE ONLY LEAVES THE PLAN IF THE ROOM WENT ON. A '
        'line item is the only record of its room, and losing it to a '
        'half-finished conversion would take the room off the budget '
        'altogether.',
  ),
  HelpTopic(
    title: 'What the estate is priced on',
    section: 'The refresh plan',
    where: 'Catalog tab -> Priced on...',
    plain:
        'The typical price used for each kind of equipment, and the actual '
        'product each of those prices is based on. Worth checking once a '
        'year so the budget is not built on something you can no longer '
        'buy.',
    keywords: [
      'base cost',
      'benchmark',
      'standard model',
      'priced on',
      'stale',
      'retired',
      'budget year',
      'catalog',
    ],
    body:
        'Every figure the project and campus reports fall back to comes off '
        'one line of the base cost card, and each of those lines can name the '
        'MODEL it was benchmarked on and the day it was set. That is what '
        'turns "about 4,200" into a number a finance office can argue '
        'with.\n\n'
        'Setting one category at a time off the campus report is right when '
        'somebody is reading that report and has an opinion about projectors. '
        'This is the other shape of the same question, and the shape it '
        'usually has: the start of a budget year, a price list just imported, '
        'eighteen categories, and one thing to find out - is anything here '
        'still benchmarked on a product we cannot buy? The button carries the '
        'count of lines worth looking at.\n\n'
        'WHAT IT PROPOSES IS NOT A GUESS. A benchmark the catalog has retired '
        'follows its own successor. A line with nothing set takes the dearest '
        'current model in its category - dearest rather than cheapest, because '
        'a base cost is what a room done properly comes to, and benchmarking '
        'an estate on the cheapest thing in the aisle is how a budget comes in '
        'short in the one direction nobody checks.\n\n'
        'A LINE ALREADY ON A CURRENT MODEL IS LEFT ALONE. Re-pricing it '
        'because a price list moved is a decision, and it stays one: press the '
        'line and pick. Every proposal is shown before any of it is written, '
        'because setting eighteen categories re-prices four hundred rooms.',
  ),
  HelpTopic(
    title: 'The year grid',
    section: 'The refresh plan',
    where: 'Project tab → Lifecycle, and the campus report',
    plain:
        'A row per room and a column per year, showing what falls due when '
        'and how much to put in each budget year.',
    keywords: ['year', 'grid', 'budget year', 'plan', 'forecast', 'capital'],
    body:
        'A room per row, a year per column, and what falls due in each. This '
        'is the sheet a capital budget is written off.\n\n'
        'A room is rarely one date - the projector went in in 2016 and the '
        'displays in 2019 - so a room appears in every year it owes something '
        'in rather than only in the first.\n\n'
        'The sheet zooms and fits, because it is read both for a figure and '
        'for its shape.',
  ),
  HelpTopic(
    title: 'What to put aside each year',
    section: 'The refresh plan',
    where: 'Lifecycle tab, Project tab → Lifecycle, and the campus report',
    plain:
        'A refresh plan is a few big years with quiet ones between them. This '
        'is the same plan drawn as a line, with the flat figure under it: '
        'what it would cost a year to fund it evenly instead of asking for '
        'it in lumps.',
    keywords: [
      'chart',
      'graph',
      'line',
      'level',
      'set aside',
      'sinking fund',
      'save',
      'per year',
      'annual',
      'spread',
      'phasing',
      'peak',
      'spike',
    ],
    body:
        'The grid says which year and how much. The line says which year is '
        'the bad one, which is the thing a room, a building or an estate is '
        'usually being read for - and hovering any point on it names what is '
        'in that year.\n\n'
        'THE DASHED LINE IS THE OTHER HALF OF THE QUESTION. It is what the '
        'same plan costs a year if the peaks are pushed off and the whole of '
        'it is spread evenly from today to the end of the plan. The gap '
        'between the spike and the flat line is the size of the deferral '
        'being argued about, and the flat figure is printed beside the totals '
        'as "to set aside each year".\n\n'
        'It is worked out over the years still AHEAD. Dividing a plan by '
        'twenty years when twelve of them are behind you produces a '
        'comfortable figure nobody can actually spend to.\n\n'
        'Both the line and the figure are on the picture, so the sheet handed '
        'to a budget meeting carries the shape and the ask rather than a grid '
        'of cells somebody has to add up.',
  ),
  HelpTopic(
    title: 'Modelling a different refresh cycle',
    section: 'The refresh plan',
    where: 'The Cycle picker on the Lifecycle tab, Project tab → Lifecycle, '
        'and the campus report',
    plain:
        'See what a room, a building or the whole estate would cost if '
        'everything were replaced every so many years, whatever life is '
        'recorded against it. Nothing is saved and one press puts it back.',
    keywords: [
      'cycle',
      'what if',
      'restate',
      'assumed',
      'ten year',
      'refresh cycle',
      'model',
      'scenario',
      'custom year',
    ],
    body:
        'The life on each position is a decision somebody made, and editing '
        'it across forty rooms to see what twelve years looks like is not a '
        'what-if - it is a rewrite with no way back. So the plan is RESTATED '
        'instead: every sheet, grid, chart and picture is rebuilt as though '
        'everything were on the cycle you asked for.\n\n'
        'The picker offers six common cycles and "Type a year...", which '
        'takes any number of years up to 60 - a department funding a '
        'nine-year rotation asks for nine rather than picking the nearest '
        'entry on somebody else\'s list.\n\n'
        'ONE SETTING, THREE SCREENS. A room, its building and the estate are '
        'the same question at three sizes, so a cycle picked on one is the '
        'cycle the others read at - they can never end up modelling the same '
        'room two different ways.\n\n'
        'NOTHING IS WRITTEN ANYWHERE. A note above the sheet says what is '
        'being assumed and what it moved, anything exported while it is on '
        'says so on its face, and "As recorded" puts the plan back. One thing '
        'is never restated: a position somebody has taken off the refresh '
        'cycle stays off it.',
  ),

  // ---------------------------------------------------------------------------
  //  THE ESTATE
  // ---------------------------------------------------------------------------
  HelpTopic(
    title: 'The campus report',
    section: 'The estate',
    where: 'Campus, from the title bar',
    plain:
        'Every building replacement plan added together, so the whole '
        'estate spend can be seen and argued over in one place.',
    keywords: [
      'campus',
      'estate',
      'portfolio',
      'multiple buildings',
      'roll up',
    ],
    body:
        'Several buildings on one sheet: add the project files, or point it at '
        'a folder, and every figure is read off the jobs themselves in one '
        'pass over disk.\n\n'
        'A building\'s figure on the calendar is a way INTO that building\'s '
        'own plan. The campus total row is not - it is not any one building.\n\n'
        'The assembly is a document in its own right: it can be named, saved, '
        'reopened, and undone sixty steps deep like everything else in the '
        'app. It goes out as a picture, a spreadsheet or an online copy.',
  ),
  HelpTopic(
    title: 'Current models - what we would buy this year',
    section: 'The estate',
    where:
        'Campus → Current models, Project → Lifecycle → Current models, and a '
        'room\'s Lifecycle tab → Current models',
    plain:
        'For each kind of equipment, how many are held and what it would cost '
        'to replace them all with this year model. Read it of the estate, one '
        'building or one room; choosing a model sets the price the whole plan '
        'is built on.',
    keywords: [
      'current models',
      'standard',
      'benchmark',
      'recommended cost',
      'standard model',
      'projector price',
      'refresh budget',
      'stale',
      'room models',
      'building models',
    ],
    body:
        'A whole refresh plan is built out of one number per kind of thing - '
        'what a projector costs, what a switcher costs - and those numbers had '
        'no provenance at all. Somebody typed them onto the base cost card '
        'once, and an estate was budgeted off them for as long as nobody '
        're-typed them.\n\n'
        'This is where that number gets decided, in front of the evidence. '
        'For every kind of thing actually held it says: how many there are, '
        'which models they are, how many of those the catalog has already '
        'retired, and what the plan presently budgets them at.\n\n'
        'THE SAME READING AT THREE LEVELS, beside the plan it explains: the '
        'whole estate, one building on the project tab, or the eleven boxes '
        'in one room. Only the number of positions the arithmetic multiplies '
        'changes - and the room is where somebody is usually standing when '
        'they can actually name the gear.\n\n'
        'Pick this year\'s model out of the catalog and the comparison is on '
        'screen BEFORE anything is committed: the unit price, forty-one of '
        'them, and the gap against what the plan assumes. That gap is the '
        'reading - a budget short by it is a budget that fails at purchase '
        'order time.\n\n'
        'AND WHAT THAT IS A YEAR. The lump sum is what gets asked for once; '
        'the annual figure beside it is what has to be in the budget every '
        'year, and it is the one number on the card the refresh cycle moves. '
        'The cycle picker sits on this pane for that reason: forty-one '
        'projectors cost the same to buy on any cycle, but they are a very '
        'different annual ask on eight years than on twenty, and that gap is '
        'the argument a refresh cycle is actually about.\n\n'
        'Accepting it writes the figure, the model and the date onto the base '
        'cost card - the same card the room cost page, the project report and '
        'the campus report already price from - so the decision reaches all '
        'three without any of them knowing this tab exists. It is ONE card for '
        'the whole app, not one per room: a projector benchmarked standing in '
        'a room is benchmarked for the estate. A card set on a 2022 projector '
        'in 2026 can then be SEEN to be four years stale.',
  ),

  // ---------------------------------------------------------------------------
  //  GETTING WORK OUT
  // ---------------------------------------------------------------------------
  HelpTopic(
    title: 'Exports - spreadsheets, pictures and workbooks',
    section: 'Getting work out',
    where: 'The Hand over / Export control on each tab',
    plain:
        'Gets the work out of the app: a spreadsheet somebody can edit and '
        'total, or a picture they can paste into a report.',
    keywords: [
      'export',
      'xlsx',
      'spreadsheet',
      'picture',
      'png',
      'screenshot',
      'workbook',
      'report',
      'submittal',
      'hand over',
    ],
    body:
        'Most tabs export what they show. Two shapes, for two audiences: a '
        'SPREADSHEET for the people who work from it - a contractor prices a '
        'total, and a price gets typed into a spreadsheet - and a PICTURE for '
        'the people who only have to see it, which goes in a submittal or an '
        'email.\n\n'
        'Pictures are produced from a preview you look at first rather than '
        'captured off the working pane. What is on a pane is an editor, with '
        'buttons on every row, and photographing an editor produces a picture '
        'with delete buttons in it.\n\n'
        'A whole job can go out as one workbook: rooms, parts, packages, the '
        'quote comparison, orders, the schedule and the plan, each on its own '
        'sheet.',
  ),
  HelpTopic(
    title: 'Quote request packs',
    section: 'Getting work out',
    where: 'Project tab → Quotes → export',
    plain:
        'A tidy bundle to send a supplier: what you want priced, with the '
        'drawings and notes they need in order to price it.',
    keywords: ['rfq', 'quote request', 'send to vendor', 'pack', 'xlsx'],
    body:
        'One spreadsheet per BIDDER, holding exactly the parts that package\'s '
        'rules claimed, ready to send. A package with three vendors on it '
        'produces three files, identical but for the name at the top; one with '
        'nobody invited yet produces a single unaddressed draft to read before '
        'deciding who to send it to.\n\n'
        'The files are named for the job, the package and the company, so a '
        'folder of them can be read without opening any - and so the second '
        'copy does not overwrite the first.\n\n'
        'What happens after that - it went out on the 4th to three of them, '
        'two came back, one won - is tracked back on the package cards.',
  ),
  HelpTopic(
    title: 'Online copy',
    section: 'Getting work out',
    where: 'The Hand over control → Online copy',
    plain:
        'Keeps a copy of a room or a job somewhere shared, so somebody else '
        'can pick it up or carry on with it.',
    keywords: ['online', 'share', 'link', 'publish', 'web', 'history',
      'changes', 'google sheet', 'excel'],
    body:
        'Publishes a read-only copy of a report for somebody who does not have '
        'the app. Exports go to people outside your team, so keep '
        'app-explanatory text out of anything that leaves.\n\n'
        'Changes brought back in from the published workbook or the live '
        'Google Sheet are listed before they are applied. Once applied they '
        'are also added to a history file beside the project, named after '
        'the project file and ending .online_history.txt: when, who, where '
        'they came from, and each change.\n\n'
        'Core Components, Deliveries and Purchase Orders are the tabs the '
        'app can bring edits back from. Every other tab of the live Google '
        'Sheet - a room\'s listing, the summary - is a report: an edit typed '
        'there cannot be brought back into the room, but it is not lost. '
        'Each pull, and each publish before it writes, compares every tab '
        'with what was last published and lists what differs, marked to make '
        'by hand in the app, and keeps the list in the history file. The '
        'comparison starts from the first publish made with version 0.5.51.',
  ),

  // ---------------------------------------------------------------------------
  //  THE MACHINERY
  // ---------------------------------------------------------------------------
  HelpTopic(
    title: 'Export menu and Google Sheets',
    section: 'Getting work out',
    where: 'Export (the floating button in the lower right)',
    plain:
        'Every way a document leaves the app in one menu: the workbook, '
        'Google Sheets, the online copy, this tab\'s tables, and on the Cost '
        'tab the estimate as PDF, Excel, text or clipboard.',
    keywords: ['export', 'google sheets', 'google drive', 'sheets', 'publish',
      'workbook', 'xlsx', 'pdf', 'upload'],
    body:
        'Upload workbook to Google Sheets puts the room or project workbook '
        'into your Google Drive as a Google Sheet and opens it. Sign in with '
        'your Google account under App Config > Working together (or just '
        'let the first upload open the browser) - nothing else to set up. '
        'Only files this app creates are visible to the upload. Under '
        'Advanced you can use your own Google Cloud client instead, typed in '
        'or loaded from the JSON file Google Cloud downloads for it; a copy '
        'with neither saves the .xlsx and opens Google Sheets for you to '
        'upload it (Open > Upload).\n\n'
        'Publish the project online has two places it can write, ticked '
        'separately: a synced folder, and one live Google Sheet that is '
        'rewritten in place so its link stays current. The Sheet\'s link is '
        'kept on the project, so everybody who opens the job publishes to the '
        'same one - share it with them in Google as editors. The same Google '
        'sign-in covers it. Edits typed into its deliveries, '
        'purchase orders and core components tabs come back with Pull '
        'updates.\n\n'
        'The Screenshot button beside the light/dark toggle is a menu too: the '
        'screen as it is, or - on the Cost tab - the whole estimate as a dated '
        'picture, light or dark. Save AV Setup (the diagram and estimate '
        'only) is in the Save menu, in the corner of the second row. New, '
        'Open, Open Recent and the processor transfers are in the File menu '
        'in the top-left corner.',
  ),
  HelpTopic(
    title: 'Logs and crash reports',
    section: 'The machinery',
    where: 'App Config - View logs, or Open log folder',
    plain:
        'The app keeps a record of errors and crashes on this computer, so a '
        'problem can be looked into after it happens. It is always on.',
    keywords: [
      'log',
      'crash',
      'error',
      'dump',
      'support',
      'bug report',
      'log viewer',
      'view logs',
      'export',
      'copy',
    ],
    body:
        'Three logs are written to the log folder: deployment_app_error_log.txt '
        'for errors, deployment_app_info_log.txt for everyday events such as '
        'each start of the app and its version, and '
        'deployment_app_migration_log.txt for older rooms being converted. '
        'Logging cannot be switched off.\n\n'
        'If the app crashes, the error log records what failed and which part '
        'of the program it was in, and a crash dump (crash_<date>_<time>.dmp) '
        'is saved beside it. The newest five dumps are kept.\n\n'
        'If the app stops without closing normally - ended from Task Manager '
        'after it stopped responding, or Windows shutting down while it was '
        'open - the next start adds a line to the error log saying so.\n\n'
        'View logs, in App Config, opens the log viewer: the three logs, newest '
        'first, with a search and Problems only to find the part that matters. '
        'Copy puts this log, what is shown, or all of them on the clipboard to '
        'paste into a ticket or an email; Export saves the same as a .txt file '
        'to attach. Both start with the app, its version, the computer and the '
        'user.\n\n'
        'When reporting a problem, send the error log and the newest crash '
        'dump from around the time it happened.',
  ),
  HelpTopic(
    title: 'The device catalog',
    section: 'The machinery',
    where: 'Catalog tab',
    plain:
        'The list of every product the app knows about: what sockets it '
        'has, how much rack space it takes, what power it draws and what it '
        'costs.',
    keywords: [
      'catalog',
      'library',
      'device',
      'av_devices',
      'part number',
      'sku',
      'import',
    ],
    body:
        'Every product the app knows: model, manufacturer, part number, '
        'category, connectors, rack units and clearance, power draw and heat, '
        'both prices, lead time, and how long it lasts.\n\n'
        'Entries can be imported in bulk, merged, retired and given a '
        'successor. A retired entry is never deleted - deleting it would '
        'silently strip the ports and the price from every room that already '
        'used it.\n\n'
        'The category is what the base cost card and the package rules both '
        'match on, so it is worth keeping tidy.',
  ),
  HelpTopic(
    title: 'The flow rules builder',
    section: 'The machinery',
    where: 'Flow Rules tab',
    plain:
        'Sets the habits the app follows when it wires a room for you: '
        'which source goes where, and what a typical room includes.',
    keywords: [
      'flow rules',
      'av_flow_rules',
      'rule',
      'extender',
      'usb switcher',
      'converter',
      'vga',
      'usb-c',
      'source',
      'destination',
      'auto draw',
    ],
    body:
        'How a room turns into a drawing. A rule says which box a config key '
        'means, what goes between two ends that do not match, and what hangs '
        'off a USB switcher.\n\n'
        'The extenders family covers both reasons a run needs a box in the '
        'middle. Distance is the old one - a twisted-pair output lands on a '
        'receiver at the display. FORMAT is the other: a VGA plate on an HDMI '
        'input is a VGA to HDMI converter, a USB-C plate is a USB-C HD 101, '
        'and the same goes for DisplayPort and SDI. Two ends that do not '
        'match and have no rule between them are reported rather than joined '
        'by a lead nobody can buy - so the gap shows up on Draw the routing '
        'from config instead of in an estimate that is short a box.\n\n'
        'The families are: source boxes, source devices, display outputs, '
        'destination boxes, capture, extenders, USB switchers, the expansion '
        'bus and outlet names. Adding a kind of source the app has never heard '
        'of is a rule, not a build.\n\n'
        'A destination box can also say what it is NOT drawn alongside. The '
        'room\'s speakers are the reason: in a room with no audio processor '
        'the amplifier is inside the switcher and the run really is a lead out '
        'to the speakers, and in a room with one the program audio never leaves '
        'the pair as analog. So that rule reads "speakers, unless this room '
        'has a DSP" rather than being a condition buried in the code.\n\n'
        'WHICH SPEAKERS follows the amplifier, and there is a rule for each. '
        'An MA build puts out a 70 volt line, which is a distributed run in '
        'the ceiling; an SA build is low impedance, which is a pair on the '
        'wall either side of the screen. The output the number lands on says '
        'which, and both rules name a real model, so the box arrives priced '
        'rather than as a placeholder. A room fitted with something else is '
        'one field on the box, and a shop that hangs its pairs somewhere else '
        'is one edit to the rule.\n\n'
        'A box the drawing already has is never drawn twice, however it has '
        'since been renamed or re-modelled, and one you delete on purpose '
        'stays deleted. So does a RUN you delete: the drawing knowing '
        'something the config does not - a converter patched in by hand - is '
        'the usual reason for deleting one, and putting it back beside the '
        'run that replaced it helps nobody. Place all from config and '
        'Recreate from config are the two ways of asking for all of it '
        'again.',
  ),
  HelpTopic(
    title: 'The schema editor',
    section: 'The machinery',
    where: 'Schema tab',
    plain:
        'Edits the questions the setup wizard asks and the settings a room '
        'is allowed to hold. For whoever maintains the app own vocabulary.',
    keywords: [
      'schema',
      'ui_schema',
      'label',
      'field',
      'dropdown',
      'device family',
      'key',
    ],
    body:
        'How each config key looks on screen: its label, its description, '
        'whether it is a dropdown, a switch or free text, and which device '
        'families exist at all.\n\n'
        'If the app calls a field by a name your team does not use, this is '
        'where that is fixed.',
  ),
  HelpTopic(
    title: 'Product manuals, in the app',
    section: 'The machinery',
    where: 'Anywhere a document is attached: Devices, Deliveries, Plans, '
        'Responsibilities and the quote pages',
    plain:
        'Opens a PDF - a product manual, a quote, a delivery note, an '
        'architect drawing - in a window inside the app, so looking something '
        'up does not mean leaving what you were doing.',
    keywords: [
      'pdf',
      'manual',
      'datasheet',
      'document',
      'viewer',
      'attachment',
      'drawing',
      'quote',
    ],
    body:
        'Documents are attached to the thing they belong to rather than kept '
        'in a folder somebody has to know about: the manual against the '
        'device, the acknowledgement against the purchase order, the '
        'architect sheet against the building.\n\n'
        'What the app can draw itself - PDFs and the ordinary image formats - '
        'opens in a window here, with the page you were on remembered. '
        'Anything else is handed to the machine own opener, because a viewer '
        'that half-renders a drawing is worse than the program that was '
        'written to.\n\n'
        'The file is a REFERENCE, not a copy. It stays where it is on disk, '
        'so a manual replaced with a newer revision is newer everywhere it is '
        'attached, and moving the folder it lives in is what breaks the link '
        'rather than editing the document.',
  ),
  HelpTopic(
    title: 'Undo and redo',
    section: 'The machinery',
    where: 'The toolbar, on every document',
    plain:
        'Takes back the last thing you did, and puts it back again if you '
        'change your mind.',
    keywords: ['undo', 'redo', 'ctrl z', 'mistake', 'history', 'revert'],
    body:
        'Sixty steps deep on every document the app edits - the room, the job, '
        'the campus assembly, the catalog. Each step is labeled with what it '
        'was, so what you are about to undo is something you can read rather '
        'than guess at.\n\n'
        'Typing is settled into one step rather than one per keystroke; '
        'discrete presses like adding or removing a row are each their own '
        'step.',
  ),
  HelpTopic(
    title: 'Theme, contrast and print mode',
    section: 'The machinery',
    where: 'Your profile → Appearance',
    plain:
        'Light or dark, higher contrast for a bright room, and a plain mode '
        'that survives being printed or put through a projector.',
    keywords: [
      'theme',
      'dark',
      'light',
      'color',
      'color',
      'contrast',
      'accessibility',
      'print',
      'legible',
    ],
    body:
        'Themes and accents, with every color on every screen checked against '
        'the surface it is actually drawn on rather than against the one the '
        'scheme assumes. That is why a chip on an error card and the same chip '
        'on a normal card are not always the same ink.\n\n'
        'Print mode drops the drawing onto white for a document that gets '
        'printed or pasted, whatever theme you work in.',
  ),
  HelpTopic(
    title: 'Recovery and autosave',
    section: 'The machinery',
    where: 'Automatic, with a prompt on next launch',
    plain:
        'The app keeps a live working copy as you go, so a crash or a power '
        'cut does not cost you the afternoon.',
    keywords: ['autosave', 'recover', 'crash', 'backup', 'lost work'],
    body:
        'Work in progress is saved beside the document as you go. If the app '
        'closes without saving, the next launch offers what it found rather '
        'than restoring it silently - the file on disk is the one you chose to '
        'write, and overwriting it without asking is not something a tool gets '
        'to do.',
  ),
  HelpTopic(
    title: 'Installing a new version',
    section: 'The machinery',
    where: 'Notice in the bottom-right corner, or App Config → App Updates',
    plain:
        'When a newer version of the app is published, a small notice offers '
        'it. Nothing changes until you press Update, and your files and '
        'settings are kept.',
    keywords: [
      'update',
      'upgrade',
      'new version',
      'install',
      'release',
      'program_releases',
      'release folder',
      'folder',
      'shortcut',
      'desktop shortcut',
      'start menu',
    ],
    body:
        'The app looks in the Program_Releases folder on the CTS file share when '
        'it starts and every 30 minutes after, for a room_config_builder zip '
        'whose program is a newer version than the one running. It only ever '
        'offers: Later hides the notice, and App Config → App Updates can still '
        'install it afterwards.\n\n'
        'Update, then Close and Update, copies the release to this computer and '
        'asks about unsaved work exactly as closing the window does. The app '
        'then closes, its program files (the .exe, the .dll files and the data '
        'folder) are replaced, and it opens again on the new version. The '
        'config.json, the catalog, pricing and every other file beside the app '
        'are left as they are; a file the release adds that this copy does not '
        'have yet is copied in. If anything fails part-way, the old version is '
        'put back and the next start says why.\n\n'
        'App Config -> App Updates also sets WHICH folder is watched. Type or '
        'paste a path, or press Browse, then Save - for trying a build out of '
        'a test folder before it goes on the share. The line under the box '
        'says whether the folder can be seen from this computer, the choice is '
        'remembered and survives an update, and Use default folder puts it '
        'back.\n\n'
        'Shortcuts: after Update, the "Update to version …?" notice offers Add '
        'a Desktop shortcut and Add a Start menu shortcut for any the app does '
        'not have yet. Tick the ones you want before Close and Update; nothing '
        'is added unless you do. App Config -> App Updates -> Shortcuts adds '
        'them at any time. They are named Room Config Builder and go in your '
        'own Desktop and Start menu, and one that cannot be made never stops '
        'the update.',
  ),
  HelpTopic(
    title: 'Editing together',
    section: 'The machinery',
    where: 'The banner under the toolbar, on a room, the Project tab or the '
        'Catalog tab',
    plain:
        'Several people can have the same room, project or catalog open from '
        'a shared folder. Their Windows user names show on the banner, and '
        'when one of them saves you are offered their changes to merge.',
    keywords: [
      'shared',
      'share',
      'multiple users',
      'collaborate',
      'who is editing',
      'lock',
      'merge',
      'conflict',
      'onedrive',
      'network drive',
      'username',
    ],
    body:
        'While a document is open the app keeps a small note in a ".editing" '
        'folder beside it saying you have it open, and refreshes it every few '
        'seconds. Everybody else\'s copy reads those notes: each person shows '
        'on the banner as a colored circle with their initials and their '
        'Windows sign-in name. A pencil on the circle means they have changes '
        'they have not saved yet.\n\n'
        'When somebody else saves, a "<name> saved - Merge" button appears. '
        'Merge brings their changes into your copy now. Anything only one of '
        'you changed goes in without asking; a field you BOTH changed is '
        'listed with your value and theirs, and you pick which to keep.\n\n'
        'Save does the same merge on its own before it writes, so the second '
        'person to press Save never erases the first person\'s work. Lists '
        'are merged row by row - two people adding rooms, budget lines or '
        'vendors both keep theirs.\n\n'
        'The files stay ordinary JSON, which is what makes this work on any '
        'shared or synced folder with no server. It can be turned off in App '
        'Config.',
  ),
  HelpTopic(
    title: 'Keyboard shortcuts for saving',
    section: 'The machinery',
    where: 'Anywhere',
    plain:
        'Ctrl+S saves what you are working on, Ctrl+Shift+S saves everything '
        'that is open, Ctrl+Alt+S is Save As.',
    keywords: ['ctrl s', 'shortcut', 'keyboard', 'save all', 'save as',
      'ctrl shift s'],
    body:
        'Ctrl+S saves the document the tab you are on belongs to - the room, '
        'the project or the catalog. Ctrl+Shift+S is Save All: the room and '
        'the project together, whichever of them have unsaved changes. '
        'Ctrl+Alt+S is Save As, for the room or the project.',
  ),
  HelpTopic(
    title: 'Find on page',
    section: 'The machinery',
    where: 'Anywhere',
    plain:
        'Ctrl+F opens a find bar that highlights a word everywhere it shows '
        'on the page and jumps to each one.',
    keywords: ['ctrl f', 'find', 'search', 'search page', 'look for',
      'keyword', 'f3'],
    body:
        'Type in the bar at the top right. Every match on screen is '
        'highlighted and the current one is scrolled into view. Enter or F3 '
        'goes to the next match, Shift+Enter or Shift+F3 to the one before, '
        'and Esc closes the bar.\n\n'
        'It searches the whole page you are on, long lists and tables '
        'included, down to the last row. A tab you are not on is not '
        'searched.',
  ),
];
