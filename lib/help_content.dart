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
        'in, how it\'s wired, what it costs, and when it\'ll need '
        'replacing. That works for one room, a whole building, or every '
        'building on campus.',
    keywords: ['overview', 'intro', 'getting started', 'what is this'],
    body:
        'You describe a room once (what\'s in it, what plugs into what, when '
        'it went in) and the app writes the processor\'s config.json from '
        'that. Everything else is drawn off the same description.\n\n'
        'From one room you get a control schematic, an AV signal flow, rack '
        'elevations, a floor plan, a cable schedule and a priced estimate. '
        'A folder of rooms gives you a building: a master parts list, '
        'buying packages, purchase orders, a delivery log and a refresh plan. '
        'A folder of buildings gives you an estate.\n\n'
        'You never type anything twice. Change a model on the drawing and '
        'the quote, the rack, the cable schedule and the twenty-year plan '
        'all change with it. All five are readings of one description, so '
        'there\'s nothing to keep in step.',
  ),
  HelpTopic(
    title: 'Getting back to a file you had open',
    section: 'Start here',
    where: 'Open Recent, beside Open in the title bar - and the start screen',
    plain:
        'The app remembers the last ten rooms, the last ten jobs and the last '
        'ten campuses you opened or saved. Getting back to one is a click, '
        'not a hunt through folders.',
    keywords: [
      'recent',
      'open recent',
      'history',
      'last opened',
      'reopen',
      'start screen',
    ],
    body:
        'There are three lists, not one. Rooms, jobs and campuses all live as '
        '.json files in the same folders, and a mixed list of thirty is one '
        'you have to read instead of glance at. So each kind keeps its own '
        'ten, headed and in order. The job you were quoting on Friday and the '
        'room you were drawing on Friday sit on two different short '
        'lists.\n\n'
        'Every open counts, not only the ones that went through the file '
        'dialog. A room you reached from the Project tab lands on the list '
        'the same way as one you picked by hand.\n\n'
        'Saving counts too, because half the documents here never get opened '
        'at all. A room comes out of the wizard, a job out of New Project, '
        'an estate out of a list you put together by hand. Each one goes on '
        'the list the first time it\'s written, and Save As moves the entry '
        'to the file you\'re now working from. The one exception is Save All '
        'to a room folder. That walks every room of the job for you, and '
        'nine rooms swept through in one press would push a week of real work '
        'off the list, so that walk isn\'t recorded.\n\n'
        'An entry is a pointer, never a copy. Choosing one re-reads the file '
        'off disk exactly as Open would, with the same conversion check and '
        'the same drawings beside it. If somebody else has edited the room '
        'since, you\'ll see it as it stands now.\n\n'
        'A file that\'s been moved, renamed or archived stays on the list, '
        'struck through. Choose it and the app offers to drop the line '
        'instead of pretending it opened. Clear the list forgets all of them '
        'and doesn\'t touch any file. The lists are kept in app_config.json '
        'with every other setting on this machine, so they survive an update.',
  ),
  HelpTopic(
    title: "What's new and the app version",
    section: 'Start here',
    where: "Help - What's new, at the top of the list",
    plain:
        'Which version of the app you\'re running, and a list of what\'s '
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
        'shared files instead of inside each job, so everybody works off the '
        'same numbers. Point the app at a shared drive once and the whole '
        'team stays in step.',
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
        'Almost nothing about your rooms is compiled into the program. It '
        'lives in plain JSON files beside it, and each one has an editor in '
        'the app.\n\n'
        'ui_schema.json decides how each config key looks on screen: its '
        'label, its description, whether it\'s a dropdown or a switch. You '
        'edit it on the Schema tab.\n\n'
        'av_flow_rules.json decides how a room turns into a drawing: which '
        'box a config key means, and what goes between two ends that don\'t '
        'match. You edit it on the Flow Rules tab.\n\n'
        'av_devices.json is the equipment catalog, with connectors, rack '
        'units, power draw, price and life. You edit it on the Catalog '
        'tab.\n\n'
        'base_costs.json and labor_rates.json are what the estimate falls back '
        'to when nobody\'s chosen a model yet. You edit them from the Cost '
        'tab.\n\n'
        'delivery_locations.json holds the docks kit gets dropped at and the '
        'rooms gear is held in. You edit it from App Config, and it\'s '
        'offered on every delivery.\n\n'
        'vendor_list.json is the companies the shop asks to quote. You edit '
        'it from App Config, and every new job starts with them on its '
        'Quotes tab.\n\n'
        'If the app does something you don\'t want, the fix is usually a rule '
        'or a schema entry. You rarely need a new build.',
  ),
  HelpTopic(
    title: 'Pricing tier - list or education',
    section: 'Start here',
    where: 'App Config tab → Pricing',
    plain:
        'Switches every price in the app between the manufacturer\'s list '
        'price and the discounted education price. Pick the one your '
        'institution actually pays and every estimate follows.',
    keywords: ['msrp', 'list price', 'education', 'edu', 'tier', 'discount'],
    body:
        'Every price in this app comes at two tiers: MSRP (list) and the '
        'education / institutional price. Whichever you pick here is the one '
        'every estimate, every replacement figure and every report is quoted '
        'at.\n\n'
        'If a catalog entry or a base cost card has only one of the two '
        'figures filled in, it falls back to the other instead of reading as '
        'free, and it says it fell back. That\'s on purpose. A missing price '
        'is a gap somebody has to close, and costing it at nothing hides it.',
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
        'A room you\'re pricing before anyone programs it. You only see the '
        'tabs you need to draw and price it until you convert it.',
    keywords: [
      'estimate only',
      'av only',
      'budget',
      'convert',
      'programmed room',
      'hidden tabs',
    ],
    body:
        'Choose "Not yet - estimate only" when you create a room. The Wizard, '
        'Devices, System and Raw JSON tabs are hidden. The Cost tab, the '
        'schematic, the AV flow, the floor plan, cabling and racks all work '
        'as normal. You set the building and room number at the top of the '
        'Cost tab.\n\n'
        'When the room\'s ready to be programmed, press Convert to programmed '
        'room on the Cost tab. The hidden tabs come back and the Wizard '
        'opens. If the drawing has devices with no control block yet, you '
        'can build them from the drawing in the same step.\n\n'
        'An estimate starts empty. The template\'s devices are left out and '
        'nothing\'s drawn automatically (no PC, document camera or '
        'receivers), so every item is one you picked. Recreate from config on '
        'the AV flow will still draw from the config if you ask it to.\n\n'
        'Rooms saved as "AV only" by earlier versions open as estimates.',
  ),
  HelpTopic(
    title: 'Building a room from a preset',
    section: 'The room',
    where: 'Wizard tab',
    plain:
        'Most rooms are the same handful of designs over and over. Pick the '
        'type of room you\'re building and the app fills in the usual '
        'equipment, wiring and labeling, ready for you to adjust.',
    keywords: ['new room', 'preset', 'template', 'start', 'wizard'],
    body:
        'The wizard walks through the settings a room actually needs, in the '
        'order you\'d think about them, and writes the config.json at the '
        'end. Presets are whole starting points, like an active learning room '
        'or a standard classroom, that you edit instead of building from '
        'nothing.\n\n'
        'Everything the wizard writes can be edited afterwards on the '
        'ordinary tabs. It\'s a faster start, not a separate kind of room.',
  ),
  HelpTopic(
    title: 'Opening and converting an older config',
    section: 'The room',
    where: 'Open, from the title bar',
    plain:
        'Opens a room file made by an older version of the app and brings '
        'it up to date. Nothing\'s thrown away, and you see what changed '
        'before you keep it.',
    keywords: ['load', 'legacy', 'key map', 'migrate', 'convert', 'old file'],
    body:
        'A config written against an older key set is translated on load '
        'using key_map.json, and you get to see what was translated. The '
        'Conversion preview lists every key that changed name, so you know '
        'what the app did before you save over anything.\n\n'
        'Keys the app doesn\'t recognize are kept, not dropped. A room can '
        'carry settings this app has never heard of and still round-trip '
        'through it unharmed.',
  ),
  HelpTopic(
    title: 'Devices in a room, and their drivers',
    section: 'The room',
    where: 'Devices tab',
    plain:
        'Every piece of equipment in the room, and the small piece of '
        'software the control system needs to talk to it. Equipment with no '
        'driver is flagged, because it won\'t work until somebody supplies '
        'one.',
    keywords: ['driver', 'module', 'python', 'control', 'model'],
    body:
        'Each device in the room has a model and, if something drives it, a '
        'python module. When the two disagree (say a model got swapped and '
        'the driver didn\'t follow), the app tells you instead of writing a '
        'config that won\'t commission.\n\n'
        'Some equipment is never driven by anything: a USB capture stick, a '
        'passive splitter, a wall plate. Those are marked on the catalog '
        'entry, not on each room, so the control-gap report stops nagging '
        'about something that can never be fixed.',
  ),
  HelpTopic(
    title: 'Converting an Extron driver to a python module, and back',
    section: 'The room',
    where: 'Devices tab → Convert driver... (beside Pick .py File); Windows '
        'and Mac',
    plain:
        'Turns an Extron driver file (.pkp) into a python module this app '
        'can use, with its manual as a PDF. It can also make a new driver '
        'from a .pkp with your edited copy of its own script.',
    keywords: [
      'pkp', 'convert', 'driver', 'global configurator', 'gc', 'controlscript',
      'module', 'comm sheet', 'command sheet', 'pdf', 'qualifier',
    ],
    body:
        'You need Python 3.9 or later on the computer (python.org; on Windows '
        'tick "Add python.exe to PATH").\n\n'
        'Going from .pkp to a python module: pick the .pkp. The module goes '
        'to the Python Modules folder, and its command sheet PDF goes to the '
        'Documentation folder under the module\'s name, so the Module manual '
        'button opens it. The sheet is laid out like the ones Extron ships '
        'with its modules: the connection classes with examples, then each '
        'Set and status command with its values, qualifier keys and qualifier '
        'values, and an example call. The comm sheet the driver carries, with '
        'its wiring and notes, is saved beside it as '
        '<module>_comm_sheet.pdf. You can change either folder first. Use for '
        'this device then puts the new module on the device. The log lists '
        'what the conversion couldn\'t carry over, so read it before the '
        'module goes on a processor.\n\n'
        'Going from a driver script back to .pkp: a .pkp runs Global '
        'Configurator\'s own kind of script (a BaseDriver class for each '
        'model), not a ControlScript module, so you can\'t put a module back '
        'in. Pick the original .pkp, then Save its script to edit... saves '
        'that script. Edit it, and pick it as the edited driver script. The '
        'new driver is a copy of the original with your script in it, and '
        'the original isn\'t changed. It gets a driver number that isn\'t '
        'used in its folder or in Global Configurator\'s library (for example '
        'extr_17_90001_v1_0_0.pkp). Every model name ends with the word you '
        'give (Custom unless you change it) and is set to version 1.0, so it '
        'never replaces an installed driver or gets mistaken for one. Each '
        'build takes the next number. It goes beside the original, or in '
        'Documents when the original is in the driver library; Change... '
        'picks another folder. The result is checked, and its manual PDF is '
        'saved beside it. To try it, close Global Configurator, back up '
        'DataFile.dat and DriverLookup.dat in its driver library, copy the '
        'driver in, and start it again.\n\n'
        'Nothing\'s replaced without asking, and a copy of each replaced file '
        'is kept in driver_backups in the app\'s own folder.',
  ),
  HelpTopic(
    title: 'Manuals, and finding the missing ones',
    section: 'The room',
    where: 'Devices tab → Manuals (beside the device tabs); one device: '
        'Devices tab → Device manuals',
    plain:
        'There are two kinds of manual. Device manuals are the equipment '
        'maker\'s own guides, and module manuals explain the control driver '
        'for that equipment. The Manuals window lists both and shows which '
        'ones are missing.',
    keywords: [
      'manual', 'manuals', 'missing manual', 'user guide', 'setup guide',
      'pdf', 'documentation', 'module manual', 'driver manual', 'spec',
    ],
    body:
        'Device manuals come from the Manuals catalog that the CTS Dashboard '
        'also reads. App Config → Manuals Folder says where it is. Leave it '
        'blank for the dashboard share, or press "Use the git folder" to read '
        'a clone of the Manuals repo instead. A model is matched however '
        'it\'s spelled (TR311, AVer TR311 and AVER - TR311 are the same '
        'camera).\n\n'
        'Module manuals are the PDF for each python driver: <module name>.pdf '
        'in App Config → Documentation Path. The Module manual button on a '
        'device opens it.\n\n'
        'The Manuals window has three tabs. This room lists every device in '
        'the open config with its manuals. Device manuals lists every model '
        'the drivers support and says which have no manual in the catalog. '
        'Module manuals lists every python driver and the file name its '
        'missing manual should be saved under. "Missing only" hides the ones '
        'that are fine, and "Copy missing list" puts the gaps on the '
        'clipboard as a table that pastes into Excel.\n\n'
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
        'How many seconds a screen or camera needs before it\'s usable, and '
        'how long the startup and shutdown animation on the panel runs. Set '
        'these when the equipment in your room is slower or faster than its '
        'driver says.',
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
        'kind of device takes to warm up and cool down. That\'s a number for '
        'a family of products. It isn\'t a measurement of the one hanging in '
        'this room. A lamp projector near the end of its life is slower than '
        'the datasheet, and a laser panel is usually faster. Correcting '
        'either used to mean editing a driver that the next module refresh '
        'would write over.\n\n'
        'So each projector, display and camera can name its own. The '
        'processor asks the room first, then the driver, and only falls back '
        'to a built-in figure when neither says anything. A room nobody has '
        'touched behaves exactly as it did before.\n\n'
        'Leave them blank unless the room needs correcting. Blank means ask '
        'the driver. Zero is a real answer that means no wait at all, so '
        'clear the field with the trash button instead of typing 0.\n\n'
        'When a whole product line is wrong, not one unit, the correction can '
        'go in the driver\'s own defaults instead. Edit module default '
        'settings offers warm_up_time and cool_down_time on a projector, '
        'display or camera driver, and every room that picks one of its '
        'models gets that number written in. The editor shows the driver\'s '
        'own WarmUpTime and CoolDownTime beside them, which is the figure '
        'you\'d be overriding. Leave them out where that figure is right. A '
        'default that only repeats it pins every room to today\'s number, and '
        'those rooms stop following the driver when it\'s corrected.\n\n'
        'The whole room has a pair of its own on System Settings: how long '
        'the loading bar runs at startup and at shutdown. Left blank, the '
        'processor works it out from the room\'s projectors, never less than '
        'five seconds, and capped at ten for startup and twenty for shutdown. '
        'That cap is the reason to set one. A room whose projector really '
        'takes twenty-five seconds was being held to ten, which dropped the '
        'user onto a live panel in front of a screen that hadn\'t lit yet. A '
        'number here is used as it stands, cap and all.\n\n'
        'None of this is the power schedule. The times the room brings itself '
        'up in the morning and shuts itself down at night are written by the '
        'processor as the schedule shifts, and they\'re shown on the same '
        'page for reference only.',
  ),
  HelpTopic(
    title: 'Which camera pages a camera gets, and how fast it moves',
    section: 'The room',
    where: 'Devices tab (per camera) and Edit module default settings (every '
        'room that picks a model)',
    plain:
        'The touch panel has one set of camera pages for a tracking camera and '
        'another for a plain pan-tilt-zoom camera. These settings pick which '
        'set each camera uses, and how fast it moves at each step of its '
        'speed button.',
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
        'The pages. The panel carries two complete sets of camera pages. The '
        'presenter set is built around a tracking camera: auto and manual '
        'tracking, tracking size, switch presenter. The audience set is a '
        'plain PTZ page with focus, PIP and the Cam570 tracking modes. '
        'camera_pages says which set controls a camera, presenter or '
        'audience, whichever slot it\'s in. A PTZOptics on CAMERADEVICE_1 '
        'belongs on the audience pages, because the presenter pages would '
        'give it a page of tracking buttons it can\'t answer. Only the '
        'control pages move. The slot keeps its own nav button, power button, '
        'power prompts and connection label.\n\n'
        'There\'s one set of each, so two cameras can\'t share one. If both '
        'ask for the same set, the one that asked for it explicitly in the '
        'room keeps it, the other gets the remaining set, and the processor '
        'logs an error.\n\n'
        'The speed. ptz_speeds is seven pan/tilt speeds, slowest to fastest, '
        'one per step of the speed button (1x to 7x), written as numbers '
        'separated by commas: 3,5,7,9,11,13,15. The range depends on the '
        'camera. A CAM570 accepts 0-15, a TR311 1-24, and a PTZOptics 24 '
        'across but only 20 up and down. The same number goes out for pan and '
        'tilt, so the fastest one has to fit inside both or the driver '
        'refuses it. ptz_default_speed is the step (1-7) the button starts on '
        'and goes back to when the camera is reset.\n\n'
        'Where the answer comes from. All three are in each camera driver\'s '
        'own defaults, so picking a model writes them into the room. When a '
        'whole line of cameras is wrong, set them there, in Edit module '
        'default settings. For one room, change them on the Devices tab. Left '
        'blank, the processor asks the driver. If the driver has nothing to '
        'say, it falls back to the old behavior: camera 1 on the presenter '
        'pages and camera 2 on the audience pages, each with that page\'s '
        'speed scale (presenter starting at 3x, audience at 7x). A value the '
        'processor can\'t read is logged and ignored, and the room carries '
        'on.',
  ),
  HelpTopic(
    title: 'A driver that lists no models',
    section: 'The room',
    where: 'Devices tab, beside the module box, and App Config → Python '
        'Modules Path',
    plain:
        'A driver file can carry a short description of itself: which '
        'products it drives, and how they\'re reached. Without one it still '
        'loads, but none of its equipment shows up in the Model list, so it '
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
        'it drives, what kind of equipment they are, and how the box is '
        'reached: the port, the protocol, the poll, the panel object names. '
        'The Model list comes from that block. So does what a device gets '
        'filled in with when you pick a model, and what "check module '
        'defaults" measures a room against.\n\n'
        'A driver without one fails silently. It loads, it answers, and its '
        'products just never appear anywhere, which looks exactly like the '
        'app not supporting them. The editor lists every driver the app has '
        'read and marks the ones with no block.\n\n'
        'The folder those drivers come from is named at the top of the '
        'editor, and you can change it there. It\'s the same Python Modules '
        'Path App Config carries, so the whole app follows it. A short list, '
        'or a driver that isn\'t in it at all, usually means the app is '
        'reading the wrong folder, not that a driver has no block.\n\n'
        'Read the file fills the form in from what the driver actually says '
        'about itself: the models from its own model list, and the baud '
        'rate, protocol and connection styles from the wrapper classes at the '
        'bottom of it. Anything you\'ve already typed in is left alone.\n\n'
        'One thing a driver can never tell you is its network port. Every '
        'driver is told which port to use and none declares one, so the port '
        'is left blank and has to come off the manufacturer\'s communication '
        'sheet. The other blanks are site facts (an address, a COM port, a '
        'password), and they\'re left for the room on purpose.\n\n'
        'You see the exact python before anything\'s written. Only that one '
        'block in the file is touched, and the whole folder is read again '
        'afterwards so the Model list sees the file as it is now.',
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
        'You walk the space, list the gear, draw a rack and put a number on '
        'it. Now you\'ve got a full diagram and a priced estimate and no '
        'control setup at all. Building the control side used to mean '
        'entering every device again by hand.\n\n'
        'This creates one control block per device on the drawing, in the '
        'right family, with the same defaults the Setup Wizard writes. '
        'They\'re named in order per family ("Projector 1", "Projector 2"), '
        'not from whatever was typed on the canvas. The box on the drawing '
        'and the block become one device, and the cables come with it.\n\n'
        'You see everything before anything\'s written, with two things '
        'called out. First, equipment no driver claims. It\'s created with '
        'the driver left blank instead of guessed, so it stays on every '
        'missing-driver list until somebody answers it. Second, equipment '
        'that fits no device family. That usually means a speaker or a wall '
        'plate that never had a control block, though a projector on that '
        'list means its catalog category needs fixing.\n\n'
        'Nothing\'s destructive. Blocks that already exist are left alone, '
        'and the counts per family go up instead of being reset.',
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
        'sends the exact file it just showed you. There\'s no separate export '
        'step and no second copy that can drift from what\'s on screen.',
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
        'This runs the template\'s own local_build.py, so it\'s the same build '
        'you\'d get from a terminal: base assets, the room\'s layout and '
        'files, only the device drivers the room uses (switch that off to '
        'copy every driver), and a check of every Python file against the '
        'room\'s processor, Pro or Pro xi. The template folder is found from '
        'the open room, or you pick it once.\n\n'
        'Each room builds into the template\'s dist folder. Rooms that pass '
        'are copied to the distribution folder when one is set. A room that '
        'fails its check isn\'t copied out, and the output says why. The '
        'build uses what\'s saved, so save the open room first.',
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
        'piece of equipment, and over what sort of connection. It\'s the '
        'drawing you hand to whoever has to fix the room later.',
    keywords: ['control', 'diagram', 'processor', 'topology'],
    body:
        'What talks to the processor and how: IP, serial, relay, IR. It\'s '
        'drawn from the config, not laid out by hand, so a device you add on '
        'the Devices tab shows up here without anybody redrawing '
        'anything.\n\n'
        '"Recreate from config" rebuilds the whole picture from the room as it '
        'stands now. Reach for it after a big edit.\n\n'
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
        'numbers already typed on the config. When two ends don\'t match (a '
        'display on the far side of a building, a USB device on the wrong '
        'side of a switcher), the flow rules decide what goes between them, '
        'and the routing report says what it chose and why.\n\n'
        'Rooms with no switcher, and rooms with a USB switcher hanging off the '
        'main one, both draw correctly. Those are the two shapes the rules '
        'spend most of their effort on.\n\n'
        'Where the rules get it wrong you can edit the drawing by hand, and '
        'what you moved survives a redraw.',
  ),
  HelpTopic(
    title: 'Rack elevations',
    section: 'The drawings',
    where: 'Racks tab',
    plain:
        'A front-on drawing of the equipment rack showing what sits on '
        'which shelf. It also warns you when things won\'t fit or will run '
        'too hot.',
    keywords: ['rack', 'ru', 'elevation', 'shelf', 'blank', 'vent'],
    body:
        'Every racked box on its rails, at the height the catalog gives it. '
        'You can drag boxes between rails and between racks.\n\n'
        'A catalog entry can also ask for clearance: rails it wants kept '
        'empty above or below, for an amplifier that vents upwards or a shelf '
        'whose lid opens. The rack shades those rails but still lets you drop '
        'something there. Whoever\'s standing in front of the frame knows '
        'things the catalog doesn\'t, and a tool that refuses a placement is '
        'a tool people stop recording placements in.',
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
        'hangs on, and you can set the mount\'s size, VESA range, tilt and '
        'load from the display\'s panel. The mount sits on the display\'s '
        'VESA holes and stands it off the wall by its own depth. A mount\'s '
        'panel picks the display it holds, or you can drag a mount onto a '
        'display. Its arm width and how far apart the arms go are checked '
        'against the display\'s holes.\n\n'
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
        'wall plates, the rack. Drop them onto the architect\'s drawing, or '
        'onto a blank sheet if there isn\'t one yet.',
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
        'buys, what it leaves off, and the Devices tab\'s devices, so you can '
        'lay out a room that has no estimate too. Opening the tab draws the '
        'AV Flow from the Devices tab if nothing is drawn yet.\n\n'
        'The cable schedule measures between the locations you define here, '
        'and the lifecycle report names a position by them. A box placed on '
        'the plan stops being "Display 2" and becomes "Display 2, north '
        'wall".\n\n'
        'Readable from on a selected screen or display checks a seat: click '
        'it on the plan or type a distance. It needs the sheet\'s scale, and '
        'if there isn\'t one it starts you setting it. '
        'How far an image reads depends on what\'s on it, using the same '
        'content types as the CTS dashboard: video and photos to 8 image '
        'heights, slides and large text 6, documents and web pages 5, '
        'spreadsheets and CAD 4, all within 60° either side of straight on. '
        'The plan shades where the content you picked reads, marks where each '
        'other type stops, and says which types a seat reads. Out to 8 image '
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
        'needs, worked out from the locations on the floor plan. Where the '
        'straight line is wrong, you can route a run by hand.\n\n'
        'The schedule prices itself off the catalog: a made-up lead of the '
        'right length where the catalog has one, and bulk cable where it '
        'doesn\'t. Cable colors are yours to set, and they travel with the '
        'drawing.',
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
        'typed on the line itself. A price the app had to guess is marked as '
        'an estimate and kept apart from the real ones. A typical price '
        'passed off as a quote is how a budget quietly goes wrong.',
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
        'Both are saved with the room, and both print on the PDF estimate: '
        'the scope of work near the top, the notes after the totals. A box '
        'left empty is left off the PDF and the screenshot.\n\n'
        'Typing in either one is a single undo step per run of keystrokes, '
        'like the other boxes on the Cost tab.\n\n'
        'A new estimate starts with the standard qualifications in the notes: '
        'that equipment costs are preliminary and may vary with final product '
        'selection, availability, shipping and tax; what the miscellaneous '
        'materials allowance covers; and that work beyond the scope described '
        'may cost more. Edit or delete them like any other text. They\'re '
        'only put in when the box is empty, so they never write over notes '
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
        'You set the logo and the name under "Prepared by" once, in your '
        'profile under Estimate PDF, with an optional contact line such as an '
        'email address. The logo can be a PNG or a JPEG. It prints in the top '
        'right corner of the first page, or the top left if you pick Left '
        'under Logo corner, and the Estimate title and room name move to the '
        'other side. The accent color for the headings, rules and total band '
        'can be one of the swatches or anything off the color wheel.\n\n'
        'The PDF lists equipment, rack hardware, cabling, labor and other '
        'items with their quantities and amounts, then the subtotal, fees, '
        'tax and total. Lines furnished by somebody else say so instead of '
        'showing an amount, and a line with no price yet shows TBD. Where the '
        'prices came from isn\'t printed. That\'s working information, not '
        'part of the quote.\n\n'
        'If the room is on the open project, the project name is printed too.\n\n'
        'Every page has "Estimate for" and the room (the building and room '
        'number) in its footer, so a page read on its own says which room it '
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
        'AV flow and room config draws the device on the AV flow and, if the '
        'processor drives it, adds its control block. In an estimate-only '
        'room the block waits until you convert the room.\n\n'
        'AV flow only draws the device and marks it as never part of the room '
        'config: a network switch, an owner-furnished display, a passive '
        'splitter. It\'s still cabled, racked and priced, and it\'s never '
        'flagged as missing from the config.\n\n'
        'Estimate only puts a priced line on the estimate without drawing it. '
        'A product the processor can\'t drive starts on this choice.',
  ),
  HelpTopic(
    title: 'Base costs - the category rate card',
    section: 'The money',
    where: 'Cost tab → Base costs',
    plain:
        'A typical price for each kind of equipment, used when a room has, '
        'say, a projector on the drawing but nobody\'s chosen which projector '
        'yet. That way an early budget still has a real number in it.',
    keywords: [
      'base cost',
      'rate card',
      'typical price',
      'category price',
      'fallback',
      'budget',
    ],
    body:
        'One typical unit price per kind of device, at both tiers. The '
        'estimate falls back to it when a room has a switcher on the diagram '
        'but no model chosen yet, and the refresh plan budgets a position at '
        'it when the catalog has no price for that model.\n\n'
        'A card can also record which product its figure was benchmarked on, '
        'and when. You set that under "Current models", on the campus, on a '
        'job\'s Lifecycle pane and in any room. A finance office can argue '
        'with a figure that has a model and a date behind it. Without them '
        'it\'s just a number.\n\n'
        '0 means "not set" and is reported as an unpriced line, not costed at '
        'nothing.',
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
        'assumes per kind of work. A role nobody has priced shows up as '
        'unfilled, not as free.',
  ),
  HelpTopic(
    title: 'Project labor',
    section: 'The money',
    where: 'Projects → Labor',
    plain:
        'Every room on the job with its labor cost, hours and the labor rates '
        'it\'s costed from, plus totals by job type and by who provides it.',
    keywords: ['labor', 'crew', 'hours', 'rate', 'department', 'contractor'],
    body:
        'Press the Labor figure at the top of a project, or the Labor tab. '
        'Each room opens to its crew lines. Below the rooms, the same hours '
        'are added up by job type (department / contractor) and by who '
        'provides them: paid by the job, our staff in kind, or another '
        'department. The workbook and the Google Sheet carry the same '
        'breakdown on their Labor tab. You edit crews on each room\'s Cost '
        'tab.',
  ),
  HelpTopic(
    title: 'Labor charges',
    section: 'The money',
    where: 'Cost tab → tag button → Charge to labor',
    plain:
        'Charge a line (lumber, say, or parts for a contractor) to one of the '
        'room crews, and choose whether those charges count in the total.',
    keywords: ['labor', 'charge', 'fee', 'lumber', 'contractor', 'department'],
    body:
        'Open the tag button on a line and pick a crew under Charge to labor. '
        'The line moves to the Labor charges section with the crew it goes '
        'with. The switch on that section counts the charges in the room '
        'total or leaves them out. On a project, the With labor charges chip '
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
        'page. Every building comes back when the project is reopened, and '
        'exports always cover the whole job. On Priorities and funding, type a '
        'Department for each room, and the tables under the budget split the '
        'money by building and by department.',
  ),
  HelpTopic(
    title: 'Spares',
    section: 'The money',
    where: 'Cost tab → Spares',
    plain:
        'Extra units bought along with the job, so a failure in two years '
        'doesn\'t leave the room waiting weeks for a replacement. They\'re '
        'priced separately so you can see the spend.',
    keywords: ['spare', 'attic stock', 'extra', 'shelf'],
    body:
        'Parts bought for the shelf, not for a position on the drawing. They '
        'keep their place on the quote and on the master parts list, and '
        'they\'re counted separately everywhere it matters. A spare isn\'t a '
        'room that\'s been done.',
  ),
  HelpTopic(
    title: 'Swapping a unit for another',
    section: 'The money',
    where: 'Cost tab → the swap control on a line',
    plain:
        'Quote a different product on a line without redrawing the room. '
        'It\'s for the like-for-like substitution you make when the first '
        'choice is unavailable or too expensive.',
    keywords: ['swap', 'substitute', 'change model', 'alternative'],
    body:
        'Quote a different part on a line without redrawing the room. The '
        'swap is recorded, so later you can still read what was originally '
        'specified and what was actually quoted.\n\n'
        'To change a product everywhere on a whole job at once, use the '
        'project-level swap on the Project tab.',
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
        'Each catalog device can have its spec sheet attached. They\'re kept '
        'in one shared folder, so everybody opens the same sheet.',
    keywords: ['spec sheet', 'datasheet', 'data sheet', 'pdf', 'cut sheet',
      'specification', 'shared folder'],
    body:
        'Set the Spec Sheet Folder once (Catalog tab or App Config) to a '
        'shared folder. Attach on a device copies the file into it as '
        '<maker>/<model>.pdf and stores the name relative to the folder. That '
        'way the catalog works whether the share is S:\\ on one desk or '
        '\\\\server\\av on the next.\n\n'
        'A file that\'s already in the folder under that naming is found '
        'without attaching it. A web address works too. PDFs open in the '
        'app\'s own viewer.',
  ),
  HelpTopic(
    title: 'What a project is',
    section: 'The job',
    where: 'Project tab',
    plain:
        'A job: one building, its rooms, its budget, and everything that '
        'has to be bought and delivered for it. Rooms are linked in, not '
        'copied, so editing a room updates the job too.',
    keywords: ['project', 'building', 'job', 'rollup'],
    body:
        'A building, quoted as one job: a list of rooms, everything they need '
        'merged into one parts list, and the packages, quotes, orders, '
        'deliveries, '
        'dates and refresh plan that go with it.\n\n'
        'The panes across the top are all views of the same job. Whichever '
        'one\'s open, the figure in the header is what the building costs.',
  ),
  HelpTopic(
    title: 'Rooms on a job',
    section: 'The job',
    where: 'Project tab → Rooms',
    plain:
        'Which rooms are on this job and what each one costs. You can list '
        'rooms nobody\'s designed yet with a name, a date and a rough figure, '
        'so the budget covers the whole building and not just the part '
        'somebody has drawn.',
    keywords: ['rooms', 'add room', 'alternate', 'included', 'line item'],
    body:
        'Which configs are on the job and what each one comes to. You can '
        'exclude a room from the rollup without removing it: two versions of '
        'one lecture hall, both priced, one chosen.\n\n'
        'Rooms that have never been through this app can be typed in as line '
        'items: a name, a date, a life and a figure. Most of an estate has '
        'never been drawn, and a refresh plan that only covers the rooms that '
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
        'the buying package it\'ll be quoted on.\n\n'
        'The Vendor column stays blank until that package is awarded. While '
        'it\'s out, three companies may be quoting the same lines, and naming '
        'one of them would be a guess. The moment a bid wins, every part in '
        'the package says who\'s supplying it.\n\n'
        'The chips across the top narrow the list: to one package, to the '
        'parts nothing has claimed, to the ones with no price, to the devices '
        'nothing can drive, to spares. The counts on those chips are the '
        'job\'s own to-do list. A building isn\'t ready to go out for quotes '
        'while anything\'s untagged or unpriced.\n\n'
        'You can select rows in bulk to set a lead time, or move many at once '
        'onto another package.',
  ),
  HelpTopic(
    title: 'Packages and the rules that fill them',
    section: 'The job',
    where: 'Project tab → Quotes',
    plain:
        'Splits the shopping list into batches that go to different '
        'suppliers, say screens from one and cabling from another. Rules '
        'decide which parts land in which batch, so you\'re not sorting '
        'hundreds of lines by hand.',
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
        'A package is a set of parts the job buys as one lot: it goes out as '
        'one quote request and comes back as one purchase order. Each one '
        'carries the manufacturers and categories it claims.\n\n'
        'A part joins the first package whose rules claim it. Manufacturer '
        'rules are checked before category rules, so on an Extron speaker an '
        'Extron rule beats "the reseller lot does speakers". Order matters: '
        'drag a package up its list to give it priority.\n\n'
        'Both rule boxes offer a tick-list built from what the job actually '
        'holds, with a count beside each, like "Display (18)" against "Screen '
        '(2)". Rules are matched exactly. Type "Extron Electronics" against a '
        'catalog that says "Extron" and you\'ve written a rule that claims '
        'nothing, and nothing tells you so. Ticking can\'t go wrong that way. '
        'The typed box is still there for a maker or category the job has no '
        'parts in yet.\n\n'
        'You can also pin any part to a package by hand from the Equipment '
        'list, and that beats every rule.\n\n'
        'The count chip on a package card ("19 lines, \$18,400") opens the '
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
        'That\'s all it is. A vendor claims no parts and holds no rules. What '
        'it\'s being asked to price belongs to the package that invited it. '
        'The same company can be bidding on three packages at once and have '
        'won none of them, which is perfectly normal for a job halfway '
        'through pricing.\n\n'
        'The line at the end of each row says where the company stands: '
        '"bidding 2, won 1". A vendor that lost every bid is still worth '
        'keeping a phone number for.\n\n'
        'Deleting a company takes its bids off every package and hands back '
        'any award it held. The purchase orders it won are left alone, '
        'because they record something that happened.',
  ),
  HelpTopic(
    title: 'Sending one package to several vendors',
    section: 'The job',
    where: 'Project tab → Quotes → Invite a vendor',
    plain:
        'Sends the same price request to several suppliers at once, so you '
        'can compare what comes back like for like.',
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
        'Open a package and invite as many vendors as you want prices from. '
        'Each one gets an identical copy of the request, with the same parts, '
        'the same terms and the same due date. Three vendors pricing three '
        'slightly different requests come back with three numbers nobody can '
        'compare.\n\n'
        'Sent is one action for the whole package, because that\'s how it '
        'happens: the file is written once and emailed to four companies in '
        'one sitting. A vendor you invite a week later gets a send date of '
        'their own, so a quote that arrived after the decision can be '
        'explained.\n\n'
        'Our own estimate is left off the sheet once more than one vendor is '
        'bidding. Handing every bidder the figure the job holds anchors all of '
        'them to it and collapses the spread that makes a competition worth '
        'running. A single-source package still shows it, because there the '
        'question is whether the line is right. The switch on the card '
        'overrides either way.\n\n'
        'Exporting the quote requests writes one file per bidder, named for '
        'the job, the package and the company, so you can read a folder of '
        'them without opening any.',
  ),
  HelpTopic(
    title: 'Comparing the quotes that come back',
    section: 'The job',
    where: 'Project tab → Quotes, and the Timeline',
    plain:
        'Puts the quotes side by side, line by line, so you can see who\'s '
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
        'Every vendor you asked is a row on the package card, cheapest first, '
        'against the figure the job holds for those lines. There are four '
        'columns, because four things decide an award and they\'d never been '
        'on one screen together: who, how much, how far off our number, and '
        'when they can deliver. A quote that\'s four hundred cheaper but lands '
        'three weeks after the deadline isn\'t a cheaper quote.\n\n'
        'The vendors who haven\'t answered are on the table too, at the '
        'bottom. Leaving them off would make a comparison of two look '
        'complete when four were asked. That\'s the state most worth seeing '
        'before you award, because a phone call can still fix it.\n\n'
        'A vendor who wrote back to say no is marked Declined. That\'s an '
        'answer, not silence. Without it the package never reads as fully '
        'quoted, and somebody chases a company that already replied.\n\n'
        'Recording a quote takes the date, the amount, the vendor\'s own quote '
        'number, what they promised, and the exclusions. "Excludes freight" '
        'is what makes two prices four hundred apart actually the same price. '
        'You attach the quote PDF in the same dialog, while you\'ve got it in '
        'front of you. Nothing\'s copied. The project stores where the file '
        'is, so moving the file changes what this opens.\n\n'
        'Recording a quote doesn\'t change any price on the job. The estimate '
        'stays what the parts say.\n\n'
        'The stage chip on a closed card says how far the round has got '
        '(Draft, Out, "2 of 4 in", Quoted, Awarded), so a list of six '
        'packages answers "which of these are we still waiting on" without '
        'opening any of them. The Timeline says the same thing, with the '
        'prices side by side and each quote one press away.',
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
        'Pick one PDF or several. Each one is read on this computer, line by '
        'line, and the app tells you whether the lines add up to the quote\'s '
        'own subtotal. Then it guesses the vendor (from the file name and the '
        'letterhead) and the package (the one that vendor still owes, or the '
        'one whose parts the quote matches most). You can change both before '
        'adding. A vendor on the job who wasn\'t asked gets invited, and you '
        'can type in a company that isn\'t on the job yet.\n\n'
        'Adding fills in the total and the quote number, links the PDF where '
        'it sits, and opens the check: parts left out, short or extra '
        'quantities, prices more than 10% off the estimate, and rows whose '
        'math is wrong. You can match any line to a part by hand.\n\n'
        'On a vendor\'s row, one button adds their PDF when there isn\'t one, '
        'or reads the one already attached. Once quotes are read, the package '
        'names the best bid like for like.\n\n'
        'When a quote won\'t add up, or is a scan with no text, "Read with '
        'AI" sends it to Azure OpenAI instead. It only does that when you '
        'press it.',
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
        'Pick as many quote PDFs as you like. You don\'t need a project open. '
        'Each one shows as a table of part number, description, quantity, unit '
        'price and extended price, with the quote\'s subtotal, tax, freight and '
        'total underneath.\n\n'
        'Every line has its own copy button, and you can select the text. '
        '"Copy all" copies the whole table with tabs between the columns, so '
        'it pastes into Excel as columns. "Save as..." writes an Excel '
        'workbook (one sheet per quote, with prices as numbers Excel can add '
        'up), a CSV, or plain text.\n\n'
        'If a project is open, "Add to the project..." files the quote you\'re '
        'looking at under a package and vendor, the same way Add quotes does.',
  ),
  HelpTopic(
    title: 'Awarding a package',
    section: 'The job',
    where: 'Project tab → Quotes → Award...',
    plain:
        'Records which supplier won a batch. From then on, every part in it '
        'says who\'s supplying it.',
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
        'Pick the winning bid and one action does four things. It raises the '
        'purchase order, points it at that vendor, puts every part in the '
        'package onto it, and gives those parts a supplier.\n\n'
        'That third step is the link from a PO number back to the equipment '
        'it bought. Before it existed, the first two got done and the third '
        'didn\'t. You ended up with a PO nobody could trace to any equipment, '
        'and nineteen parts showing on the timeline as things nobody had '
        'bought.\n\n'
        'The losing quotes stay on the package. That\'s the point of running '
        'a competition: six months later somebody will ask "why didn\'t we '
        'take the cheapest?", and you\'ll need an answer. The card shows which '
        'bid was lowest even when it didn\'t win. You can award above the '
        'lowest, and the history records it when you do.\n\n'
        'The parts default to the whole package, because that\'s almost always '
        'what a purchase order is. Want to award only half of one to a '
        'different vendor? Move those lines onto a package of their own '
        'first, then award each. One part belongs to one package, one PO and '
        'one delivery, and every color, filter and delivery link on the job '
        'depends on that.\n\n'
        'You attach the signed order here too, since this is when you have '
        'the PDF in hand. Un-awarding hands the package back to the '
        'competition and leaves the PO, the parts and every bid exactly as '
        'they were.',
  ),
  HelpTopic(
    title: 'Purchase orders and the delivery log',
    section: 'The job',
    where: 'Project tab → Deliveries',
    plain:
        'Tracks what\'s been ordered, what\'s actually turned up, and where '
        'it\'s being kept until it goes into the room.',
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
        'There\'s a row for each purchase order, showing what\'s on it and how '
        'much of that has arrived. Each PO can carry the order document '
        'itself: a PDF, a scan, or the vendor\'s acknowledgement as a .msg. '
        'The app opens what it can display itself and hands anything else to '
        'whatever program your computer uses for it.\n\n'
        'You log deliveries against a PO or as one-offs. Each delivery says '
        'where it went: a dock, an address, or general storage. Gear that\'s '
        'being held instead of installed is tracked as held, so "we have it, '
        'it\'s just not in the room yet" is a state the job can be in.\n\n'
        'Every PO number the job mentions anywhere (on a package, on a part, '
        'on an earlier delivery) is one click away in the PO boxes, so you '
        'don\'t have to retype it and risk a typo. When you add a row, the app '
        'also offers numbers the job knows about but has no row for yet. Pick '
        'a part that\'s already gone out on a PO and its number fills in for '
        'you from the order record. Type over it if the packing slip '
        'disagrees.\n\n'
        'You can log a whole load in one go. "Log several" ticks off '
        'everything that came together, and you enter where it went and the '
        'day it arrived once for all of them. Each row still keeps the PO '
        'that bought that part.\n\n'
        'Moving gear works the same way. Tick the rows that came off the dock '
        'together, press "Move these", and they all go to the same place on '
        'the same day. Each one keeps a signed note of where it moved from '
        'and to. See "Saved delivery locations".',
  ),
  HelpTopic(
    title: 'Saved delivery locations',
    section: 'The job',
    where: 'App Config tab -> Delivery locations, and every delivery log',
    plain:
        'The loading docks and store rooms you receive equipment at. You type '
        'them in once and pick from a list after that, so one store room '
        'doesn\'t end up spelled four ways across a year of deliveries.',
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
        'These are the docks where gear gets dropped off and the rooms where '
        'it waits. Set them up once and they\'re one click away on every '
        'delivery. A loading dock belongs to the estate, not to one job, and '
        'retyping "MLIB basement, rack 3" on every delivery is how one shelf '
        'ends up with four spellings that no filter can put back together.\n\n'
        'Each place has a name, what it\'s used for (deliveries, storage, or '
        'both), an address, and notes about the room itself. The name is what '
        'gets written onto a delivery. The address is looked up here, so you '
        'don\'t retype it on every row.\n\n'
        'They\'re kept in delivery_locations.json. Point the path at a shared '
        'drive and the whole shop logs deliveries against the same names. '
        'That\'s what lets a job answer "what\'s at Central Stores?"\n\n'
        'The list never restricts anything. You can still log a delivery to a '
        'place that isn\'t on it, because the delivery most worth writing down '
        'carefully is usually the one that went somewhere new.\n\n'
        'To move several lots at once, tick them in the delivery log and '
        'press "Move these". Every row you move keeps a signed note saying '
        'where it came from and where it went, so the log can still tell you '
        'where something was in March after it\'s been moved twice.',
  ),
  HelpTopic(
    title: 'The default vendor list',
    section: 'The job',
    where: 'App Config tab -> Default vendors, and Project tab -> Quotes',
    plain:
        'Your usual suppliers, kept in one place, so every new job starts '
        'with them already listed and you don\'t have to type them in again.',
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
        'These are the companies your shop asks for quotes. Set them up once '
        'and they\'re on every job without retyping. Who the department buys '
        'from belongs to the department, not to one building.\n\n'
        'Each company has a name, who a request goes to, and anything worth '
        'knowing about them: the account number, the terms, what they\'re '
        'slow on.\n\n'
        'They\'re kept in vendor_list.json. Point the path at a shared drive '
        'and everybody starts from the same directory. That\'s what stops one '
        'supplier getting spelled three ways across three quote '
        'comparisons.\n\n'
        'A new job arrives with them already on its Quotes tab. If a job '
        'started before a company was added, use "Add saved vendors" beside '
        'Add vendor on the same tab. It only offers what the job doesn\'t have '
        'yet. It opens the list and you tick the ones you want. A shop with '
        'nineteen suppliers on the share isn\'t asking eleven of them to quote '
        'a two-room refresh, and adding them all just to delete nine isn\'t a '
        'shortcut. "Tick all" is there for a job that\'s never been '
        'seeded.\n\n'
        'What lands on a job is a copy. Renaming a vendor there, or dropping '
        'the ones this job isn\'t using, changes nothing on the share. And '
        'changing the share doesn\'t rewrite a job that\'s already been '
        'quoted.',
  ),
  HelpTopic(
    title: 'The delivery timeline',
    section: 'The job',
    where: 'Project tab → Timeline',
    plain:
        'A calendar view of when equipment is due to arrive and when the work '
        'is booked, so you spot a clash before it turns into a problem on '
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
        'This shows when each part has to be bought, worked back from the day '
        'the building has to be finished and how long each part takes to '
        'arrive.\n\n'
        'Parts that need to arrive before the rest (screens, mounts, floor '
        'boxes, conduit) carry their own need-by date. That\'s why an order '
        'date can fall two months before a job whose deadline is in June.\n\n'
        'Read it as a list of days, not a list of parts. An order date is a '
        'trip to the purchasing office, and eleven parts sharing one date is '
        'one trip.\n\n'
        'Above the list, the whole job is drawn on one rail: today, the first '
        'order, each phase\'s on-site day, every order date as a dot, each '
        'package\'s quote round, and the delivery deadline. Nothing on it is '
        'new. It\'s the same schedule, seen from far enough away that it has '
        'a shape.',
  ),
  HelpTopic(
    title: 'Zooming the date rail',
    section: 'The job',
    where: 'Project tab → Timeline → the arrows on THE DATES card',
    plain:
        'Changes how much time the timeline shows at once, from a few weeks '
        'up to the whole job.',
    keywords: ['zoom', 'fit', 'multi year', 'rail', 'graph', 'scroll'],
    body:
        'Fitted, the rail shows the whole job. On a three-year refresh that\'s '
        'about four days per pixel, so every date in a two-week stretch lands '
        'on one dot. That\'s why it zooms, up to thirty-two times. At full '
        'zoom, three years of rail shows about six weeks in the frame.\n\n'
        'The readout between the arrows tells you how much of the job you\'re '
        'looking at: "3.0 yr", "9 mo", "6 wk". It isn\'t a percentage, because '
        'a stretch of time is what you actually want to know off a '
        'calendar.\n\n'
        'Zooming keeps the middle of the frame where it is instead of jumping '
        'back to the start. The fit button brings the whole job back from '
        'wherever you\'ve got to.',
  ),
  HelpTopic(
    title: 'Phases and tracks',
    section: 'The job',
    where: 'Project tab → Timeline → the phase strip',
    plain:
        'Splits a long job into stages, and into strands of work that run '
        'side by side, so the timeline reads as a plan instead of one very '
        'long bar.',
    keywords: ['phase', 'track', 'infrastructure', 'sequence', 'stage'],
    body:
        'A job is rarely one delivery. Infrastructure goes in while the walls '
        'are open, weeks before the rack shows up. So each phase has its own '
        'delivery date, and the parts on it are scheduled against that '
        'date.\n\n'
        'Here\'s what you\'re really checking: does the infrastructure order, '
        'going in months before the tech order, actually line up with when '
        'the walls close?',
  ),
  HelpTopic(
    title: 'The responsibility matrix',
    section: 'The job',
    where: 'Project tab → Responsibility',
    plain:
        'Who\'s doing what: which parts your team supplies and installs, and '
        'which the contractor or the department handles. It settles on paper '
        'the arguments that would otherwise happen on site.',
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
        'Who furnishes and who installs each line of scope, room by room. '
        'It\'s the document that settles "we thought you were pulling that '
        'conduit."\n\n'
        'Each party has its own color, the same one wherever its name '
        'appears, so you can see one contractor\'s share of the sheet without '
        'reading a cell. A line nobody has been named on reads NOBODY in the '
        'error color. A blank is exactly what this sheet is there to '
        'catch.\n\n'
        'Hover over any cell and the whole line lights up across the sheet, '
        'frozen room column included. The sheet zooms and fits, and each '
        'scope column can carry a cutsheet that opens in the app.\n\n'
        'It goes out two ways: a spreadsheet for the people who work from it, '
        'and a picture for the people who only need to see it.',
  ),
  HelpTopic(
    title: 'To-dos, notes and reminders on a job',
    section: 'The job',
    where: 'Project tab → To-do and Notes',
    plain:
        'Loose ends kept on the job itself instead of in somebody\'s notebook, '
        'so they don\'t vanish when that person is on leave.',
    keywords: ['todo', 'to do', 'note', 'reminder', 'ics', 'calendar', 'task'],
    body:
        'Open questions and decisions, recorded against the job. Notes are '
        'signed and dated for you, so who said what, and when, is still there '
        'after the person who said it moves on.\n\n'
        'You can export order dates as an ICS calendar: one all-day event per '
        'order date, with an alarm a week before. That\'s because the purchase '
        'order gets raised by somebody who lives in Outlook and will never '
        'open this app.',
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
        'Every edit to the job, filed under the thing it was about. When you '
        'want to know "this says bought, so who said so, and when?", you ask '
        'that of the part, and a single line on the package can\'t answer it. '
        'So orders, quotes, prices and dates are logged against both.',
  ),

  // ---------------------------------------------------------------------------
  //  THE REFRESH PLAN
  // ---------------------------------------------------------------------------
  HelpTopic(
    title: 'Project budget',
    section: 'The job',
    where: 'Project tab → Budget',
    plain:
        'Set what the job has to spend and add lines against it as you go. '
        'The card shows what\'s left and how the rooms\' estimate compares.',
    keywords: ['budget', 'spend', 'funding', 'allocation', 'remaining',
      'committed', 'invoice', 'forecast'],
    body:
        'Type the total budget, then add a line for each quote, purchase order '
        'or invoice as it happens. Each line is Planned, Committed or Spent. '
        'Remaining is the budget minus everything committed or spent. '
        '"Remaining after planned" takes the planned lines off too.\n\n'
        'The rooms\' estimate sits beside it, so you can ask "are we inside '
        'the budget?" on day one, before anything is ordered. "Add the rooms '
        'estimate" drops that figure in as a line.',
  ),
  HelpTopic(
    title: 'Maintenance windows',
    section: 'The job',
    where: 'Project tab → Timeline → Maintenance windows → Find maintenance windows...',
    plain:
        'When each room on the job is free to work in, read from the class '
        'schedule and drawn as a timeline of classes and free time. Click a '
        'free window to put it on the timeline.',
    keywords: ['maintenance window', 'class schedule', 'free time', 'gap',
      'calendar', 'when is the room free', 'facilities', 'cts dashboard',
      'astra', 'events', 'bookings'],
    body:
        'It reads the Facilities class schedule export '
        '(FacilitiesLinkClassScheduleDaily.csv, the same file the CTS-Dashboard '
        'uses; set it in Settings or from the finder). For each room on the '
        'job it lists the gaps between classes and the whole days with nothing '
        'booked, between the dates you choose and no shorter than the length '
        'you pick. Online and TBA sections are ignored.\n\n'
        'Astra\'s bookings for the job\'s rooms are added over the same '
        'dates: events, make-ups, finals and moves that the class schedule '
        'doesn\'t have. A class that\'s in both shows once. Astra bookings show '
        'the term "Astra". A line under the toolbar tells you how many were '
        'added, or why none were.\n\n'
        'The Timeline view draws each day as a row. Classes are colored '
        'blocks (hover for the course and times) and free stretches are '
        'green. Several free days in a row share one row. The List view shows '
        'the same windows by day.\n\n'
        'The camera button at the top takes a picture of the whole timeline '
        '(every room and day, not just what\'s on screen) for you to copy, or '
        'annotate and save. Export saves the classes, free windows and '
        'planned windows as Excel or text, or copies them.\n\n'
        'Click a window to add it to the job. It shows on the Timeline pane, '
        'as "Maintenance - <room number>" on the dates line, and in the Order '
        'Timeline sheet of the project workbook, and it\'s saved with the '
        'project. Click it again, or the X on the timeline, to take it off. A '
        'room the schedule doesn\'t know is marked with a question mark and '
        'shows as free every day.',
  ),
  HelpTopic(
    title: 'How old the gear is, and when it falls due',
    section: 'The refresh plan',
    where: 'Lifecycle tab, and Project tab → Lifecycle',
    plain:
        'How old everything in a room is and the year it\'ll need replacing, '
        'colored green through amber to red. This is the picture a refresh '
        'budget gets written from.',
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
        'Every position in a room, how long it\'s been in, and the year it '
        'falls due. The install year counts as year one.\n\n'
        'The bands are the RYG sheet\'s bands. On an eight-year cycle that\'s '
        'green for years one to five, amber for six to eight, then red. Amber '
        'is graded instead of flat, because three years of it aren\'t all the '
        'same.\n\n'
        'The life a position is held to comes from three places, most '
        'specific first: the position itself ("this one, sooner"), the '
        'catalog entry for its model ("this product does six"), and the '
        'blanket cycle for anything nobody has set. Each row says which one '
        'it used.\n\n'
        'A position with no install date reads UNKNOWN and says so. You can '
        'take jack fields, patch panels, mounts and poles off the cycle by '
        'hand. They\'re still tracked, just not on the plan.',
  ),
  HelpTopic(
    title: 'What a replacement costs',
    section: 'The refresh plan',
    where: 'Lifecycle tab',
    plain:
        'What it would cost to replace a piece of equipment today. If the '
        'exact product isn\'t sold anymore, it uses the price of whatever '
        'replaced it.',
    keywords: [
      'replacement cost',
      'budget',
      'refresh cost',
      'typical price',
      'retired',
      'discontinued',
    ],
    body:
        'It\'s the catalog\'s price for the model or, if there isn\'t one, the '
        'base cost card\'s figure for its category. A figure from the card is '
        'marked as a typical price, so it doesn\'t get mixed in with prices '
        'that belong to the actual box.\n\n'
        'A retired model is priced at what replaces it. The drawing says '
        'what\'s in the room. This figure is what it costs to take that out '
        'and put something in, and for a discontinued product those are two '
        'different numbers, often a third apart and always in the same '
        'direction. When the catalog entry names a successor, the plan uses '
        'that successor\'s price, and the row says whose price it is. The '
        'chain is followed all the way: a 2012 model replaced by a 2016 one, '
        'which was replaced by a 2024 one, prices at the 2024 one.\n\n'
        'A retired entry that doesn\'t name a successor keeps its own price, '
        'because that\'s still the best figure anybody has.',
  ),
  HelpTopic(
    title: 'Setting a replacement model on a retired product',
    section: 'The refresh plan',
    where: 'Catalog tab → tick Retired → Replaced by...',
    plain:
        'When a product stops being sold, record what replaces it. Every room '
        'still holding the old one then gets costed at a price you can '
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
        'Retiring a catalog entry keeps it out of the pickers you use to '
        'specify new work, and keeps everything it knows (ports, price, rack '
        'height) for the rooms that already have one.\n\n'
        'On its own, that answers "don\'t specify this anymore." But it leaves '
        '"what will it cost to replace the forty already on the estate?" '
        'answered with a discontinued product\'s list price. Naming the '
        'successor fixes that everywhere at once: the room\'s cost page, the '
        'project report and the campus report all price a replacement '
        'through the same ladder.\n\n'
        'You pick the successor from the catalog instead of typing it. A name '
        'the catalog doesn\'t have would break the chain without telling you, '
        'and you\'d be left at the very price you were trying to get away '
        'from.',
  ),
  HelpTopic(
    title: 'What is in a room nobody has drawn',
    section: 'The refresh plan',
    where: 'Project tab -> Rooms or Lifecycle -> the box icon on a line item',
    plain:
        'For rooms nobody has designed in the app, this shows what\'s actually '
        'installed today, read from the control systems that run them. You '
        'can correct it by hand wherever the reading is wrong.',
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
        'A line item is a date, a life and a figure. The first question '
        'anybody asks about a red row is the one it can\'t answer: what\'s '
        'actually in there? The room type in its notes ("2 Projector") is '
        'what the estate sheet priced it against. That isn\'t the same thing '
        'as what a technician would find on the wall.\n\n'
        'A survey of the control systems answers it. The row says what the '
        'room is made of ("in the room: 2 Projector, 1 Switcher, 1 Camera"), '
        'and the box icon opens the models, with what each would cost to buy '
        'today. Prices go down the same ladder a drawn room\'s boxes do. First '
        'the catalog price for the model, following a retired part to '
        'whatever replaced it. Then the base cost card\'s typical figure for '
        'what the box does, marked est. Then nothing at all, and the room '
        'tells you how many lines it couldn\'t price instead of counting them '
        'as free.\n\n'
        'There are two figures, and they aren\'t the same figure. The survey '
        'total is what the boxes on the wall right now cost to buy, with no '
        'labor and no cabling. The plan cost is a refresh: a new room, with '
        'gear, cabling, mounting and labor. The report shows both and says '
        'which is which. Don\'t read the gap between them as labor.\n\n'
        'The survey doesn\'t age. It records models, not install dates, so a '
        'line item with eleven surveyed boxes is still one thing falling due '
        'on the year grid, at the estate\'s own figure. It\'s an inventory '
        'behind a number, not a parts list anybody can re-total.\n\n'
        'You can edit it, because a poll is a machine reading of a room and '
        'machines get rooms wrong. Correct a model, what it does, or how many '
        'there are, and press Save. The correction goes into the job history, '
        'so if a later import overwrites it, you\'ll see the overwrite instead '
        'of losing it silently.',
  ),
  HelpTopic(
    title: 'Turning line items into rooms',
    section: 'The refresh plan',
    where: 'Project tab -> Rooms -> the icons on a line item, and "Attach '
        'rooms already drawn"',
    plain:
        'Turns a room that\'s only a rough estimate into a properly designed '
        'one, either built fresh from a room type or linked to a design '
        'somebody has already drawn.',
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
        'A refresh plan starts as four hundred estimates and, one room at a '
        'time over three years, becomes four hundred drawn rooms. There are '
        'two ways to get there, and both are on the line.\n\n'
        'Build a room from the line, for a room nobody has drawn yet (which '
        'on a refresh plan is nearly all of them). The app already knows the '
        'room type the line was priced against, so the new-room dialog opens '
        'on that preset instead of a list of twenty-seven. Once the room is '
        'drawn, you\'re offered the survey on top of it. The type keeps the '
        'drawing, the cabling and the jack numbering, and the survey supplies '
        'the models. Boxes are matched by what they do, never by name or '
        'position. A surveyed box with no position on that room type is '
        'reported and not added, because an unwired box on a diagram is worse '
        'than a missing one. A position the poll never saw keeps the type\'s '
        'model, since a poll can\'t see a screen.\n\n'
        'Attach the rooms already drawn, for the folder of configs that '
        'exists eighteen months in. It scans the job folder and matches each '
        'config to a line by the room code the config states. It ignores the '
        'file name, which is the one fact about a file nobody keeps up to '
        'date. Then it shows you the list before swapping any of them. If two '
        'files claim one room, both are reported and skipped instead of '
        'guessed between: picking either could leave the budget pointing at '
        'somebody\'s working copy. Swap on the line is still there for the '
        'one you know.\n\n'
        'Either way, the estimate only leaves the plan if the room went on. '
        'A line item is the only record of its room, and losing it to a '
        'half-finished conversion would take the room off the budget '
        'entirely.',
  ),
  HelpTopic(
    title: 'What the estate is priced on',
    section: 'The refresh plan',
    where: 'Catalog tab -> Priced on...',
    plain:
        'The typical price used for each kind of equipment, and the actual '
        'product each price is based on. Check it once a year so the budget '
        'isn\'t built on something you can\'t buy anymore.',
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
        'Every figure the project and campus reports fall back on comes from '
        'one line of the base cost card. Each of those lines can name the '
        'model it was benchmarked on and the day it was set. That\'s what '
        'turns "about 4,200" into a number a finance office can argue '
        'with.\n\n'
        'Setting one category at a time from the campus report is right when '
        'you\'re reading that report and have an opinion about projectors. '
        'This is the other way in, and the more usual one. It\'s the start of '
        'a budget year, you\'ve just imported a price list, there are '
        'eighteen categories, and you want to know one thing: is anything '
        'here still benchmarked on a product we can\'t buy? The button shows '
        'the count of lines worth looking at.\n\n'
        'What it proposes isn\'t a guess. A benchmark the catalog has retired '
        'follows its own successor. A line with nothing set takes the most '
        'expensive current model in its category. Most expensive, not '
        'cheapest, because a base cost is what a room done properly comes to. '
        'Benchmark an estate on the cheapest thing in the aisle and the '
        'budget comes in short, in the one direction nobody checks.\n\n'
        'A line already on a current model is left alone. Re-pricing it '
        'because a price list moved is a decision, and it stays yours: press '
        'the line and pick. You see every proposal before any of it is '
        'written, because setting eighteen categories re-prices four hundred '
        'rooms.',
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
        'is the sheet a capital budget gets written from.\n\n'
        'A room is rarely one date. The projector went in in 2016 and the '
        'displays in 2019, so a room shows up in every year it owes '
        'something, not only the first.\n\n'
        'The sheet zooms and fits, because you read it both for a figure and '
        'for its shape.',
  ),
  HelpTopic(
    title: 'What to put aside each year',
    section: 'The refresh plan',
    where: 'Lifecycle tab, Project tab → Lifecycle, and the campus report',
    plain:
        'A refresh plan is a few big years with quiet ones in between. This '
        'draws the same plan as a line, with a flat figure under it: what it '
        'would cost each year to fund it evenly instead of asking for it in '
        'lumps.',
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
        'The grid tells you which year and how much. The line tells you which '
        'year is the bad one, and that\'s usually what you\'re looking at a '
        'room, a building or an estate to find out. Hover any point on it to '
        'see what\'s in that year.\n\n'
        'The dashed line is the other half of the question. It\'s what the '
        'same plan costs per year if the peaks are pushed off and the whole '
        'thing is spread evenly from today to the end of the plan. The gap '
        'between the spike and the flat line is the size of the deferral '
        'being argued about, and the flat figure is printed beside the totals '
        'as "to set aside each year".\n\n'
        'It\'s worked out over the years still ahead. Divide a plan by twenty '
        'years when twelve of them are behind you and you get a comfortable '
        'figure nobody can actually spend to.\n\n'
        'The line and the figure are both on the picture, so the sheet you '
        'hand to a budget meeting carries the shape and the ask, not a grid '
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
        'recorded against it. Nothing is saved, and one press puts it back.',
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
        'The life on each position is a decision somebody made. Editing it '
        'across forty rooms just to see what twelve years looks like would be '
        'a rewrite with no way back. So the plan is restated instead: every '
        'sheet, grid, chart and picture is rebuilt as though everything were '
        'on the cycle you picked.\n\n'
        'The picker offers six common cycles and "Type a year...", which '
        'takes any number of years up to 60. A department funding a '
        'nine-year rotation can ask for nine instead of picking the nearest '
        'entry on somebody else\'s list.\n\n'
        'One setting covers three screens. A room, its building and the '
        'estate are the same question at three sizes, so a cycle picked on '
        'one is the cycle the other two read at. They can never end up '
        'modeling the same room two different ways.\n\n'
        'Nothing gets written anywhere. A note above the sheet says what\'s '
        'being assumed and what it moved, anything you export while it\'s on '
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
        'Every building\'s replacement plan added together, so you can see and '
        'argue over the whole estate\'s spend in one place.',
    keywords: [
      'campus',
      'estate',
      'portfolio',
      'multiple buildings',
      'roll up',
    ],
    body:
        'Several buildings on one sheet. Add the project files, or point it '
        'at a folder, and every figure is read from the jobs themselves in '
        'one pass over the disk.\n\n'
        'A building\'s figure on the calendar takes you into that building\'s '
        'own plan. The campus total row doesn\'t, since it isn\'t any one '
        'building.\n\n'
        'The assembly is a document of its own. You can name it, save it, '
        'reopen it, and undo sixty steps deep like everything else in the '
        'app. It goes out as a picture, a spreadsheet or an online copy.',
  ),
  HelpTopic(
    title: 'Current models - what we would buy this year',
    section: 'The estate',
    where:
        'Campus → Current models, Project → Lifecycle → Current models, and a '
        'room\'s Lifecycle tab → Current models',
    plain:
        'For each kind of equipment, how many you have and what it would cost '
        'to replace them all with this year\'s model, for the estate, one '
        'building or one room. Choosing a model sets the price the whole plan '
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
        'A whole refresh plan is built from one number per kind of thing: '
        'what a projector costs, what a switcher costs. Those numbers used to '
        'have no source at all. Somebody typed them onto the base cost card '
        'once, and an estate was budgeted from them for as long as nobody '
        'retyped them.\n\n'
        'This is where that number gets decided, with the evidence in front '
        'of you. For every kind of thing you actually have, it shows how many '
        'there are, which models they are, how many of those the catalog has '
        'already retired, and what the plan currently budgets them at.\n\n'
        'You get the same reading at three levels, beside the plan it '
        'explains: the whole estate, one building on the project tab, or the '
        'eleven boxes in one room. The only thing that changes is how many '
        'positions the math multiplies. The room is usually where you\'re '
        'standing when you can actually name the gear.\n\n'
        'Pick this year\'s model from the catalog and the comparison is on '
        'screen before anything is committed: the unit price, forty-one of '
        'them, and the gap against what the plan assumes. That gap is what '
        'you\'re here for. A budget short by that much is a budget that fails '
        'at purchase order time.\n\n'
        'Then there\'s what that comes to each year. The lump sum is what you '
        'ask for once. The annual figure beside it is what has to be in the '
        'budget every year, and it\'s the one number on the card that the '
        'refresh cycle moves. That\'s why the cycle picker sits on this pane. '
        'Forty-one projectors cost the same to buy on any cycle, but they\'re '
        'a very different annual ask on eight years than on twenty, and that '
        'gap is what an argument about refresh cycles is really about.\n\n'
        'Accepting it writes the figure, the model and the date onto the base '
        'cost card. That\'s the same card the room cost page, the project '
        'report and the campus report already price from, so the decision '
        'reaches all three without any of them knowing this tab exists. '
        'There\'s one card for the whole app, not one per room: a projector '
        'benchmarked while you\'re standing in a room is benchmarked for the '
        'estate. And a card set on a 2022 projector in 2026 can then be seen '
        'to be four years stale.',
  ),

  // ---------------------------------------------------------------------------
  //  GETTING WORK OUT
  // ---------------------------------------------------------------------------
  HelpTopic(
    title: 'Exports - spreadsheets, pictures and workbooks',
    section: 'Getting work out',
    where: 'The Hand over / Export control on each tab',
    plain:
        'Gets your work out of the app: a spreadsheet somebody can edit and '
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
        'Most tabs export what they show, in two shapes for two audiences. A '
        'spreadsheet is for the people who work from it: a contractor prices '
        'a total, and a price gets typed into a spreadsheet. A picture is for '
        'the people who only need to see it, and it goes in a submittal or an '
        'email.\n\n'
        'Pictures come from a preview you look at first. They\'re never '
        'captured off the working pane, because that pane is an editor with '
        'buttons on every row, and a photo of an editor has delete buttons in '
        'it.\n\n'
        'A whole job can go out as one workbook: rooms, parts, packages, the '
        'quote comparison, orders, the schedule and the plan, each on its own '
        'sheet.',
  ),
  HelpTopic(
    title: 'Quote request packs',
    section: 'Getting work out',
    where: 'Project tab → Quotes → export',
    plain:
        'A tidy bundle to send a supplier: what you want priced, plus the '
        'drawings and notes they need to price it.',
    keywords: ['rfq', 'quote request', 'send to vendor', 'pack', 'xlsx'],
    body:
        'You get one spreadsheet per bidder, holding exactly the parts that '
        'package\'s rules claimed, ready to send. A package with three vendors '
        'on it produces three files, identical except for the name at the '
        'top. One with nobody invited yet produces a single unaddressed '
        'draft, so you can read it before deciding who to send it to.\n\n'
        'The files are named for the job, the package and the company. You '
        'can tell what\'s in a folder of them without opening any, and the '
        'second copy doesn\'t overwrite the first.\n\n'
        'What happens next (it went out on the 4th to three of them, two came '
        'back, one won) is tracked back on the package cards.',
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
        'Publishes a read-only copy of a report for somebody who doesn\'t have '
        'the app. Exports go to people outside your team, so keep text that '
        'explains the app out of anything that leaves.\n\n'
        'Changes brought back in from the published workbook or the live '
        'Google Sheet are listed before they\'re applied. Once applied, '
        'they\'re also added to a history file beside the project, named after '
        'the project file and ending .online_history.txt: when, who, where '
        'they came from, and each change.\n\n'
        'Core Components, Deliveries and Purchase Orders are the tabs the app '
        'can bring edits back from. Every other tab of the live Google Sheet '
        '(a room\'s listing, the summary) is a report. An edit typed there '
        'can\'t be brought back into the room, but it isn\'t lost. Each pull, '
        'and each publish before it writes, compares every tab with what was '
        'last published and lists what\'s different, marked for you to make '
        'by hand in the app, and keeps that list in the history file. The '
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
        'Every way a document leaves the app, in one menu: the workbook, '
        'Google Sheets, the online copy, this tab\'s tables, and on the Cost '
        'tab the estimate as PDF, Excel, text or clipboard.',
    keywords: ['export', 'google sheets', 'google drive', 'sheets', 'publish',
      'workbook', 'xlsx', 'pdf', 'upload'],
    body:
        'Upload workbook to Google Sheets puts the room or project workbook '
        'into your Google Drive as a Google Sheet and opens it. Sign in with '
        'your Google account under App Config > Working together (or just let '
        'the first upload open the browser). There\'s nothing else to set up. '
        'The upload can only see files this app creates. Under Advanced you '
        'can use your own Google Cloud client instead, typed in or loaded '
        'from the JSON file Google Cloud downloads for it. A copy with '
        'neither saves the .xlsx and opens Google Sheets so you can upload it '
        'yourself (Open > Upload).\n\n'
        'Publish the project online can write to two places, and you tick '
        'each one separately: a synced folder, and one live Google Sheet '
        'that\'s rewritten in place so its link stays current. The Sheet\'s '
        'link is kept on the project, so everybody who opens the job '
        'publishes to the same one. Share it with them in Google as editors. '
        'The same Google sign-in covers it. Edits typed into its deliveries, '
        'purchase orders and core components tabs come back with Pull '
        'updates.\n\n'
        'The Screenshot button beside the light/dark toggle is a menu too. It '
        'gives you the screen as it is or, on the Cost tab, the whole '
        'estimate as a dated picture, light or dark. Save AV Setup (the '
        'diagram and estimate only) is in the Save menu, in the corner of the '
        'second row. New, Open, Open Recent and the processor transfers are '
        'in the File menu in the top-left corner.',
  ),
  HelpTopic(
    title: 'Logs and crash reports',
    section: 'The machinery',
    where: 'App Config - View logs, or Open log folder',
    plain:
        'The app keeps a record of errors and crashes on this computer, so a '
        'problem can be looked into after it happens. It\'s always on.',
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
        'for errors, deployment_app_info_log.txt for everyday events like each '
        'start of the app and its version, and '
        'deployment_app_migration_log.txt for older rooms being converted. '
        'You can\'t switch logging off.\n\n'
        'If the app crashes, the error log records what failed and which part '
        'of the program it was in, and a crash dump (crash_<date>_<time>.dmp) '
        'is saved beside it. The newest five dumps are kept.\n\n'
        'If the app stops without closing normally (ended from Task Manager '
        'after it stopped responding, or Windows shutting down while it was '
        'open), the next start adds a line to the error log saying so.\n\n'
        'View logs, in App Config, opens the log viewer: the three logs, '
        'newest first, with a search and Problems only to help you find the '
        'part that matters. Copy puts this log, what\'s shown, or all of them '
        'on the clipboard to paste into a ticket or an email. Export saves '
        'the same thing as a .txt file to attach. Both start with the app, '
        'its version, the computer and the user.\n\n'
        'When you report a problem, send the error log and the newest crash '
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
        'You can import entries in bulk, merge them, retire them and give '
        'them a successor. A retired entry is never deleted. Deleting it '
        'would quietly strip the ports and the price from every room that '
        'already used it.\n\n'
        'The category is what both the base cost card and the package rules '
        'match on, so it\'s worth keeping tidy.',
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
        'This is how a room turns into a drawing. A rule says which box a '
        'config key means, what goes between two ends that don\'t match, and '
        'what hangs off a USB switcher.\n\n'
        'The extenders family covers both reasons a run needs a box in the '
        'middle. Distance is the old one: a twisted-pair output lands on a '
        'receiver at the display. Format is the other. A VGA plate on an HDMI '
        'input is a VGA to HDMI converter, a USB-C plate is a USB-C HD 101, '
        'and the same goes for DisplayPort and SDI. Two ends that don\'t match '
        'and have no rule between them get reported instead of joined by a '
        'lead nobody can buy. That way the gap shows up on Draw the routing '
        'from config, not in an estimate that\'s short a box.\n\n'
        'The families are: source boxes, source devices, display outputs, '
        'destination boxes, capture, extenders, USB switchers, the expansion '
        'bus and outlet names. Adding a kind of source the app has never '
        'heard of takes a rule, not a new build.\n\n'
        'A destination box can also say what it\'s not drawn alongside. The '
        'room\'s speakers are why. In a room with no audio processor, the '
        'amplifier is inside the switcher and the run really is a lead out to '
        'the speakers. In a room with one, the program audio never leaves the '
        'pair as analog. So that rule reads "speakers, unless this room has a '
        'DSP" instead of being a condition buried in the code.\n\n'
        'Which speakers depends on the amplifier, and there\'s a rule for '
        'each. An MA build puts out a 70 volt line, which means a distributed '
        'run in the ceiling. An SA build is low impedance, which means a pair '
        'on the wall either side of the screen. The output the number lands '
        'on decides which. Both rules name a real model, so the box arrives '
        'priced instead of as a placeholder. A room fitted with something '
        'else is one field on the box, and a shop that hangs its pairs '
        'somewhere else is one edit to the rule.\n\n'
        'A box the drawing already has is never drawn twice, however it\'s '
        'been renamed or re-modeled since, and one you delete on purpose stays '
        'deleted. So does a run you delete. The usual reason for deleting one '
        'is that the drawing knows something the config doesn\'t, like a '
        'converter patched in by hand, and putting it back beside the run '
        'that replaced it helps nobody. Place all from config and Recreate '
        'from config are the two ways to ask for all of it again.',
  ),
  HelpTopic(
    title: 'The schema editor',
    section: 'The machinery',
    where: 'Schema tab',
    plain:
        'Edits the questions the setup wizard asks and the settings a room '
        'is allowed to hold. It\'s for whoever looks after the app\'s own '
        'vocabulary.',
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
        'whether it\'s a dropdown, a switch or free text, and which device '
        'families exist at all.\n\n'
        'If the app calls a field by a name your team doesn\'t use, this is '
        'where you fix it.',
  ),
  HelpTopic(
    title: 'Product manuals, in the app',
    section: 'The machinery',
    where: 'Anywhere a document is attached: Devices, Deliveries, Plans, '
        'Responsibilities and the quote pages',
    plain:
        'Opens a PDF (a product manual, a quote, a delivery note, an '
        'architect\'s drawing) in a window inside the app, so looking '
        'something up doesn\'t mean leaving what you were doing.',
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
        'Documents are attached to the thing they belong to, not kept in a '
        'folder somebody has to know about: the manual on the device, the '
        'acknowledgement on the purchase order, the architect\'s sheet on the '
        'building.\n\n'
        'What the app can display itself (PDFs and the ordinary image '
        'formats) opens in a window here, and it remembers the page you were '
        'on. Anything else is handed to your computer\'s own program for it, '
        'because a viewer that half-renders a drawing is worse than the '
        'program that was written to open it.\n\n'
        'The file is a reference, not a copy. It stays where it is on disk, '
        'so if you replace a manual with a newer revision, it\'s newer '
        'everywhere it\'s attached. Editing the document is fine. Moving the '
        'folder it lives in is what breaks the link.',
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
        'Sixty steps deep on every document the app edits: the room, the job, '
        'the campus assembly, the catalog. Each step is labeled with what it '
        'was, so you can read what you\'re about to undo instead of '
        'guessing.\n\n'
        'Typing is grouped into one step, not one per keystroke. Separate '
        'presses like adding or removing a row are each their own step.',
  ),
  HelpTopic(
    title: 'Theme, contrast and print mode',
    section: 'The machinery',
    where: 'Your profile → Appearance',
    plain:
        'Light or dark, higher contrast for a bright room, and a plain mode '
        'that holds up when it\'s printed or shown through a projector.',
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
        'the surface it\'s actually drawn on, not the one the color scheme '
        'assumes. That\'s why a chip on an error card and the same chip on a '
        'normal card aren\'t always the same ink.\n\n'
        'Print mode puts the drawing on white for anything that gets printed '
        'or pasted, whatever theme you work in.',
  ),
  HelpTopic(
    title: 'Recovery and autosave',
    section: 'The machinery',
    where: 'Automatic, with a prompt on next launch',
    plain:
        'The app keeps a live working copy as you go, so a crash or a power '
        'cut doesn\'t cost you the afternoon.',
    keywords: ['autosave', 'recover', 'crash', 'backup', 'lost work'],
    body:
        'Work in progress is saved beside the document as you go. If the app '
        'closes without saving, the next launch offers you what it found. It '
        'won\'t restore it silently: the file on disk is the one you chose to '
        'write, and a tool has no business overwriting it without asking.',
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
        'When it starts, and every 30 minutes after that, the app looks in '
        'the Program_Releases folder on the CTS file share for a '
        'room_config_builder zip whose program is newer than the one running. '
        'It only ever offers. Later hides the notice, and you can still '
        'install it from App Config → App Updates afterward.\n\n'
        'Update, then Close and Update, copies the release to this computer '
        'and asks about unsaved work the same way closing the window does. '
        'The app then closes, its program files (the .exe, the .dll files and '
        'the data folder) are replaced, and it opens again on the new '
        'version. The config.json, the catalog, pricing and every other file '
        'beside the app are left alone. If the release adds a file this copy '
        'doesn\'t have yet, it\'s copied in. If anything fails part-way, the '
        'old version is put back and the next start tells you why.\n\n'
        'App Config -> App Updates also sets which folder is watched. Type or '
        'paste a path, or press Browse, then Save. That\'s for trying a build '
        'from a test folder before it goes on the share. The line under the '
        'box tells you whether this computer can see the folder. Your choice '
        'is remembered and survives an update, and Use default folder puts it '
        'back.\n\n'
        'Shortcuts: after Update, the "Update to version …?" notice offers Add '
        'a Desktop shortcut and Add a Start menu shortcut for any the app '
        'doesn\'t have yet. Tick the ones you want before Close and Update. '
        'Nothing is added unless you do. App Config -> App Updates -> '
        'Shortcuts adds them any time. They\'re named Room Config Builder and '
        'go in your own Desktop and Start menu, and if one can\'t be made, the '
        'update still goes ahead.',
  ),
  HelpTopic(
    title: 'Editing together',
    section: 'The machinery',
    where: 'The banner under the toolbar, on a room, the Project tab or the '
        'Catalog tab',
    plain:
        'Several people can have the same room, project or catalog open from '
        'a shared folder. Their Windows user names show on the banner, and '
        'when one of them saves you\'re offered their changes to merge.',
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
        'While you have a document open, the app keeps a small note in a '
        '".editing" folder beside it saying so, and refreshes it every few '
        'seconds. Everybody else\'s copy reads those notes. Each person shows '
        'on the banner as a colored circle with their initials and their '
        'Windows sign-in name. A pencil on the circle means they have changes '
        'they haven\'t saved yet.\n\n'
        'When somebody else saves, a "<name> saved - Merge" button appears. '
        'Merge brings their changes into your copy now. Anything only one of '
        'you changed goes in without asking. A field you both changed is '
        'listed with your value and theirs, and you pick which to keep.\n\n'
        'Save does the same merge on its own before it writes, so the second '
        'person to press Save never wipes out the first person\'s work. Lists '
        'are merged row by row: if two people add rooms, budget lines or '
        'vendors, both keep theirs.\n\n'
        'The files stay ordinary JSON. That\'s why this works on any shared '
        'or synced folder without a server. You can turn it off in App '
        'Config.',
  ),
  HelpTopic(
    title: 'Keyboard shortcuts for saving',
    section: 'The machinery',
    where: 'Anywhere',
    plain:
        'Ctrl+S saves what you\'re working on, Ctrl+Shift+S saves everything '
        'that\'s open, and Ctrl+Alt+S is Save As.',
    keywords: ['ctrl s', 'shortcut', 'keyboard', 'save all', 'save as',
      'ctrl shift s'],
    body:
        'Ctrl+S saves the document the tab you\'re on belongs to: the room, '
        'the project or the catalog. Ctrl+Shift+S is Save All, which saves the '
        'room and the project together, whichever of them have unsaved '
        'changes. Ctrl+Alt+S is Save As, for the room or the project.',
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
        'highlighted and the current one scrolls into view. Enter or F3 goes '
        'to the next match, Shift+Enter or Shift+F3 to the one before, and '
        'Esc closes the bar.\n\n'
        'It searches the whole page you\'re on, long lists and tables '
        'included, down to the last row. It doesn\'t search tabs you aren\'t '
        'on.',
  ),
];
