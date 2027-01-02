/// The app's version and what changed in it, shown in Help.
///
/// [kAppVersion] must match `version:` in pubspec.yaml - the updater compares
/// releases by that number, and changelog_test.dart holds the two together.
///
/// VERSIONS BEFORE 0.2.0 WERE NUMBERED AFTERWARDS, from the git history: every
/// one of those builds still carried pubspec.yaml's original `0.1.0`, so the
/// 0.1.x numbers below name a run of work rather than a build anybody
/// installed. Each entry's date range is the real record of when it happened.
library;

const String kAppVersion = '0.5.330+342';

/// [kAppVersion] without the build number, for display.
String get kAppVersionShort => kAppVersion.split('+').first;

class ChangelogEntry {
  final String version;

  /// When it happened, as the reader would say it.
  final String date;
  final String title;
  final List<String> changes;

  const ChangelogEntry({
    required this.version,
    required this.date,
    required this.title,
    required this.changes,
  });
}

/// Newest first.
const List<ChangelogEntry> kChangelog = [
  ChangelogEntry(
    version: '0.5.330',
    date: 'January 1, 2027',
    title: 'Overdue equipment counts toward the set-aside',
    changes: [
      'Replacement plan: the yearly set-aside figure, and the level line on its chart, now include items already past their replacement year. Before, only items still to come were counted, so a room with overdue equipment showed too small a figure.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.329',
    date: 'January 1, 2027',
    title: 'IN1608 xi inputs numbered 1 to 8',
    changes: [
      'Catalog: every IN1608 xi now labels its inputs VGA IN 1-2, HDMI IN 3-6 and DTP IN 7-8, and its outputs HDMI OUT A, HDMI OUT B and DTP OUT C. Before, inputs 4 to 8 and output C could not be found, so a room asking for input 5 or the projector on C was left undrawn.',
      'Rooms already drawn with an IN1608 xi (THMA 130, THMA 106, THMA 116, AYRS 106, PAC 134, PAC 144, HOLT 170, PLMS 201, PLMS 203B and OCNL 337) have the new labels on their switcher. If a cable to input 5 or to the projector is missing, use Add all cables from config.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.328',
    date: 'January 1, 2027',
    title: 'A new app icon',
    changes: [
      'The app has a new icon: the same helmet over a gear, redrawn with bolder shapes and no outline. It shows on the window, the taskbar, the installer and the Start menu.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.327',
    date: 'January 1, 2027',
    title: 'Searchable device pages, and the System page starts folded',
    changes: [
      'System: every section starts collapsed. The search box has Expand all and Collapse all beside it, and the section chips under it jump to a section and open it.',
      'Devices: each device page now has the same layout as System, with a search box, Expand all and Collapse all, and the settings under headings: Model & Module, Names & IDs, Connection, Sources, Audio, Camera, Relays, Timing and Other. A heading folded on one device stays folded on the next.',
      'System and device pages have a cleaner look: a title with a count of settings under it, the search and fold buttons together in one panel, and each section a card with an icon, a count and an arrow that turns as it opens.',
      'Every Classic accent color is now checked with every secondary color, swatch or color wheel, in light and dark. Three panels that tinted text with the accent could drop below a readable contrast and now measure their text: the Cabling runs-left-off banner, the what-if cycle note, and the module notes in the device info editor.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.326',
    date: 'January 1, 2027',
    title: 'Readable colors with every theme and accent',
    changes: [
      'Light accent colors (amber, cyan, light blue, light green and similar) are now deepened just enough in the light theme that checkboxes, switches, tab underlines and accent-colored text stay readable. Filled buttons in those colors now use white text.',
      'The Classic secondary color is now checked too: any secondary you pick stays readable on the page, in cards and in dialogs.',
      'A very dark accent picked from the color wheel in Auris dark is brightened so it no longer disappears on the dark panels.',
      'Text field borders and outlines are easier to see in every theme.',
      'Green and orange status icons (found, missing, warning, signed in) are darker in the light theme so they can be seen on a white page.',
      'Green snack bars, badges and the Finish Setup button use a deeper green so their white text reads.',
      'The check mark on the selected color swatch is now dark on light swatches, and the color wheel swatch has a visible outline in the dark theme.',
      'Estimates and reports: a light accent color no longer makes the title and section headings hard to read, and the total band switches to black text when white would not show.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.325',
    date: 'December 31, 2026',
    title: 'Updates without an administrator prompt',
    changes: [
      'An update that still had to ask for Windows administrator permission now lets users update the program folder afterwards, so the updates after it install without a prompt.',
      'The update notice has a little more room between its message and its buttons.',
      'Two more messages reworded to read plainly: Astra sign-in and reading a room config.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.324',
    date: 'December 30, 2026',
    title: 'Bug fix: descriptions',
    changes: [
      'Descriptions: the (i) text behind every setting on the System and device tabs is fixed up so it reads plainly. Every key name, default and number is the same as before.',
      'The same fix runs through Help, this revision history, dialogs, tooltips and messages, so the wording matches across the app.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.323',
    date: 'December 29, 2026',
    title: 'System tab under headings; unsaved pages marked',
    changes: [
      'System tab: settings are grouped under headings (Room & Processor, Startup & Shutdown, Touch Panel, Camera Presets, Inputs, Outputs, Volume & Audio, Sub Switcher, Share Room, Power Outlets, SP Devices, Diagnostics & Remote Reboot, Astra Room Schedule), then Environment, Metrics and Build. Each heading is a card you can fold, with a count, and its settings are sorted A to Z by name. Room Schedule (Astra) sits right after Astra Room Schedule.',
      'System tab: a Find a setting box at the top narrows the list as you type, and a row of buttons jumps to each heading. On a wide window settings sit in two columns.',
      'Every System setting now has a plain name with its key after it, such as Building Code (gve_bldg) and Power Outlet 3 Name (power1_outlet_3). Inputs and outputs read the same way in the editor (Document Camera Input (input_doc_cam)); reports and the schematic keep their short port names.',
      'Side menu: a dot on each page with unsaved changes. Wizard, Devices, System and Raw JSON share the config; Schematic, AV Flow, Floor Plan, Walls, Cabling, Racks and Cost each show their own. Saving the room clears them.',
      'Control schematic: moving a box or drawing a line now counts as unsaved work, so the Save button shows its dot. Before, only a change to the config or the AV drawings did.',
      'Device catalog: 534 Extron models checked against the Extron engineering stencils. Inputs that were filed as outputs are turned around (IN1608 xi, XTP CP 4o boards), COM ports read as serial instead of audio, amplifier outputs as speaker, and missing connectors are added (DXP HD 4K PLUS HDMI outputs, LAN, relays, tally). Existing connectors keep their names and ids, so drawn cables stay put.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.322',
    date: 'December 29, 2026',
    title: 'Build for Deployment: folders per room, and minimize while it runs',
    changes: [
      'Build for Deployment: the template and distribution folders you pick are remembered for the open room, and come back the next time that room is built, even after you build another room from a different template.',
      'Build for Deployment: when the open room isn\'t in the template folder shown, a note at the top says so and suggests the template folders next to it that do have the room. One click switches to it.',
      'Build for Deployment: a Minimize button shrinks the window to a small panel in the corner with a progress bar (which room of how many) and a box for errors, so you can keep editing while rooms build or deploy. Click the expand arrow to open the full window again.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.321',
    date: 'December 29, 2026',
    title: 'Raw JSON: undo your typing, and a Format button',
    changes: [
      'Raw JSON: Undo and Redo (Ctrl+Z, Ctrl+Y and the title bar arrows) now step through what you type in the box, a few keystrokes at a time, even while the JSON is half-typed. With nothing typed to undo, they step back through the room as before, and the box shows the result.',
      'Raw JSON: a Format button lays the JSON out neatly (Shift+Alt+F). Pick 2 spaces, 4 spaces or tabs beside it; the choice is remembered and Tab indents the same way.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.320',
    date: 'December 29, 2026',
    title: 'AV Flow key and edge runs no longer cut off',
    changes: [
      'AV Flow: the signal key under the drawing is no longer cut off at the bottom. The page now grows to fit the key as drawn, so large text or a long note still fits.',
      'AV Flow: spreading cables onto lines of their own never moves one off the edge of the page, so a run along the far left or bottom stays in full view.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.319',
    date: 'December 29, 2026',
    title: 'Room schedule from files or plain-Python HTTPS',
    changes: [
      'Room Schedule group: How to Reach Astra gains files and tls. files reads the room\'s bookings from a file on a campus web server (Room Files Address, files_url), so no processor holds the Astra password; tls lets a Pro processor sign in to Astra itself over HTTPS written in plain Python. auto now picks files when files_url is set, then direct on an Xi, then the relay, then tls.',
      'New fields: Room Files Address (files_url), Room File Max Age (files_max_age_minutes, default 120) and TLS Probe at Startup (tls_probe, a test switch for a spare Pro processor; leave it off in rooms).',
      'The Astra account fields now say they are for direct or tls, and the fallback when a room file is missing or too old.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.318',
    date: 'December 29, 2026',
    title: 'Tidy layout keeps lines apart',
    changes: [
      'Schematic: Tidy layout draws the room as fans: the processor in the middle, the IDF and serial devices round it, the network devices fanned round the IDF and SoE devices round their switcher. No two lines cross and no line runs through a box. A hub with many devices puts them on two staggered rings so the drawing stays compact, and boxes with no line go in a row underneath.',
      'AV Flow: cables that would be drawn on top of each other are spread onto lines of their own, as far apart as the gap between the boxes allows, in the order that crosses the fewest other cables. Two cables meeting end to end on the same row are pulled apart too.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.317',
    date: 'December 28, 2026',
    title: 'Astra sign-in for the room schedule',
    changes: [
      'Room Schedule group: Astra has no API keys, so the API key, header and prefix fields are gone. In their place are Astra API Account (api_user) and Astra API Password (api_password), used when an Xi processor signs in to Astra itself. A Pro processor still goes through the schedule relay, which holds the account on one server.',
      'The Astra API password is masked, with a Show button.',
      'Opening a config that still has the old key fields removes them, and the load log says so.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.316',
    date: 'December 28, 2026',
    title: 'Build record goes up with the config',
    changes: [
      'Configs now have a BUILD section, written by the template build: whether the device drivers were pruned to the ones the room uses, which drivers went to the processor, and when it was built. The System tab shows it as one line, and you don\'t edit it by hand. When the drivers were pruned, the touch panel config editor won\'t change a device model or module, or the device counts.',
      'Upload to Processor sends the BUILD section of the room\'s last build, so the processor knows what was deployed. With no build it sends the one the config already has (a config downloaded from a processor keeps its own). The status lines say which one went up, and warn when the config names a driver the build didn\'t ship.',
      'Upload to Processor offers the build\'s WhereUsed sheet as the additional file when none is picked.',
      'Build for Deployment shows, for each room built, "Drivers pruned: N kept" with their names, or "All drivers", and warns if the config names a driver the build left out.',
      'Agent API: room.build builds rooms as Build for Deployment does, and room.upload uploads the open room to its processor by room name, with the saved password. Agents are told to use them only when asked.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.315',
    date: 'December 27, 2026',
    title: 'Astra room schedule settings',
    changes: [
      'System settings: Astra Room Schedule (astra_schedule), off by default. When it is on, the touch panel hidden page shows the week of Astra bookings for the room (Day, Week and Timeline views). The processor checks Astra once, a few minutes after it starts each morning, and again when someone presses Check Now.',
      'New Room Schedule group on the System tab: the Astra building and room (blank uses gve_bldg and gve_room), how the processor reaches Astra (direct with an API key on an Xi, or through the schedule relay, which a Pro processor needs), and the check timeout.',
      'Opening a config that says "Yes" or "No" for astra_schedule turns it into true or false.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.314',
    date: 'December 27, 2026',
    title: 'Project prices stay current; closed chats stay closed',
    changes: [
      'Setting a price across the project now always shows the new price on the job, even when a colleague saves the project while the rooms are being updated. Before, the old price could stay on screen until a room was opened or Refresh was pressed.',
      'Team chat: a thread you close stays closed when you open the app on another computer. Its read and closed status are now saved together, in order, so an earlier save can no longer bring it back.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.313',
    date: 'December 19, 2026',
    title: 'Faster project pricing',
    changes: [
      'Project totals update faster after a price edit or a building filter change: only the rooms that changed are priced again, roughly twice as fast on large projects.',
      'Rooms on a project load for pricing in the background a few at a time, reading only what pricing needs.',
      'The AV Flow and Floor Plan drawings no longer redraw from scratch after edits that don\'t touch them.',
      'Autosave now picks up typing in the JSON editor that you hadn\'t applied yet, so those edits aren\'t missed.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.312',
    date: 'December 14, 2026',
    title: 'Room types match the catalog',
    changes: [
      'Room types: Hyflex and Active learning no longer run a USB cable to the lectern laptop, matching the catalog, where the HDMI Laptop has no USB input. Copies of these two already in the shared room_presets folder keep the old cable until they are deleted; the app then writes fresh ones on its next start.',
      'The catalog shipped with the app is up to date with the shared one, including the PT-VMZ62B projector under its new name.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.311',
    date: 'December 13, 2026',
    title: 'A faster app',
    changes: [
      'Every page redraws faster after a change: typing, clicking and switching tabs no longer re-reads the whole device catalog in the background each time. Most pages now redraw several times faster.',
      'The room menu in the title bar no longer prices every room on the project each time anything changes, so large projects stay quick to work in.',
      'Settings opens without a pause: the room and cost presets on the shared folder are read in the background, with a short note while they load.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.310',
    date: 'December 13, 2026',
    title: 'Agents can make rooms and edit whole projects',
    changes: [
      'Agent API: an agent can now make a room the way New Room does: from a room type, with the building and room number, saved in its own folder and put on the open project in one step.',
      'Agent API: an agent can draw catalog devices on the AV Flow, wire them port to port, rename or move them to a location, and take them off. It can also draw the room from its config, as the AV Flow tab does.',
      'Agent API: the estimate settings are reachable too: fees, the room tax rate, shipping, and per line the quantity, name, optional upgrade, who furnishes it and the labor crew.',
      'Agent API: every list on a project can be read and edited: rooms, line items, vendors, packages, budget lines, spares, to-dos, tracks, purchase orders, deliveries, the responsibility matrix, the procurement log, install windows and plans. Each change goes through the same step the Project tab uses, so it\'s on Undo and in the history.',
      'Agent API: job dates, the tax rate, the budget (a locked budget stays locked unless the agent is told to unlock it) and the job-wide switches can be set; packages can be sent out, quotes recorded, awarded on a PO and taken back; parts get lead times, need-by dates, tracks and packages; and the job totals and master parts list can be read.',
      'Agent API: Save As, and saving a new room, refuse to write over a file that is already there.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.309',
    date: 'December 12, 2026',
    title: 'Lookup Benchmark setting',
    changes: [
      'System settings: Lookup Benchmark (lookup_benchmark), a diagnostics switch, off by default. When it is on, the processor times attribute lookups 20 seconds after startup and writes the results to the program log as [LookupBenchmark] lines. Turn it back off after reading the log. The reboot listener command "action lookup-benchmark" runs it without a reboot.',
      'Opening a config that says "Yes" or "No" for lookup_benchmark turns it into true or false.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.308',
    date: 'December 11, 2026',
    title: 'Quotes added in one step, and a quote scanner',
    changes: [
      'Quotes: "Add quotes" above the packages, and "Add a quote PDF..." on each package, take one or more quote PDFs at once. Each is read, put on the package and vendor it fits (guessed from the file name, the letterhead and the parts it quotes), and checked. A vendor who wasn\'t asked is invited; one not on the job yet can be added by name.',
      'A vendor with no quote yet has a button on their row to add their PDF and check it. One whose PDF is attached but not read has a button to read it and check it.',
      'Scan quotes: a new tool, beside Add quotes and in the menu under your picture, reads quote PDFs into their lines and totals. Every line can be selected and has its own copy button. "Copy all" copies a table that pastes straight into Excel, and "Save as..." writes Excel (a sheet per quote), CSV or text. No project is needed.',
      'The quote check has a "Copy or save the lines" button that opens the same view.',
      'Agents can scan a quote PDF (quote.scan) and add one to the project in one step (quote.add).',
    ],
  ),
  ChangelogEntry(
    version: '0.5.307',
    date: 'December 11, 2026',
    title: 'Quotes read and checked, and an agent API',
    changes: [
      'Quotes: attach a vendor\'s quote PDF in "Quote returned" and the app reads it line by line, with no AI. It says how many lines it found and whether they add up to the quote\'s own subtotal, and fills in the total and quote number if they are blank. Read from Extron, CDW, One Diversified, Sehi, Granite, Howard and Perlmutter quotes.',
      'A Check button on each read quote compares it with the package: parts not quoted, short or extra quantities, lines that aren\'t on the job, unit prices more than 10% off the estimate, and rows whose math is wrong. Any line can be matched to a part by hand, or marked as not on the job.',
      'Best bid: the Quotes tab now ranks read quotes like for like, using the package quantities at each vendor\'s prices, with parts left out counted at the estimate and freight and fees added. Spares and missing parts no longer decide who is cheapest.',
      'A job made of survey rooms (such as BSS) is checked against its rooms\' equipment, priced from the catalog.',
      'Read with AI: when a quote can\'t be made to add up, or is a scan with no text, Azure OpenAI can read it instead. It only runs when you press it, since it sends the PDF to Azure.',
      'Reading the same quote number again with a different total says which one it replaces.',
      'Agent API: an AI agent or script on this PC can now fill in the open room, its estimate and the project while the app is running. Turn it on in App Config with "Allow agents to use this app". It\'s off unless you turn it on, and only this PC can connect, with a key the app writes to agent_api.json in its settings folder.',
      'An agent can open and save rooms and projects, set device counts, pick models, fill in settings, add, change and remove estimate lines, set prices and the scope of work, and search the catalog. Every change shows on screen straight away, goes on Undo, and isn\'t saved until the agent is told to save.',
      'A note at the bottom of the window says when an agent is editing. The guide for agents is documentation/AGENT_API.md.',
      'Agents can also read vendor quote PDFs onto the Quotes tab, check them against their package, and rank the bids.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.306',
    date: 'December 10, 2026',
    title: 'Mac and iOS',
    changes: [
      'Everything from 0.5.299 to 0.5.305, built for the Mac (notarized DMG) and the iPad and iPhone (TestFlight). Astra bookings in the room schedule work in these builds too.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.305',
    date: 'December 10, 2026',
    title: 'Driver tags that start with a dash',
    changes: [
      'Convert Extron drivers: a model-name tag that starts with a dash, such as -CSU, no longer stops the build with "argument --tag: expected one argument".',
    ],
  ),
  ChangelogEntry(
    version: '0.5.304',
    date: 'December 10, 2026',
    title: 'Free days, recommended, and a quicker app',
    changes: [
      'Find maintenance windows: a new Free days view shows each room\'s free stretches as small week calendars, like the Dashboard\'s planner. Free days are green, and clicking one puts the whole day on the timeline. Days not searched are gray.',
      'Free days: Recommended cards on top suggest the longest stretch, the first full Monday to Friday, the soonest, and, with several rooms, the week the most of them are free together. Put on the timeline adds all of its days at once.',
      'The app no longer freezes for several seconds after it starts or when you open Find maintenance windows: the class schedule is now read in the background, and "Reading the class schedule..." shows until it is in.',
      'Settings and the device pages check the shared folder far less often as they redraw, so they draw faster.',
      'Switching between design options no longer fails now and then with "that option is not on this room".',
    ],
  ),
  ChangelogEntry(
    version: '0.5.303',
    date: 'December 10, 2026',
    title: 'Driver vendor, and parts that left the job',
    changes: [
      'Convert Extron drivers, building a new driver: a Vendor box sets the manufacturer Global Configurator lists it under. Left blank, it keeps the original driver\'s.',
      'Deliveries: a part bought on a PO that has since been taken off every room shows by name with a warning and "not on the job", instead of a code like equipment|model:..., and the purchasing workbook says "(no longer on the job)" beside it.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.302',
    date: 'December 10, 2026',
    title: 'Message bars close cleanly',
    changes: [
      'A message at the bottom of the window no longer raises an error when it times out after the app has redrawn itself, such as after switching between the Classic and Auris styles.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.301',
    date: 'December 10, 2026',
    title: 'Delivered parts leave the quotes',
    changes: [
      'Deliveries: once all of a part has arrived and it was never sent out for quotes, it comes off its vendor package and stays out of every package, so it isn\'t quoted after you\'ve already bought it. It stays on the project, the Equipment list and AV procurement, and shows as Ordered, no quote. A part in a package that has already gone out to vendors keeps its place, and a one-off purchase changes nothing.',
      'Add equipment, cable, hardware and other items: at a large interface size the whole catalog list and its scrollbar show without scrolling the dialog. The notes at the top move into the (i) next to the title when the dialog is short.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.300',
    date: 'December 9, 2026',
    title: 'Astra bookings in the room schedule',
    changes: [
      'Maintenance windows: the finder adds Astra\'s bookings for the job\'s rooms over the dates shown, so events, make-ups, finals and moves the class schedule doesn\'t have count as the room being in use. A class both have shows once. Astra bookings show the term Astra, and a line under the toolbar says how many were added, or why none were.',
      'The project workbook\'s Class Schedule tab has the same Astra bookings for the rooms with maintenance windows.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.299',
    date: 'December 8 - 9, 2026',
    title: 'Convert Extron drivers, and build your own',
    changes: [
      'Devices: a Convert driver button beside Pick .py File turns an Extron .pkp driver into a ControlScript Python module. Windows and Mac, with Python 3.9 or later installed.',
      'Converting a .pkp makes a command sheet PDF laid out like the ones Extron ships with its modules: device specifications, the connection classes with examples, then every Set and status command with its values, qualifier keys and qualifier values, and an example call. It is named after the new module in the Documentation folder, so the Module manual button opens it, and the comm sheet the driver carries is saved beside it as <module>_comm_sheet.pdf.',
      'The conversion asks before replacing a module or PDF, and keeps a copy of the old file in your own app data. A module saved into the Python Modules folder shows up in the module list straight away, with a Use for this device button.',
      'Driver script to .pkp builds a new Extron driver. A .pkp runs Global Configurator\'s own kind of script, not a ControlScript module, so pick the original .pkp, then Save its script to edit... gives you its own script to change.',
      'Each new driver gets its own identity, so it never replaces or is mistaken for one already installed: a driver number not used beside it or in Global Configurator\'s driver library (for example extr_17_90001_v1_0_0.pkp), each model name ending with a word you choose (Custom unless you change it), and model version 1.0. Building again takes the next number. Drivers made this way have run on a live processor over TCP and SSH.',
      'The new driver is checked before it is saved: a script that isn\'t Global Configurator\'s kind, or that lacks the class a model runs, is refused with the reason. It\'s never saved into the driver library itself; the log says how to install it with Global Configurator closed.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.297',
    date: 'December 8, 2026',
    title: 'One toolbar on Racks',
    changes: [
      'Racks has one toolbar: Edit, Save AV Setup and Export PNG by the title, with Add rack, Add plate / shelf, Add other device, Fit to view, Recheck devices and the devices still to place under them. One Toolbar tab under it folds the lot, instead of a Rack buttons tab for half of it and a separate arrow for the rest.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.296',
    date: 'December 8, 2026',
    title: 'Floor Plan toolbar fits an iPad',
    changes: [
      'Floor Plan on an iPad in portrait, or any narrow window: the Sheet and Look groups go under the title at full width, each on one line, instead of being squeezed beside the title and piling up a button per line. Export PNG and Location report stay up on the title\'s line.',
      'The Collapse and Expand buttons beside a page\'s title are gone from Floor Plan, AV Flow, Cabling, Catalog, Flow Rules, Schema Editor and Racks: the Toolbar tab under each page\'s controls hides and shows them, and every bar keeps its own fold arrow.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.295',
    date: 'December 8, 2026',
    title: 'Hidden project bar out of the way',
    changes: [
      'The hidden project bar\'s tab has a row of its own above the page instead of hanging over it, so it no longer covers buttons like Recreate from config on Control Schematic.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.294',
    date: 'December 8, 2026',
    title: 'Quicker tab switching',
    changes: [
      'Switching tabs is quicker: the new page fades in over a tenth of a second instead of fading and zooming in over a quarter. On a big page like Cost, that meant redrawing the whole page as a see-through layer, frame after frame.',
      'A tab that takes a quarter of a second or more to draw notes which page and how long in the app\'s log, so you can find a slow page instead of guessing.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.293',
    date: 'December 8, 2026',
    title: 'Tabs that line up, and labeled collapse buttons',
    changes: [
      'The project bar\'s tab is centered on the page, the same as each page\'s own tabs, rather than on the whole window, so the arrows line up down the screen.',
      'Floor Plan: hiding the toolbar hides the Locations strip and the other bars under it too. Each keeps its own open or shut for when the toolbar comes back.',
      'The buttons beside a page\'s title are labeled Collapse and Expand (every bar on the page). On an iPhone they stay icon-only and finger-sized, so the title keeps its line.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.292',
    date: 'December 8, 2026',
    title: 'A compact hidden project bar, and stream encoders and decoders',
    changes: [
      'The hidden project bar keeps what you reach for most: its tab is one small hanging bar with Project on the left (in a room of a job, straight back to the job), Project bar in the middle to show it again, and Save on the right (the same save as the bar\'s, with its dot when there are unsaved changes).',
      'Catalog: Save catalog sits right beside the Device Editor title instead of at the far right, where the hidden project bar\'s tab could cover it.',
      'The collapse all and expand all buttons beside a page\'s title are one small outlined pair, and a section\'s arrow turns as it opens rather than swapping for a different arrow.',
      'Two new device families, Stream Encoders (SME 211) and Stream Decoders (SMD 101 and SMD 202), each with its own tab and driver. They\'re kept apart from Switchers because the switcher pages would send them ties they can\'t take. An encoder carries a Stream URL, which is what a decoder plays to show it.',
      'Device info editor: Wireless shows once in the Device family choices instead of twice.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.291',
    date: 'December 7, 2026',
    title: 'Quieter hide and show tabs',
    changes: [
      'A hidden bar\'s tab is quieter: its outline is open where it meets its line and fades in from the line\'s color to a soft accent, so it reads as part of the line rather than a bright box on it.',
      'With the project bar hidden, its tab hangs over the top of the page instead of taking a strip of its own, so the page starts right under the title bar. On an iPhone it keeps its strip, above the room picker.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.290',
    date: 'December 7, 2026',
    title: 'Edge tabs, and full screen at any Interface Size',
    changes: [
      'Every hide and show button is now a small tab hung from the edge of what it hides: under the project bar and each page\'s toolbar, and on the inside edge of each side panel. While it shows, the tab is a small arrow; once it is hidden, the tab is outlined and tinted in your accent color and names what it brings back ("Project bar", "Toolbar", a panel\'s name).',
      'The tabs on a toolbar\'s or panel\'s edge drag as well: click to hide or show, drag to resize. Pulling a folded panel\'s tab out brings the panel back.',
      'Build for deployment\'s full screen button fills the whole window at every Interface Size, edge to edge over the project bar, panels and tabs, and Restore brings back the usual box.',
      'At any Interface Size other than 100%, pages and windows are sized to the window as drawn, the way the CTS Dashboard does it. Dialogs and full-screen views no longer run off the window or stop short of it.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.289',
    date: 'December 5, 2026',
    title: 'Hide and show buttons in the CTS Dashboard\'s sidebar style',
    changes: [
      'The buttons that hide and show the side panels are the CTS Dashboard\'s sidebar button now: a small window with a band down the panel\'s side, filled in while the panel shows and empty while it is hidden. A left panel\'s band is on the left and a right panel\'s on the right. They replace the chevrons.',
      'The project bar\'s hide button, the "Project bar" strip that brings it back, the toolbar fold buttons and the Floor Plan\'s toolbar button use the same icon turned on its side, with the band along the top.',
      'They sit on a small rounded square that shows when the mouse is over them, with no round ripple, like the title bar\'s buttons.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.288',
    date: 'December 5, 2026',
    title: 'The title bar in the CTS Dashboard\'s new style',
    changes: [
      'The title bar\'s buttons (File, Undo, Redo, History, Revert, Screenshot, Search, Open in the CTS Dashboard, Team and the team chat) are redrawn the way the CTS Dashboard\'s are now: rounded icons with bolder lines, on a small rounded square that shows when the mouse is over them, with no round ripple.',
      'The File button\'s three lines have a shorter bottom line, and still fold into an X while the menu is open.',
      'Taking a screenshot gives the camera a quick shutter, and the camera shows itself open (filled in, on a soft accent square) while the annotation editor is open.',
      'The Team and chat buttons show themselves open in this app\'s own accent color. Before, they couldn\'t see the app\'s colors and showed the open look in a default purple.',
      'On iPad and iPhone the buttons are finger-sized, as before.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.287',
    date: 'December 5, 2026',
    title: 'Build and deploy without a build made first',
    changes: [
      'Build and deploy stays on when the distribution folder has no build for the picked rooms, or no distribution folder exists yet: it builds them and sends them out in one go.',
      'Only Deploy and Load in CSDU only wait for a build. When Deploy is off, its tooltip says to use Build and deploy.',
      'The note under Deploy with CSDU now says that Build and deploy builds the rooms with no build yet, instead of "build them first".',
    ],
  ),
  ChangelogEntry(
    version: '0.5.286',
    date: 'December 4, 2026',
    title: 'Team and chat buttons show when they\'re open, and move when something new comes in',
    changes: [
      'The Team and team chat buttons fill in, in the accent color on a soft square, while the team page or the chat is open.',
      'When someone else on the team comes online, the Team button\'s people give a little wave.',
      'The chat icon is redrawn in a rounded style with a smaller, tidier count. A new message makes the bubble hop, its lines write themselves in one after another, and the count pops once (it used to pulse three times). A mention shows as an @ count on the bubble.',
      'It all matches the CTS Dashboard and Instructor Contact. On iPad and iPhone the chat\'s floating button gets the new icon and count; the Team button is in your avatar\'s menu there, as before.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.285',
    date: 'December 4, 2026',
    title: 'Schedule per building or room; mismatches warned before deploying',
    changes: [
      'Schedule... sets a date and time for the picked rooms all together, per building (BSS, ARTS, and so on) or per room, all in one window.',
      'Each time starts at the current hour today, so the time picker opens near now.',
      'The deploy confirmation lists each scheduled time with its rooms.',
      'Scheduled runs wait in a list, soonest first, each with its own Cancel, and Cancel all when there is more than one.',
      'A run that comes due while another is still going waits for it to finish, then starts.',
      'Each scheduled run adds to the log instead of clearing it, so one window shows the whole night.',
      'Before a build or deployment, each room\'s project JSON is checked against what else is there. Anything out of step is listed in red in the confirmation (and in a warning before a plain Build, with Build anyway) and written to the log, scheduled runs included.',
      'What is checked: a missing or unreadable project JSON; a system name that is not the room; processor1 not the primary device; a processor or spdevice the project does not have; a LAN address that is not the one in processors.json; a touch panel with no layout or one not in the layout folders.',
      'The GUI is checked too: a touch panel whose layout looks made for another model (a TLP Pro 725T with 1025M_NAV.gdl), and names in the room\'s src/ui python whose ID is not the one in the WhereUsed sheet being sent (as with BSS108\'s Lbl_Select_Source, 673 in tlp.py but 131 in the sheet).',
      'The Room JSON tab lists the same checks.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.284',
    date: 'December 4, 2026',
    title: 'Deploy with CSDU: a WhereUsed sheet for each touch panel, and stuck rooms',
    changes: [
      'A room with more than one touch panel sends a WhereUsed sheet for each. The panels come from the room\'s JSON (rooms/<Room>/code/<Room>.json): every device with a layout, by its alias. Each panel\'s sheet is the one named <alias>_WhereUsedReportSheet.csv, such as MainTLP_WhereUsedReportSheet.csv (the only name the program reads for that panel), from the room\'s upload_to_root, else the template base.',
      'Choose for all and Per room... now set a sheet per touch panel. Choosing a sheet not named for its panel warns at once, with Choose another or Use it anyway; capitals count.',
      'Before a deployment, a panel with no sheet, a sheet not named for its panel, or a chosen sheet that has gone is listed under the WhereUsed option, in the deploy confirmation, and in the log.',
      'Look up... picks the touch panel when a room has more than one.',
      'Sheets chosen in 0.5.282 and 0.5.283 carry over, filed under the panel their name is for (MainTLP if the name does not say).',
      'Dragging the log taller scrolls the window along, so the bar stays in sight.',
      'A room stuck in CSDU no longer holds the queue for 20 minutes. When CSDU says nothing for 5 minutes mid-deployment, Build for Deployment asks (with a notification) whether to keep waiting: Wait 5 more minutes, or Stop this room. With no answer in 2 minutes the room is stopped, the stuck background CSDU is closed so the next room starts fresh, and the queue goes on (unless Stop on failure is on).',
      'After a room is stopped that way, its processor\'s logs are read to see whether the project loaded anyway: a log written after CSDU went quiet means the program is running; nothing new means it probably isn\'t.',
      'If CSDU stalls, check the room and try once more (on by default): a stopped room whose program is not running is deployed once more after the queue, with debug logging turned on (active_debug_server in the config.json sent to it; the room\'s own config.json is left as it is).',
      'A CSDU left running from an earlier deployment no longer makes the next one fail with "CSDU is busy". Before a deployment, a CSDU already running (hidden, or on your desktop when deploying in the background) is shown with when it started, with Close CSDU and deploy or Deploy anyway.',
      'CSDU busy partway through the queue is its own result now. The queue stops and asks to close CSDU and try that room and the ones after it again in 30 seconds.',
      'Both questions answer themselves after 2 minutes: CSDU is closed and the deployment goes on, so a scheduled run with nobody at the PC still finishes.',
      'When a room fails, stalls, times out or finds CSDU busy, the log lists any CSDU crash, hang or error Windows recorded in its Application log while the room was deploying.',
      'Closing Room Config Builder while CSDU is running asks whether to close CSDU too (Close CSDU, Leave it running, or the X to keep the app open).',
      'After a deployment the processor\'s logs are read again every 30 seconds until the program says "System is running" or stops on an error, for up to 5 minutes on a full deployment (a touch panel\'s GUI takes a while to sync) and 2 minutes for code only.',
      'Each room\'s log viewer has a full screen button and a grip in its corner to drag it bigger or smaller.',
      'Pop-up windows close with an X in the top right corner instead of a Close or Done button at the bottom.',
      'New Room JSON tab (after Raw JSON) to make and edit the room\'s ControlScript project JSON (rooms/<Room>/code/<Room>.json) and its RoomConfig.json addresses. Start one from another room\'s project (names and addresses renamed for this room, its LAN addresses left to fill) or from a processor and touch panel. Add devices from the ControlScript extension\'s 213 Extron models; a second touch panel becomes MainTLP2, and so on.',
      'Renaming an alias on the Room JSON tab carries it everywhere: the primary device, RoomConfig.json, every address that points to it, and the room config\'s processor and spdevice entries. A touch panel says which WhereUsed sheet name it needs.',
      'The Room JSON tab lists what is out of step: a system name that is not the room, processor1 not the primary device, a processor or spdevice the project does not have, a LAN address that is not the one in processors.json, a panel with no layout or no WhereUsed sheet. Where there is one fix, a button applies it.',
      'Saving on the Room JSON tab backs up the old files to the room\'s room_json_backups folder first.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.283',
    date: 'December 4, 2026',
    title: 'Deploy with CSDU: WhereUsed "not found" explained',
    changes: [
      'When a processor\'s log says a WhereUsed button or label was not found, the deployment log now says what it is: its name in the room\'s python (src/ui/tlp.py and the like), what the WhereUsed sheet that was sent has at that ID (name, type and page), and where the sheet has that name if the ID differs. A different ID means src/ui is out of date with the sheet.',
      'Look up... (under the WhereUsed option) finds any control by ID or name, in any room: its python name and its type, name and page in the WhereUsed sheet.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.282',
    date: 'December 4, 2026',
    title: 'Build for Deployment keeps your folders and WhereUsed choices',
    changes: [
      'Build for Deployment opens on the template folder you set, even when the open room comes from another template. The open room\'s template is used only until one is set.',
      'The WhereUsed sheet chosen for all rooms, and the ones changed per room, are kept between sessions. A chosen sheet that has since gone is skipped and the room sends its own, with a line in the log.',
      'Build for Deployment closes from an X at the top right, next to full screen; the Close button at the bottom is gone. The X is off while a build, a deployment or a scheduled start is under way.',
      'The bar under the log drags smoothly: it moves as soon as the mouse does and stays under the pointer, has a larger grip, and lights up when the mouse is over it.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.281',
    date: 'December 4, 2026',
    title: 'Deploy with CSDU: scheduled starts, WhereUsed per room, a log you can resize',
    changes: [
      'Schedule... sets a deployment going at a day and time, such as Saturday at 3 AM: either build then deploy, or deploy the builds already made. It is confirmed when set, counts down on screen and can be canceled. The app and the Build for Deployment window must stay open and the PC awake.',
      'The WhereUsed sheet can be chosen for every room, then changed for some (Per room...). Rooms left alone still send their own, else the template\'s base one.',
      'The log has a bar under it to drag it taller or shorter, and keeps that height.',
      'Show CSDU messages hides or shows CSDU\'s own messages in the log. The saved deployment logs always keep them.',
      'The template and distribution folders are in App Config > Files and folders, and a template found from the open room is remembered, so Build for Deployment has them as soon as the app opens.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.280',
    date: 'December 4, 2026',
    title: 'Deploy with CSDU: code-only queues go on, progress bars, timed log',
    changes: [
      'A Code only deployment of several rooms stopped after the first. CSDU ends a code-only deployment with "Deploy code only is successfully completed." instead of "Project deployment completed.", so the room was taken as unanswered, waited out the 20-minute limit and the rest were skipped. Both endings are now read, and so are CSDU\'s code-only and validation failures.',
      'Rooms now go out with a pause between them (20 s, counted down on screen), and each room\'s program and debug logs are read while the next room deploys rather than before it starts. The queue finishes once the last log check is in.',
      'A progress bar for the whole queue and one for each room, with what each room is doing: waiting its turn, sending files, opening in CSDU, deploying (with CSDU\'s messages so far), and the countdown to reading its logs.',
      'Every line of the output during a deployment starts with the time it happened, in the dialog and in the saved deploy logs.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.279',
    date: 'December 4, 2026',
    title: 'Build for Deployment: rooms by building, full screen, saved deployment logs',
    changes: [
      'Rooms are listed under their buildings, each by its code and full name from buildings.json, and each building folds open and shut. Its checkbox picks every room in it, so a whole building can be built and deployed in one go.',
      'A full screen button by the title fills the window, and Build for Deployment opens that way again next time.',
      'Send config.json first and Send the WhereUsed sheet first are now separate switches, both on unless turned off. Whichever is on still goes before CSDU starts.',
      'Every deployment is kept in its own folder by date, under the distribution folder\'s deployments folder: the whole run\'s log and a summary, and a folder per room with its deploy log beside the program and debug logs pulled from its processor. A rebuild of the room no longer wipes them.',
      'Each deployed room has a Logs button that shows its deploy log and processor logs, errors in red and warnings in orange.',
      'The scroll bar no longer sits on top of the dialog\'s content.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.278',
    date: 'December 4, 2026',
    title: 'Deploy rooms through CSDU, in the background, with a log check after',
    changes: [
      'Build for Deployment has a Deploy with CSDU section (Windows only; it is not shown on a Mac, iPad or iPhone). Pick rooms, then Deploy sends their builds in the distribution folder to their processors through the ControlScript Deployment Utility one room after another. Build and deploy builds them first and sends only the ones that pass their check. Load in CSDU only opens each project in CSDU without deploying. A real deployment always asks first and lists each room with its processor\'s address.',
      'Run in the background (on by default): CSDU works on a hidden Windows desktop, so its window and file dialog never take the screen, keyboard or mouse, and the PC stays free to use. Close CSDU first if it is open on the desktop; the queue says so if it is. Problems show as Windows notifications, and a summary shows when the queue ends.',
      'Every deployment starts the same way: before CSDU is run for a room, its config.json and WhereUsed sheet go to the processor\'s root over SFTP, from the room\'s upload_to_root (the WhereUsed sheet falls back to the template\'s base/assets/upload_to_root), with the address and password in processors.json. A room that is not in processors.json, or whose files cannot be sent, is not deployed.',
      'After each room deploys, the program gets 60 seconds to start, then its program logs and debug logs written since the deployment are pulled into the room\'s build folder (logs) and read for errors and warnings, which show under the room and in a notification.',
      'Safety: the project CSDU has loaded is checked against the room before Deploy is pressed, and the queue stops if CSDU starts deploying a different system, if CSDU wants an answer, or (with Stop at the first room that fails) at any failure.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.277',
    date: 'November 30, 2026',
    title: 'iPad and iPhone: python modules and device manuals from the share again',
    changes: [
      'A Python Modules Path with no modules in it on this device gives way to the Root Folder\'s devices folder when that has them, as the Root Folder already did for the catalog. An iPhone had sent its own path to the shared settings and an iPad took it, so its module lists, keep-alive commands and device manuals were all empty.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.276',
    date: 'November 30, 2026',
    title: 'No more long freezes when a teammate is online',
    changes: [
      'The window could stop responding for 10 to 40 seconds at a time while other people on the team were signed in. For each change in the team folder, Windows had the app check the changed file on the UI thread, and a slow file share held the whole window until it answered. Team presence, chat and claims now watch the team folder from a background thread, so a slow share can delay a teammate\'s update but no longer freezes the window (the same fix as the CTS Dashboard 1.71.1).',
    ],
  ),
  ChangelogEntry(
    version: '0.5.275',
    date: 'November 30, 2026',
    title: 'iPad and iPhone: no moving line under the module; the team strip keeps clear of export',
    changes: [
      'Devices: the Keep Alive Command reads its module\'s commands once and keeps them, and shows the dropdown with "Reading commands..." while it does. It read them again every time the page redrew, with a spinner that on an iPad never settled and showed as a moving line across the row.',
      'iPhone: the people on the project bar fit the space beside the room button (as many faces as fit, then +N) and no longer run over the export button.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.274',
    date: 'November 30, 2026',
    title: 'iPhone: package names in full; the tab bar in the side rail\'s order',
    changes: [
      'iPhone: a package\'s name (with the awarded vendor in front) has a line of its own under the package\'s buttons, and wraps instead of being cut off.',
      'iPhone: the tabs along the bottom are in the same order as the side rail on the desktop and the iPad (Cost, Lifecycle, Wizard, Devices, System and on down to Flow Rules) instead of the most-used ones first.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.273',
    date: 'November 30, 2026',
    title: 'iPhone: the order of the packages is set in a list of its own',
    changes: [
      'iPhone: the handle on a package opens Package order, with one line per package. Drag a line by its finger-sized handle or a long press anywhere on it. Before, you dragged the whole card, which is taller than the screen once open. A wider screen still drags the cards.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.272',
    date: 'November 30, 2026',
    title: 'iPhone: quotes and the award read in full; Open in the CTS Dashboard works',
    changes: [
      'iPhone: a package\'s award line ("Awarded · sent to ... · awarded to ... on PO-...") wraps instead of being cut off.',
      'iPhone: each vendor\'s quote is stacked: the vendor\'s whole name with its buttons, then the price and how far it is from the job\'s figure, then when they promised it. Before, it was four columns cut to a few letters. A wide screen keeps the columns.',
      'iPhone and iPad: Open in the CTS Dashboard (the room tag, the team page and the top bar) opens the dashboard app at the room through its link, instead of saying the dashboard was not found. The dashboard app needs its matching update to answer it.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.271',
    date: 'November 30, 2026',
    title: 'Mac: plans saved on a PC open, and passwords are remembered',
    changes: [
      'Mac: a plan added on a PC from its own disk (C:\\...) is no longer looked for inside the job\'s folder. One in Box opens from Box Drive (~/Library/CloudStorage/Box-Box); any other is shown with its PC path and marked missing.',
      'Mac: saved passwords go in the login keychain, so they\'re remembered. The keychain the app used before needs a provisioning profile the Mac build doesn\'t have, so every save failed.',
      'Mac: Settings says "Signed in to this Mac" rather than "Signed in to Windows".',
    ],
  ),
  ChangelogEntry(
    version: '0.5.270',
    date: 'November 29, 2026',
    title: 'iPhone: the equipment list\'s figures have room at any text size',
    changes: [
      'iPhone: a part\'s pin, change-out and edit buttons are one menu at the end of the price line, so the quantity, unit price and extended price have the width to be read.',
      'iPhone: the quantity column grows with the text size, so "1 spare" stays on one line, and the unit and extended prices have a gap between them.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.269',
    date: 'November 29, 2026',
    title: 'iPhone: the equipment list\'s prices are readable',
    changes: [
      'iPhone: on the equipment list the quantity has a column of its own width, so "1 spare" sits under the count instead of wrapping, and the unit price and extended price get the rest of the line.',
      'A price range ("\$700.00-\$999.00") goes onto two lines where the column is narrow (on an iPhone or an iPad) instead of being shrunk until it can\'t be read.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.268',
    date: 'November 29, 2026',
    title: 'Every report as a PDF with a preview; equipment columns line up on iPad and iPhone; tap a timeline date',
    changes: [
      'Every report can be made as a PDF and is shown full screen before it is saved: the device report, the AV report, the location report, the cable run schedule, every tab\'s export, the maintenance windows, the timeline, the responsibility matrix, the procurement log and the building and campus replacement plans. Room reports carry their drawings after the tables.',
      'Report PDFs: a list of facts about the room reads across the page in labeled blocks instead of a two-column table headed Value, and a column that is blank on every row is left off so the rest have room.',
      'Equipment list on an iPad: each part is two lines, the name and its buttons over the figures, with headings above that line up with them. On an iPhone it is three lines, with the name across the whole row.',
      'Timeline: tap any date on the rail to see what\'s on that day: the phase and its notes, the quote package and who quoted, the walkthrough, a to-do in full, and the parts that have to be ordered then.',
      'Responsibility matrix: a cutsheet chosen from outside the job folder is copied into a Cutsheets folder beside the project file, so every computer and the iPad can open it. A link to one PC\'s C: drive finds the file by name in that folder, and says what to do when it is not there.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.267',
    date: 'November 29, 2026',
    title: 'iPad: the equipment list\'s prices and vendor are readable',
    changes: [
      'iPad (and any window under 1100 pixels wide): each part on the equipment list puts its quantity, unit price, extended price, vendor and dates on a line of their own under the name, instead of squeezing them into narrow columns that broke prices across two lines and cut the vendor short.',
      'A price never breaks across two lines: in a tight column it shrinks to fit.',
      'Picking a part\'s vendor package shows every package name whole, with a check by the current one, instead of a menu as narrow as the column.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.266',
    date: 'November 24, 2026',
    title: 'iPad and iPhone: the avatar menu and bigger buttons; sync job by job; Walls: double-tap to measure',
    changes: [
      'iPad and iPhone: Team, Search, Find on this page, Notes, History and Revert are in your avatar\'s menu at the top right, so Undo and Redo are no longer cut off. The avatar shows how many of the team are online.',
      'iPad: the top bar and the project bar have bigger, finger-sized buttons, the Project button is larger, and a small gap sits between the two bars.',
      'iPad: the "saved - Combine" message has a line of its own under the project bar, so it no longer covers Save and the bar\'s other buttons.',
      'iPad and iPhone: the CTS share panel lists each job kept on the device. Turn one off to stop syncing it (its files stay, and its changes wait), or press its sync button to sync that job alone.',
      'Screenshot & annotate takes the whole screen: the bars, the tabs and the page. "Just the page" under the camera takes the page alone, as before.',
      'iPhone: on the Project page, All parts / By room (Equipment) and the room order on Labor are chips that wrap, each label whole and on one line, and the parts search has the width to itself with the sort under it.',
      'Project, Priorities and funding: "Replaces everything" (or the list it replaces) is shown whole, onto a second line on a narrow screen, rather than cut off.',
      'iPhone: on Equipment, each part\'s package (Room hardware, Extron direct...) has the width for its whole name rather than being cut off.',
      'Every zoom in / zoom out button is the large, finger-sized one, on iPad, iPhone and the desktop: the campus and project calendars (Lifecycle, Timeline, Procurement, Responsibility), the AV flow and floor plan drawings, Walls and the document viewer, as Annotate\'s already were.',
      'Campus on iPad and iPhone: the campus\'s buttons (Add jobs, Undo, Redo, Open, Save, Hand over) have a line of their own under the Campus button, which they ran under. On iPhone the zoom buttons drop under the Cycle picker, and each building\'s name has nearly half the width and two lines, so it reads in full instead of "Acker Gymn...".',
      'Walls: with an item selected, double-tap (or double-click) another to measure to it. It\'s easier than the long press, which still works, and so does Shift+click.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.265',
    date: 'November 24, 2026',
    title: 'Asks to save before a Windows sign-out; clearer Google Sheet errors',
    changes: [
      'Signing out of Windows or shutting down with unsaved work no longer closes the app without asking: Windows lists it as preventing sign-out, a recovery copy is written at once, and the app asks whether to save, the same as its close button.',
      'Online copy: a Google client set up with no client secret now says so, instead of saying you\'re not signed in to Google, and a Google Sheet that was not updated is no longer described as a file that is open or locked.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.264',
    date: 'November 24, 2026',
    title: 'Cost: automatic device names copy and edit',
    changes: [
      'Cost: a device named automatically can have its name copied or edited. Click into the name box and the default name is there, all selected. Leave it unchanged and it stays the automatic name.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.263',
    date: 'November 24, 2026',
    title: 'Annotate: larger zoom buttons on the desktop too',
    changes: [
      'Annotate: the zoom out, zoom in, fit and actual-size buttons over the picture are the larger, finger-sized ones on the desktop as well as on iPad and iPhone, with a larger zoom percentage, the same as in the CTS Dashboard.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.262',
    date: 'November 23, 2026',
    title: 'iPad and iPhone: a Notes button; iPhone: the room name on its own line',
    changes: [
      'iPad and iPhone: a Notes button on the top bar opens the floating notes, the same as Ctrl+N on the desktop.',
      'iPhone: the job and room name has a line of its own under the project bar, where the bar\'s buttons had squeezed it out of sight.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.261',
    date: 'November 23, 2026',
    title: 'iPhone: the screenshot button is back',
    changes: [
      'iPhone: the camera (Screenshot & annotate) is on the top bar again. It had been left off to save room, which left you no way to annotate the screen.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.260',
    date: 'November 23, 2026',
    title: 'iPhone: the team list, duplicate parts and annotate zoom',
    changes: [
      'Team on an iPhone: each person is a row of their own with every app they have open listed under them at full width, instead of a table squeezed to a few letters a column.',
      'Catalog: in Duplicate part numbers the "Removes ..." note sits over the Merge button rather than beside it, so on a phone it reads across instead of a letter a line.',
      'Annotate on iPad and iPhone: the zoom buttons and percentage are finger-sized.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.259',
    date: 'November 23, 2026',
    title: 'Walls: measure to the floor or the ceiling',
    changes: [
      'Walls: Measure to lists the floor and the ceiling. Pick one with an item selected to read its bottom, center and top above the floor, or the space from each up to the ceiling, and the drawing draws the height.',
      'Walls: the ceiling height (CLG) is also labeled at the wall\'s left end, by the height ruler, so it shows with the wall zoomed in.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.258',
    date: 'November 23, 2026',
    title: 'iPhone: Combine gets its own line',
    changes: [
      'iPhone: the "saved - Combine" button for somebody else\'s save sits on its own line under the project bar, so it no longer covers the bar\'s Save and share buttons.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.257',
    date: 'November 23, 2026',
    title: 'Settings no longer freezes when the file share is down',
    changes: [
      'Settings: the update folder line no longer freezes the window while the file share is unavailable. The folder is checked in the background and the line updates when it answers.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.256',
    date: 'November 23, 2026',
    title: 'Walls on iPhone: Mounting draws, and walls open zoomed in',
    changes: [
      'Walls on an iPhone: Mounting no longer draws as "This part of the page could not be drawn". With its buttons taller than the page, the page scrolls: the buttons go up and away and the wall and its list fill the screen under them.',
      'iPad and iPhone: a wall opens zoomed to the wall itself, readable without pinching, once per wall and per view. Fit still shows the whole sheet.',
      'Mounting: the schedule is drawn over the drawing, so a selected item running past the wall\'s end (surface mount conduit, say) no longer draws its outline across the table.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.255',
    date: 'November 23, 2026',
    title: 'Center on wall centers the mount plate',
    changes: [
      'Walls: Center on wall puts a mounted display\'s wall plate dead center (the same distance from each end), even when its VESA holes sit a hair off the screen\'s middle, as on the Newline Q Pro 86.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.254',
    date: 'November 20, 2026',
    title: 'XPA U 1004 SB priced to Extron\'s quote',
    changes: [
      'Catalog: the Extron XPA U 1004 SB amplifier (60-1301-01) now lists at \$1,600 with an education price of \$935.01, matching Extron\'s quote; it was priced at \$1,450.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.253',
    date: 'November 20, 2026',
    title: 'Notes open in a large box',
    changes: [
      'Notes and to do items open in a large box to read, scroll and edit in, with Done and Cancel: a tap on the box on an iPad or iPhone, the expand button at the box\'s right on a desktop. This works on the job\'s and each room\'s notes, to do items and how they were resolved, a room\'s notes on the room list, a vendor\'s, a plan\'s and a spare\'s notes, and a catalog entry\'s.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.252',
    date: 'November 20, 2026',
    title: 'Hide job details on the desktop too',
    changes: [
      'Project tab, every device: Hide job details sits beside Refresh and Where it stands, and folds the name, stakeholder, buildings, build date and totals to one line with the job and its total. It stays folded as you move between panes; click the line to open it again.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.251',
    date: 'November 20, 2026',
    title: 'Fold the job details on iPad and iPhone',
    changes: [
      'iPad and iPhone, Project tab: Hide job details folds the name, stakeholder, buildings, build date and totals to one line with the job and its total. It stays folded as you move between Rooms, Plans, Timeline and the rest; tap the line to open it again.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.250',
    date: 'November 20, 2026',
    title: 'Open folder on iPad and iPhone opens the Files app',
    changes: [
      'iPad and iPhone: Open folder (on the bar after a save, and anywhere else the app offers one) opens the Files app at that folder, instead of a red note giving the folder\'s Windows path. If iOS won\'t open it, the note says where it is in the Files app.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.249',
    date: 'November 20, 2026',
    title: 'iPhone: the job\'s pages fit',
    changes: [
      'The room picker stays across the top on every tab while a job is open, so another room is one tap away from the Cost or Lifecycle page.',
      'Project > Plans: a plan added on a PC shows its file name rather than the whole C:\\ path, and on a phone its buttons go under the name and the two boxes stack.',
      'Project > Timeline: Take me there no longer leaves a scroll bar across the middle of the rail (the bar sits under the dates), and the job list puts each note on its own line with its date, status and invite under it.',
      'Project > Quotes: on a phone each package\'s quote status and its line count and total go on a line under its name instead of off the right edge.',
      'Project > To do: the note to add has the full width, and each item\'s room, age and due date wrap instead of running off the screen.',
      'Project > Lifecycle: on a phone each room\'s figures and its budget for each year go under its name, so all of it shows.',
      'A room\'s Lifecycle, when it falls due: only as many years are labeled as the line has room for.',
      'Cost on a phone: Qty and Spares sit side by side in equal halves, with Total and Unit price under them and the line\'s money on the right.',
      'Racks with nothing in them scroll on a short screen.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.248',
    date: 'November 20, 2026',
    title: 'iPhone: every page readable with a job open',
    changes: [
      'The tab bar along the bottom gives each tab its own label width, so Lifecycle, Floor Plan, Raw JSON and Schematic no longer run into each other.',
      'Devices: the device\'s name sits over its buttons instead of running down the page a letter a line; the model and module pickers take the full width with their buttons under them; and the device tabs across the top have the whole width, with By type and Manuals on a line above.',
      'System: the title and Check Defaults share the line properly, and each setting\'s label has the row\'s width, the info and delete buttons closed up beside it.',
      'Lifecycle: the replacement-year grid opens at full size on a phone and scrolls sideways, rather than shrunk to fit; the cost chart labels only as many years as fit, and the last is no longer cut off.',
      'Wizard: Building and Room number each have a line of their own on a phone, and a long building name wraps onto a second line.',
      'Cabling: the runs left off the sheet note folds to one line with the arrow beside it, and stays folded.',
      'Cost: the Rack hardware note sits under its heading, full width.',
      'Project > Rooms, Budget: Add the rooms estimate as planned is now Add rooms estimate, with the figure on its tooltip.',
      'The job briefing\'s timeline labels only the months that fit, so they no longer print over each other; Open Recent stays on the screen.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.247',
    date: 'November 20, 2026',
    title: 'Nothing cut off on a small iPhone; offline switches ask first',
    changes: [
      'iPad and iPhone: sliding Keep every job offline or Keep device manuals offline, on or off, now asks first, saying what it will bring down or stop keeping.',
      'Catalog on an iPhone: the Device Editor title has a line of its own instead of being cut to "De...", with the fold buttons and Save catalog under it.',
      'Page titles wrap onto a second line rather than being cut short on a narrow screen.',
      'On a small iPhone, nothing runs off the edge any more: the Cost page\'s Build the control side button puts its note underneath, the Floor Plan title gives way to its buttons, the Schema Editor\'s buttons go under its heading, Config JSON\'s status wraps, and AV Flow Rules scrolls its heading away on a short screen.',
      'First-time setup on a phone: the File server path has the box\'s width, with Set to file server under it.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.246',
    date: 'November 20, 2026',
    title: 'Options read clearly on the rooms budget',
    changes: [
      'Project > Rooms, Priority and funding: the Options column is wider and its heading stays on one line, instead of breaking into pieces at the iPad\'s larger type.',
      'The Budget card\'s Options by room list puts each option\'s price under its name, so the name has the width of the row instead of a narrow strip beside the price.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.245',
    date: 'November 20, 2026',
    title: 'Budget figures keep their commas',
    changes: [
      'The project\'s total budget, each budget line\'s amount and each room\'s funding target show their thousands commas all the time, while you type as well as after, so 250000 reads as 250,000. A figure pasted with a currency sign or commas is taken as it is.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.244',
    date: 'November 20, 2026',
    title: 'Settings sync keeps each device\'s own folders',
    changes: [
      'Settings sync no longer carries folders and files between an iPad, iPhone or Mac and your PCs, either way. An iPad\'s Root Folder synced to a PC had it price jobs off the catalog built into the app instead of the shared one, so its totals came out more than \$100,000 low. A PC that already took one clears it at start-up.',
      'A Root Folder with no catalog in it (one folder too high on the iPad, say) now reads the shared Configurator_Files catalog instead of the one built into the app.',
      'A device still pricing off the built-in catalog records no room totals on the job and publishes no online copy. When the same unchanged room prices lower on one device than the job recorded, the higher figure is kept.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.243',
    date: 'November 20, 2026',
    title: 'Pulls from the online copy listed by room',
    changes: [
      'Bring back from the online copy (the Google Sheet or the synced workbook) now lists what it found by room and by part of the job (each room, Parts, Deliveries, Purchase orders, and any other tab) instead of one long list. Each says how many lines were added, removed and changed, names what was added, and opens to show the changes themselves. A long pull starts with every group closed.',
      'The history file kept beside the project lists each pull the same way, a heading per room or section with what was added.',
      'Project > Equipment on an iPhone: each part\'s name, rooms and notes take the full width of the row, and the quantity, prices, vendor and order dates wrap underneath, instead of the name being squeezed into a narrow strip. The headings above still sort.',
      'iPad and iPhone: Discard changes and resync, in the CTS share panel, throws away every change on the device the share hasn\'t got, files waiting for review too, and takes the share\'s versions. Offline, a job file goes back to how it was last synced and the newest versions come down when the share answers. The open job is read again, and the device\'s versions are kept on it first.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.242',
    date: 'November 20, 2026',
    title: 'Your logo on every device; take all from the share',
    changes: [
      'The estimate and quote request PDFs on an iPad or iPhone carry the '
          'logo set on the desktop. A logo picked from a PC\'s own drive is '
          'now put on the share under your login when the app starts, where '
          'every device looks for it, and a logo already on the share is '
          'found from the iPad as well.',
      'Combining: where several places were changed on both sides, Take all '
          'from the share (or Keep all of yours) chooses every one at once. '
          'Nothing is combined until you press Combine.',
      'Combining on a phone: Approve all and Approve none go under the count '
          'when they do not fit beside it, instead of running off the screen.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.241',
    date: 'November 20, 2026',
    title: 'iPad and iPhone: jobs kept on the device open offline',
    changes: [
      'Opened with no network, the app now works from the copy kept on the '
          'device. Before, it only did so when the share was slow to answer; '
          'with the share simply gone it started with no share at all and '
          'nothing kept could be opened.',
      'Recent jobs and rooms open from the device copy while offline, instead '
          'of saying the file is not there any more.',
      'A job or room open when the network drops is saved to the device copy '
          'from then on, and sent to the share when it answers again; edits '
          'not yet saved are kept.',
      'Paths remembered from an earlier connection to the share still find '
          'their files after iOS reconnects it under a new name.',
      'Room photos that iOS refused to copy from the share ("Operation not '
          'permitted") now come down too.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.240',
    date: 'November 19, 2026',
    title: 'Add to room from the catalog; the add list at any size',
    changes: [
      'Add equipment, cable, hardware and other items: the catalog list always has room to show its matches. At a large interface size it had none: the notes and boxes around it took the whole dialog and no items showed. The dialog now scrolls, the list keeps a height of its own, and the In kind box wraps rather than running off.',
      'Catalog: Add to room, beside Duplicate, puts the item on a room estimate (the open room, or any room on the open job) with how many. The open room takes it with Undo; another room has its cost file written.',
      'Compare rooms: copying items or quantities across closes the window, and the app says what was copied.',
      'Quote requests open on PDF, listed first, rather than Excel.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.239',
    date: 'November 19, 2026',
    title: 'A narrower tab rail on a small window; PDF columns that hold; the budget in one place',
    changes: [
      'The Tabs rail drops to its narrowest, icons only, when the window is made smaller, and goes back to the width it was given when the window widens again.',
      'Quote request PDF: with the Rooms column on, the headings and figures keep their size and width: Qty and the prices get a fixed width, the text columns share the rest, and the rooms wrap onto more lines instead of squeezing everything else.',
      'Project > Rooms, Priority list: Expand all, Collapse all and the room sort sit under the Priority list | All rooms switch, as the All rooms controls do.',
      'Project > Rooms: the budget lives in the Budget card. The maximum is set and locked there, and what the priorities set aside, what is free or over, and the breakdowns by who pays and which department show under it as Funding. Priorities and funding keeps the priority groups.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.238',
    date: 'November 19, 2026',
    title: 'Catalog on a phone, larger type, the chat button stays',
    changes: [
      'iPhone: the Catalog is the model list or the entry, each the full width; pick a model to open it and the bar over it goes back. Model, Manufacturer and Part number are one to a line.',
      'iPad and iPhone: the Catalog\'s nine buttons are New device, New cost item and a More menu (Education prices, Merge, Tidy categories, Priced on, Export, Reload); duplicate part numbers still show in red.',
      'iPad and iPhone: the text is a size larger by default, and a touch more on a phone.',
      'iPhone: dialogs reach nearly edge to edge, and the avatar menu is wide enough for a whole campus address; your name and address read in full ink and open your profile.',
      'The team chat button no longer hides on a page that is only a little taller than the screen, like the start page on a phone. It only steps aside once you\'ve really scrolled down.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.237',
    date: 'November 19, 2026',
    title: 'Room names readable on a phone',
    changes: [
      'iPhone: in All rooms, a room\'s name has the first line to itself, with its total and its buttons on the line under it. Side by side, the name was squeezed to a letter a line.',
      'iPhone: the Budget card\'s Total budget box shrinks to fit beside its title, and the job\'s Buildings field has a line of its own, with the project number and tax rate under it.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.236',
    date: 'November 19, 2026',
    title: 'Priorities and funding on a phone',
    changes: [
      'iPhone: the Priorities and funding card keeps its title on a line of its own, with Expand all, Collapse all and the Maximum under it, instead of one row that squeezed the title to a letter a line.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.235',
    date: 'November 19, 2026',
    title: 'Notes on the iPad',
    changes: [
      'iPad and iPhone: the notes panel has no pop-out button. iOS runs one copy of the app, so there the panel is the notes window.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.234',
    date: 'November 19, 2026',
    title: 'A notes window (Ctrl+N)',
    changes: [
      'Ctrl+N opens a notes panel that floats over the app and can be dragged and resized anywhere in it. It writes straight into the open room\u2019s cost notes, or the project notes on the Project tab, and follows you as you move between them. Ctrl+N again closes it. The key can be changed under App Config > Keyboard shortcuts (Notes window).',
      'Pop out (the arrow in its title bar) moves the notes into a window of their own, like the CTS Dashboard\u2019s terminal and network windows. What is typed in either one shows in the other, and Back into the app docks it again. The window closes with the app.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.233',
    date: 'November 19, 2026',
    title: 'Priority list or all rooms; quote requests without prices',
    changes: [
      'Design options: the design being switched to shows a small spinner on its button until it is the room, and the others wait until the switch is done.',
      'Project > Rooms: a Priority list | All rooms switch above them shows one list at a time. The priority groups start open, with Expand all and Collapse all on the Priorities and funding card; the room list has its sort and its own Expand all and Collapse all right above it.',
      'Quote requests: a Show pricing switch on each quote, off by default, so the request lists unit counts only. Switched on, it adds our unit and extended prices and the estimated total for the quote.',
      'Cost page: the Device box is outlined only while it shows a name the app made up: a model, a category or a config device number. Typing a name makes it a normal box at once, and the name is kept on the line; blanking it puts an automatic name back on the device and the outline returns.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.232',
    date: 'November 19, 2026',
    title: 'Design options switch at a click, and keep their own totals',
    changes: [
      'Design options: clicking another design switches to it straight away, with no question first. The room is still saved before it changes, and the design it was is kept as it is.',
      'Design options: the totals no longer swap when you click between designs. The repricing that runs after a save waits until a switch is finished, and is not written if the room has changed design in the meantime.',
      'iPad: the share and offline-copy paths are built with the device\'s own separators throughout.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.231',
    date: 'November 19, 2026',
    title: 'Opening a job never saves it; Cost page sections, swaps and sorting',
    changes: [
      'Opening a project no longer writes it. It used to save the job on open whenever a room\'s files looked newer (on every PC and the iPad), and one of those saves was cut off on the share, leaving a job that wouldn\'t open (Format Exception). The room check is kept in memory and goes with the next save you make.',
      'Every save checks the file on disk is as long as what was written. If not it is written once more, and if it is still short the save says it failed rather than leaving a cut-off file.',
      'Cost page: parts not bought on this job (in kind, furnished by others or already in the room) move out of Equipment, Rack hardware and Other items into their own card, Not bought on this job, with who supplies each, what it is worth and the button to put it back.',
      'Cost page: a device name nobody chose (no name typed and no device in the room config behind it) is outlined and in italics, so it reads as named automatically.',
      'Cost page: clicking a line\'s model opens its details with a Swap for another item button, the same as the row\'s Replace.',
      'Swapping a drawn device for another model asks whether to rename it. An 8" touch panel swapped for an MLC no longer keeps "Touch panel" without asking.',
      'Cost page: with Sort by Device name, a line added here sorts in among the drawn ones instead of landing at the bottom. Adding or removing a line, or opening another room, re-sorts the table; only a rename holds the rows still while you type.',
      'Cost page on the desktop: a window narrower than the full tables switches to the iPad layout (each row\'s buttons behind one ... button, tighter columns) and only scrolls sideways below that.',
      'Alternative designs: saving the room reprices every design option at today\'s tax rate and catalog and records the totals, so the figures beside each option are current. An option priced on its own also uses the room\'s base tax rate.',
      'Project: the open section\'s highlight fills its whole tile.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.230',
    date: 'November 19, 2026',
    title: 'Equal section tiles; quote requests ask only for what\'s bought',
    changes: [
      'Project: the sections along the top are all the same width and fill the strip. Each is at least as wide as the longest name, so no name shrinks. When they can\'t all fit at that width, the strip scrolls sideways.',
      'Quote requests leave out what the job isn\'t paying for: parts already in the room, given in kind or furnished by others. A part that\'s partly furnished asks only for the units being bought, in the quantities and in the Rooms column.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.229',
    date: 'November 19, 2026',
    title: 'Project sections across the full width',
    changes: [
      'Project: the sections along the top fill the width with even spacing. The highlight is sized to the name, so it\'s no longer a long bar. When space runs short the names shrink a little at most, then the strip scrolls sideways.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.228',
    date: 'November 19, 2026',
    title: 'Quote requests: rooms, header and footer; to-do resolutions; square section tiles; estimate preview',
    changes: [
      'Quote request edit screen: wider, with each quote folding open and shut. A single quote opens unfolded.',
      'Each quote has Check all and Uncheck all for its items.',
      'Rooms on a quote: untick a room to take its units off the request. An item left with none drops off too. Show rooms on the request adds a Rooms column with each room and its count.',
      'Header and footer on the quote request: a title, a subtitle (the package name when blank) and a footer line. The PDF uses the logo, color and Prepared by from App Config, just like the estimate PDF.',
      'Preview opens the quote request full screen.',
      'Job list: a finished note has a Resolved box for how it was settled, like "Steph confirmed DPR painters can paint the hardware white". It\'s optional, and it\'s kept with the note, in the history and on the timeline export after Done.',
      'Project: the section buttons along the top (Rooms, Labor, Equipment and the rest) are near-square tiles with their names at full size. When they don\'t all fit across, the strip scrolls sideways like it does on the iPad. The text doesn\'t shrink.',
      'Cost page: Preview the cost estimate, on the Export menu, shows the estimate PDF full screen with a Save button.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.227',
    date: 'November 19, 2026',
    title: 'Section strip fix',
    changes: [
      'Project: the section strip\'s own sideways scrolling no longer disturbs the page under it (the Lifecycle replacement sheet used to open at the wrong size on a narrow window). Every section is now built up front, so you can always scroll to the one that\'s open.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.226',
    date: 'November 19, 2026',
    title: 'Procurement dropdowns, sections that scroll, bigger touch targets',
    changes: [
      'AV procurement: Install before drywall or after paint, Ordered and Delivered are dropdowns right in the cell. Ordered and Delivered still follow the job\'s orders and delivery log. The dropdown only marks a line by hand when there\'s nothing on record.',
      'AV procurement: press a line and its editor opens with the box you pressed outlined, tinted and scrolled into view, and a text box ready to type in. It works the same on the desktop and the iPad.',
      'Project: each section across the top is as wide as its name and never shrinks. When they don\'t all fit, the strip scrolls sideways.',
      'iPad and iPhone: the icons in the tab rail are a size larger, and the folded Project bar strip is taller and easier to tap.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.225',
    date: 'November 19, 2026',
    title: 'Fewer reminders, readable Schema and Flow Rules on a phone',
    changes: [
      'iPad and iPhone: you\'re told "changed on this device and on the share" when the file is first held, when you open it, and when you change it here again. It no longer comes up after every sync. The red count on the cloud button stays until it\'s reviewed.',
      'iPad and iPhone: a room or job opened from the share no longer shows the orange "open from a copy on this PC" triangle. The app now knows the share is the share. Where the note does apply, tap it to read what it says.',
      'iPhone: Schema and Flow Rules put their sections in a row of chips across the top, with the page full width under them. The old list beside the page squeezed it to a letter wide.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.224',
    date: 'November 19, 2026',
    title: 'Project sections across the top, phone fixes',
    changes: [
      'Project: the sections (Rooms, Labor, Equipment, Plans, Timeline, Deliveries, Lifecycle and the rest) run across the full width under the project bar and stay put while the page scrolls. Each is an icon over its name, on the desktop, the iPad and the iPhone. Where they\'d be squeezed, like on an iPhone or at a large Interface Size, the strip scrolls sideways so the words don\'t shrink.',
      'iPhone: Floor Plan\'s Sheet and Look groups sit under the title instead of being squeezed to lines beside it, and the sheets have a row of their own with Add sheet and the sheet\'s buttons under them.',
      'iPhone: messages pop up above the tab bar instead of over it.',
      'iPad and iPhone: a folded side pane (AV Flow\'s Devices, Floor Plan\'s Sheet & locations) is a plain tab at the edge instead of the selected color.',
      'Quotes: on a narrow screen each vendor\'s boxes stack, so its trash can stays on screen.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.223',
    date: 'November 19, 2026',
    title: 'Every tab on the iPhone, a whole job offline, landscape',
    changes: [
      'iPhone: the bar along the bottom scrolls sideways to every tab. Schematic, AV Flow, Cabling, Devices and the rest come after the everyday ones, and the tab you\'re on stays in view.',
      'iPad and iPhone: Download all of a job, in the share panel, keeps the job, every room and every building plan on the device, wherever on the share they are, and keeps them syncing.',
      'iPhone on its side: the top bar is slimmer, the project bar folds to a strip (tap it to bring it back) and the tabs are icons only.',
      'iPhone: Floor Plan\'s folded bars share one row of chips instead of a full line each, and the Sheet & locations panel is a blue tab on the right edge that opens across the screen.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.222',
    date: 'November 19, 2026',
    title: 'Measure on a touch screen',
    changes: [
      'Walls: with an item selected, long-press another item to measure to it. It\'s Shift+click for a touch screen. The distances show under Measure to (in the panel under the wall on a phone). A long press with nothing selected selects whatever it\'s on.',
      'Walls: a tap selects when your finger lifts, not when it lands, so a long press doesn\'t first select what it\'s held on.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.221',
    date: 'November 19, 2026',
    title: 'Edit a quote request before it goes out',
    changes: [
      'Quote requests open an edit screen first: pick Excel, PDF or both, and untick any item that shouldn\'t be on the request. A package with every item unticked is skipped. The choices are kept until the app closes.',
      'Quote requests list every item in one table. Cabling no longer has its own section.',
      'Quote requests no longer have Your unit price, Your extended or Lead time columns. The vendor sends back their own quote.',
      'One quote on its own: each package\'s quote block has a Quote request button that opens the edit screen for just that package.',
      'Preview on the quote request edit screen shows the request as the PDF that will go out, with any unticked items already left off.',
      'Optional upgrades card: the options total, then Options (with taxes), which is what they add to the room, then Room without options (with taxes) and Room with options (with taxes).',
    ],
  ),
  ChangelogEntry(
    version: '0.5.220',
    date: 'November 19, 2026',
    title: 'Walls on a touch screen',
    changes: [
      'Walls: pinch to zoom and move two fingers to pan, on the iPad, the iPhone and a trackpad. One finger still moves an item or the view; a second finger landing mid-drag puts the item back and zooms instead.',
      'Walls on a narrow screen (an iPad held upright, a phone): the wall spans the full width, with the item list and editor in a panel under it instead of a column beside it. Drag the handle between them to give either more room; double-tap it to shrink the panel.',
      'The Schematic, AV Flow, Floor Plan, Cabling and Racks drawings already pinch and pan with two fingers. Checked on the iPad, starting a pinch on a device box and on empty space.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.219',
    date: 'November 19, 2026',
    title: 'Manuals on the iPad, Find without a keyboard, close means close, sizes per device',
    changes: [
      'iPad and iPhone: device manuals open now. The app was looking for a manual\'s PDF at a Windows-style path and never finding it. The Dashboard\'s manuals folder is also kept on the device with the rest of the offline copy (brought down only, never sent back), so a manual opens with no network. A switch in the share panel turns that off.',
      'iPad and iPhone: a Manuals Folder set on a Windows PC to its own drive (C:\\...) roams with the settings but can\'t be reached here, so the app uses the share\'s manuals instead.',
      'iPad and iPhone: "Open externally" and the other open buttons show the file in Quick Look (PDFs, photos and Office files), with Share and Open In from there.',
      'iPad and iPhone: a Find button in the top bar opens the same find-on-page bar as Ctrl+F, for when there\'s no keyboard.',
      'Closing a project also closes the open room, right after the project. If the room has changes it asks to save them (Stay here keeps it open). The X on a campus closes the campus, the project and the room the same way. This works on the desktop too.',
      'The team chat button in the lower right gets out of the way while you scroll down a page and when you reach the end, so nothing in that corner is stuck under it. Scroll back up and it returns.',
      'iPhone: a cost line\'s Extended price stays at the right of its card; the procurement log\'s room bands shrink to fit instead of cutting the room number off; a job\'s room rows show their whole total, with their buttons behind a ... button; and the room picker has its own row on the Project page.',
      'Convert shows only on a room\'s own pages, not on the Project page.',
      'Open (for a room, a project or a campus) starts in the Projects folder on the file server every time, on the desktop and the iPad.',
      'Interface Size and Text Size are kept apart for the desktop, the iPad and the iPhone. They still follow your account, but each kind of device keeps its own. An iPad with none set yet starts at normal size, not the desktop\'s.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.218',
    date: 'November 18, 2026',
    title: 'Quote requests as PDF',
    changes: [
      'Quote requests: Excel, PDF or both. The PDF is the same request, laid out landscape with a table per kind of part.',
      'Quote requests list each part by model first, with no item description and no rooms under each line.',
      'Quote requests are titled with the project name only, not the buildings.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.217',
    date: 'November 18, 2026',
    title: 'iPhone, and a slimmer procurement log',
    changes: [
      'iPhone: a slimmer app. The tabs are a bar along the bottom (Cost, Lifecycle, Wizard, Floor Plan, Walls, Racks and Photos, with Project first when a job is open), and every page fits the phone\'s width instead of scrolling sideways.',
      'iPhone: each cost line is a card, with its name and model on top and every figure under them with its own caption. Its buttons are behind the ... button. The cost headings put their buttons under the title, and the job\'s fields go two to a row.',
      'iPhone: the top bar keeps the file menu, undo, redo, the share and you; History, Revert, Screenshot and Search stay on the iPad and the desktop. Project and Room in the bar are their icons.',
      'iPad and iPhone: AV procurement is slimmer. Columns, Spreadsheet and Image are icon buttons, the help is behind the (i), the room bands read "ARTS 105 (4)" and the device column is narrower, so more of the log fits on screen.',
      'iPad and iPhone: the rack elevation fits the screen when its tab opens, and the rack tools start folded like the other toolbars.',
      'The "Tabs" heading over the tab rail shrinks to fit instead of reading "T...".',
      'iPad and iPhone: recent files and rooms saved before an app update open again. iOS moves the app\'s folder on every update, so the app now follows the old paths to the new one.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.216',
    date: 'November 18, 2026',
    title: 'iPad: more room for the page',
    changes: [
      'iOS: the top bar no longer leaves a blank band over its buttons, and both it and the project bar are only as tall as their buttons. The bottom of every page isn\'t cut off under the home indicator anymore.',
      'iOS: the page toolbars (Floor Plan, Walls, Cabling, Schematic, AV Flow, Racks) start folded to their names, and the panes beside a drawing start closed, so the plan is readable as soon as it opens. A tap opens either.',
      'iOS: the cost tables fit the screen. Each line\'s buttons are behind its ... button, Price from is left off (it\'s still in the PDF) and the figures are narrower.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.215',
    date: 'November 18, 2026',
    title: 'iPad: the CTS share, offline',
    changes: [
      'iOS: the CTS share. Connect doit-files in the Files app (on campus or the VPN), then pick the Classroom Technology folder once. After that, every \\\\doit-files path the app holds (the Root Folder, the team folder, rooms in a job) points to that folder on the iPad.',
      'iOS: offline. Configurator_Files and every job opened on the iPad are kept on it, and the app works from that copy when the share doesn\'t answer. Edits made offline go up once it answers again. A file changed on both the iPad and the share is never combined on its own. It waits, untouched on both sides, until you review it: a JSON file goes through the same Combine screens as two people saving at once, and anything else is kept as one side or both.',
      'iOS: sign in with your campus username once; your settings, picture, presence and chat come from it, and it goes on everything you save. Team chat and presence work as in the CTS Dashboard.',
      'iOS: open, save and folder dialogs browse the share and the iPad in place, so a room opens with its walls, racks and drawings, and a room opens from a job.',
      'iOS: text and controls are sized for the screen, and the tab rail starts as icons. Room in the CTS Dashboard opens the dashboard app, or says how to get there.',
      'Funding: the room table scrolls sideways on a narrow screen instead of squeezing room names to a letter a line.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.214',
    date: 'November 18, 2026',
    title: 'iPad and iPhone',
    changes: [
      'iOS: the app builds and runs on iPad and iPhone. The data files ship with it and are copied to its Documents folder on first launch, which shows in the Files app. The app stays clear of the status bar and home indicator. Windows is unchanged.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.213',
    date: 'November 17, 2026',
    title: 'AV Procurement: rooms in order, Room # opens the room',
    changes: [
      'AV Procurement: rooms are listed by name. A room whose lines had never been edited used to come last on the page, the spreadsheet and the picture.',
      'AV Procurement: a line\'s Room # is a link. It opens that room\'s Cost page with the line\'s item centered and highlighted, ready to edit.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.212',
    date: 'November 17, 2026',
    title: 'AV Procurement: sort by room, device and more',
    changes: [
      'AV Procurement: a Sort by menu groups the lines by Room, Device, Manufacturer, Model, Company or Status. Each group gets its own band, which folds the same way. Pressing anywhere on a band, not just its arrow, folds or opens it.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.211',
    date: 'November 17, 2026',
    title: 'Combine: who changed what, line by line',
    changes: [
      'Combine: shows who saved by the name they go by ("Derek Stanley on DSNPC3") instead of a login. A job\'s or a room\'s history that has reached 500 entries no longer comes up as "500 items - kept yours". Each new entry gets its own line saying who did what, grouped by room for a job and by Cost, AV Flow, Floor Plan and the other tabs for a room. Changes in a room\'s drawings are listed under the tab they\'re on instead of "AV drawing", and deliveries by their item instead of "an entry".',
    ],
  ),
  ChangelogEntry(
    version: '0.5.210',
    date: 'November 17, 2026',
    title: 'Procurement: manufacturer, model and part number',
    changes: [
      'AV procurement log: Manufacturer, Model and Part Number columns sit next to Device on the page and in the spreadsheet. A line that follows a room line takes them from the room; a line added on the log has them typed in Edit line. A job whose columns were already moved gets the three by Device too.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.209',
    date: 'November 16, 2026',
    title: 'Compare: copy a similar model between rooms',
    changes: [
      'Compare and copy between rooms: a different model is no longer skipped as "already in" the room just because its box has the same name. A Crosspoint 84 Q MA drawn as Switcher now copies into a room whose Crosspoint 84 4K Q SA is also Switcher. Parts match on part number, then on model. Copy anyway ticks parts the other room already has and adds them alongside as new lines. Two parts with one name no longer tick together, and Tick all picks only the rows shown.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.208',
    date: 'November 16, 2026',
    title: 'Walls: Newline mount plate where the drawing has it',
    changes: [
      'Walls: the Newline tilt mount (EPR8A50600-000) seats its plate where Newline\'s drawing has it. The arms\' top holes are 3.96" above the plate\'s top, so an 800 x 400 display\'s holes center 0.97" above the plate\'s center line instead of on it. A Newline mount already on a wall shows Use catalog sizes to move its plate.',
      'Catalog: a wall mount records how far its arms\' top holes sit above where the hooks seat on the plate (Top holes above hook), and Save sizes to catalog keeps it.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.207',
    date: 'November 16, 2026',
    title: 'Walls: measure points stand out',
    changes: [
      'Walls: measure points stand out on the drawing. Each point picked gets a teal dot, a hole row, the floor or the ceiling gets a dashed teal line, and the dimension is a heavier teal, set clear of the selected item\'s blue ones.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.206',
    date: 'November 16, 2026',
    title: 'Walls: measure a single VESA hole',
    changes: [
      'Walls: Measure points lists each VESA hole on its own (top left, top right, bottom left and bottom right) for a display and for a mount, so you can measure a single hole to the ceiling, the floor or a wall end. Picking a hole row with the floor or ceiling now tells you to pick a point instead.',
      'Walls: a zoomed-in drawing no longer spills over the item panel.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.205',
    date: 'November 12, 2026',
    title: 'Walls: save sizes to the catalog, zoom, a movable schedule',
    changes: [
      'Walls: a display or mount whose sizes differ from its catalog entry has Save sizes to catalog in its panel (Add to catalog when the model has no entry yet). It saves the size, VESA and hole position, and for a mount the plate, arms, VESA range, tilt and weight limit. The catalog file is backed up first, and items already on walls keep their own sizes.',
      'Walls: anything you just added (from Add item, the catalog, a cane rail or Duplicate) is washed and outlined in purple and tagged Added until you pick something else or move it.',
      'Walls: the mounting schedule lists the mount center, the low and high holes and the display center above the floor, and so does the exported schedule.',
      'Walls: zoom with the mouse wheel or the Zoom buttons, drag empty wall to move around, and Fit to go back. Export PNG saves the drawing as it is on screen, zoomed in or not.',
      'Walls: drag the mounting schedule to wherever it reads best, and put the key on the drawing (Key > Put the key on the drawing) and drag it too. Both stay where you put them.',
      'Walls: All items on the mounting view dimensions every other item from the left end of the wall and the floor, each in its own faded color, behind the mounts.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.204',
    date: 'November 12, 2026',
    title: 'Walls: measure point to point',
    changes: [
      'Walls: Measure points in an item\'s panel measures between any two points on the wall: a display\'s edges, center, VESA hole rows and VESA center; a mount\'s holes, plate ends, plate top, bottom and center line, each arm\'s edges and center line, and the arm ends; the wall\'s ends, the floor and the ceiling. It gives the distance across and up and down, and the drawing shows it in teal. The selected item and the display or mount it pairs with come first in the lists.',
      'Walls: the mounting layout dimensions the floor to the plate\'s top as well as to its bottom.',
      'Walls: a mount\'s panel sets where its hooks seat, either as Hooks above the top holes (measured on the bracket from the top bolt hole it uses to where its hook sits on the plate\'s top) or as Plate center above VESA center. The plate moves to match while the display stays put, and the plate\'s height on the wall and every measurement follow along. A seat past the ends of the arms gets a warning.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.203',
    date: 'November 12, 2026',
    title: 'Walls: any unit, conduit and Wiremold, measuring',
    changes: [
      'Walls: the notation key is a Key button beside Units, easier to find than the ? it was.',
      'Walls: measure between two items. Pick one, then choose Measure to in its panel or Shift+click the other on the drawing. The panel gives the clear space across and up and down, edge to edge, and center to center. The drawing shows the clear space dimensioned in orange.',
      'Walls: Add item > Raceway puts surface conduit or Wiremold on the wall at its real size: Wiremold 500, 700, 2400 and 4000, and 1/2", 3/4", 1" and 1-1/4" EMT. A run starts up the wall; Turn lays it across. Running into a power or data box or another run isn\'t flagged, but crossing a door is.',
      'Walls: Add wall and Edit wall have a Units choice: feet and inches, inches, cm or mm. Switching it converts what\'s typed. It\'s the same setting as the toolbar\'s, so the tab follows.',
      'Walls: the length and ceiling boxes take any unit (20\', 19\' 6", 234", 594 cm, 5940 mm, 5.94 m) and show what you typed in every unit underneath, or tell you when it isn\'t a length.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.202',
    date: 'November 12, 2026',
    title: 'Walls: plate height, cane rails that follow, notation key',
    changes: [
      'Walls: the side panel follows the Units choice too (feet and inches, inches, cm or mm), VESA sizes included. Those are still saved as whole mm.',
      'Walls: a mount\'s panel has Plate bottom above floor and Plate center above floor. Type a height and the plate moves there, the display on it with it, so you can see what that does to everything else.',
      'Walls: a cane rail stays under the display it guards when the display or its mount moves or changes. It stays as wide as the display and reaches to within 4" of its face (CBC 11B-307.2). Lock the rail, or move or size it yourself, and it stays where you put it. Untie lets it go for good.',
      'Walls: Add item > Cane rail goes under the display that needs one, sized to it, instead of a generic 72" rail.',
      'Walls: a ? button beside Units explains the drawing\'s shorthand: AFF, CL, CLG, the M1 tags, VESA and the rest.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.201',
    date: 'November 12, 2026',
    title: 'Walls: lengths in feet, inches, cm or mm',
    changes: [
      'Walls: a Units choice in the toolbar shows every size (in the drawing, the mounting layout and schedule, and the item panel) in feet and inches, inches alone, centimeters or millimeters. It\'s remembered with your settings.',
      'Walls: size boxes take any of those: 3\' 6", 42", 106.7 cm, 1067 mm or 1.07 m. A bare number is in the unit shown when that is cm or mm, otherwise inches.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.200',
    date: 'November 10, 2026',
    title: 'Walls: Newline tilt mount at its current sizes',
    changes: [
      'Walls: the Newline tilt mount (EPR8A50600-000) takes its sizes from Newline\'s current drawing: 37.79" wide on a 9.76" plate, 2.67" off the wall, arms 3.93" to 31.49" apart, VESA 100 x 100 to 800 x 400, tilting +5/-10 degrees.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.199',
    date: 'November 10, 2026',
    title: 'Catalog: wall mounts with sizes from the drawings',
    changes: [
      'Catalog: built in with wall mounting sizes from the makers\' drawings: the Newline Q Pro 86" (TT-8624QPRO), the Newline tilt mount (EPR8A50600-000), the Chief Fusion XSM1U fixed and XTM1U tilt mounts, the Chief FCAV1U pullout and the Ergotron 60-612 Neo-Flex tilt mount. A catalog entry of the same model that has no wall mounting sizes takes these, keeping its own price and details.',
      'Walls: Add item and Hangs on offer the Chief XSM1U, the Chief XTM1U and the Ergotron 60-612 beside the Newline mount.',
      'Walls: a mount\'s panel opens with What it takes: the weight it holds, its tilt, and the largest VESA it takes (pick a standard size or type one), then the smallest. A display over the weight or outside the VESA range counts as a problem. If a mount has no weight limit or VESA range set, the check says so.',
      'Walls: problems and warnings are flagged on the drawing itself, with a badge on the item showing how many and the first finding beside it. On the Mounting view they sit on the mount. Export PNG leaves the flags off.',
      'Walls: From the catalog lists every product set as a display or wall mount, even before its sizes are filled in. One with no size yet is placed at a stand-in size to adjust.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.198',
    date: 'November 9, 2026',
    title: 'Walls: a mounting layout for placing wall mounts',
    changes: [
      'Walls: a Mounting view beside Elevation draws just where each wall mount goes. Mounts are tagged M1, M2 and so on, left to right, and called out in orange: the plate, its arms and the VESA holes it carries, with dimensions from both wall ends to the plate center line, from the floor to the plate bottom and center line, the plate width and the hole spacing. Displays show as a dashed outline. Power and data boxes stay in color so you can keep the plate clear of them, and everything else is faint.',
      'Walls: the Mounting view lists a mounting schedule beside the wall: for each mount, the display it holds, its center line from each wall end and above the floor, plate bottom and top, plate width, VESA pattern and hole spacing, the display bottom and top, and how far the display stands off the wall. Export PNG saves the Mounting view as its own picture.',
      'Walls: the Wall check spreadsheet starts each wall with a Mounting table of the same placements.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.197',
    date: 'November 9, 2026',
    title: 'Walls: mounts from the catalog, arms, and hanging a display',
    changes: [
      'Working on: a room open from a copy on this PC (the C: drive, or a drive only this PC maps) tags the shared room in the Projects folder instead, so the CTS Dashboard and the team page can open it. A mapped drive links by its network path. With no shared copy, the tag has no link and a warning beside it says the room is still marked as worked on for everyone.',
      'Catalog: a product has a Wall mounting section. A display records its size, depth, VESA pattern and where the holes are (the left holes in from its left edge, the low holes up from its bottom), with its picture area and touch. A wall mount records its plate, arm length and width, how far apart the arms go, how far it stands off the wall, the smallest and largest VESA it takes, its tilt and the load it holds.',
      'Walls: Add item, From the catalog lists every product with wall mounting sizes and puts it on the wall at those sizes. When the catalog\'s sizes change, the item says so and Use catalog sizes takes them.',
      'Walls: a mount\'s panel has Holds, to pick the display it carries. Dragging a mount onto a display, or a display onto a mount, hangs one on the other.',
      'Walls: a mount\'s arm width and how far apart its arms go can be set, and the arms are drawn at that width. The check says when the arms can\'t spread or close to the display\'s holes, or the display\'s VESA is smaller than the mount takes.',
      'Catalog merges offer the wall mounting sizes like any other field.',
      'Walls: something sticking out more than 4" between 27" and 80" now cites ADA 307.2 and California CBC 11B-307.2, and recommends a cane rail under it: bottom at 27" or lower, reaching to within 4" of its face, and as wide as it is. Add cane rail puts one there sized to fit, and Add item has a Cane rail too.',
      'Walls: accessibility findings (things sticking out, and touch areas or controls above the 48" reach limit) are listed in their own Accessibility box under the check, each with what to do about it. The Wall check spreadsheet marks them and carries the recommendation.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.196',
    date: 'November 9, 2026',
    title: 'Walls: wall elevations for mounting a display',
    changes: [
      'New Walls tab: a wall straight on, with a side section beside it, drawn to scale. Add a display, its mount, power and data boxes, switches, doors, windows, a fire alarm, a credenza and more, then drag them or type exact sizes and heights. A wall can take its length and ceiling from the floor plan.',
      'Walls: the Newline Q Pro 86" (TT-8624QPRO) and its tilt mount (EPR8A50600-000) are built in at their drawing sizes. The mount hangs on the display\'s VESA holes, moves with it, and stands it 2.9" off the wall.',
      'Walls: a check lists what runs into what (a box under the mount plate), a mount too small or too weak for its display or tilted past its limit, anything over a door or fire alarm, a switch hidden behind a display, something sticking out more than 4" between 27" and 80" with nothing under it, touch areas above 48", and a display with no power or data box behind it.',
      'Walls: a display sets its VESA pattern (pick a standard size or type one) and where the holes are on its back: the left holes in from its left edge and the low holes up from its bottom, as a dimensional drawing gives them. The holes are drawn on the display, and its mount hangs on them.',
      'Walls: a display on a mount shows the mount\'s size, depth off the wall, plate height, VESA range, tilt and load on its own panel, or puts it on a new mount from the list.',
      'Walls are saved with the floor plans, so they share, merge and undo along with them. The tab exports a PNG and a Wall check spreadsheet.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.195',
    date: 'November 9, 2026',
    title: 'Working on tags open the room from the CTS Dashboard',
    changes: [
      'Working on: a room tag made here now keeps its room configuration file when no project is open (the project file when one is), so the CTS Dashboard\'s team page link opens exactly that room here.',
      'Opened from the dashboard, an older tag with no file opens the room if it\'s open now, on the open project, or on this PC\'s recent rooms list. Otherwise it tells you so. Tagging the room again records its file.',
      'Working on: every room tag has a Room Hub button that opens the room in the CTS Dashboard.',
      'Finding and focusing the CTS Dashboard or Instructor Contact goes straight through Windows instead of tasklist and PowerShell, and requests from them are picked up four times a second.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.194',
    date: 'November 6, 2026',
    title: 'Procurement rooms in alternating colors',
    changes: [
      'Procurement: rooms alternate between your accent color and your secondary color, on the room header and as a faint wash over its lines, so each room stands apart.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.193',
    date: 'November 5, 2026',
    title: 'Open the room in the CTS Dashboard; app links on the team page',
    changes: [
      'Title bar: a button beside the room\'s working-on tag opens the room you are working on in the CTS Dashboard\'s Room Hub.',
      'Team: a button for the CTS Dashboard and one for Instructor Contact. Each starts the app or brings it to the front.',
      'Team: a room tag remembers its project file. Pressing the project opens that file here (asking about unsaved changes first), then the room.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.192',
    date: 'November 5, 2026',
    title: 'Team page: all three apps, links to what people work on',
    changes: [
      'Team: Instructor Contact is listed again beside the CTS Dashboard and the Room Config Builder. Everyone is at the top again, with what people are working on below.',
      'Team: what someone is working on is a link. Press it to open that room on the open project.',
      'Team: History is grouped by day, with an icon and the time for each change.',
      'Team: someone writing a notification email in Instructor Contact shows Composing a notification email.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.191',
    date: 'November 5, 2026',
    title: 'Team page: working on in each person\'s row',
    changes: [
      'Team: the page lists only the Room Config Builder and the CTS Dashboard. Instructor Contact now lives inside the dashboard, so it\'s no longer its own column.',
      'Team: what each person is working on sits in their own row, under their name. History is folded at the bottom. Press it to open it below.',
      'Team: when someone is writing a notification email in the dashboard, their row says "Composing a notification email".',
      'Team: the scroll bar has its own space on the right, so it no longer covers the rows.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.190',
    date: 'November 5, 2026',
    title: 'Installed, walkthroughs and dropdown columns',
    changes: [
      'Equipment: the filter panel folds to one line showing the filter that is on. Press Filters to open it again.',
      'Equipment: every part names its rooms as links. Each one opens that room\'s Cost page with the part highlighted.',
      'Equipment: each part has an Ordered tag. Press it to mark the part Ordered, Ordered without a quote, or Installed, ready to go. A part ordered with no quote behind it says so in orange, and contractor kit can be marked installed without an order. New filters: Installed, Not installed and Ordered without a quote.',
      'AV Procurement: any added column, and the built-in text columns, can be a dropdown. Tick Dropdown when adding a column, or press a column heading, and type the choices one per line. Its cells then pick from the list.',
      'AV Procurement: room bands alternate between two shades, so folded rooms no longer read as one solid block. The picture does the same.',
      'AV Procurement: the picture has a magnifier, like AV Flow. Press the magnifying glass and point at the picture to enlarge that part.',
      'AV Procurement: the Ordered column notes an order with no quote and the day a part was installed.',
      'Timeline: Walkthroughs. Add each walkthrough of the building with who went and what was checked or is being done. The card says when it was last walked through, and each one shows on the date rail.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.189',
    date: 'November 5, 2026',
    title: 'Tidier Equipment filters',
    changes: [
      'Equipment: the filter chips sit on their own panel under the search, in labeled rows: All at the top, then Quotes (each vendor, Untagged, No control module, No price), Progress (Ordered, Not ordered, Delivered, Not delivered) and Spare parts (Spares, No spare).',
      'Equipment: No spares on this job sits on the Spare parts row of the filters. Turned on, nothing is marked red for having no spare.',
      'Online copy: fewer popups. Publishing no longer asks before writing over a Google Sheet that has no new edits, a pull that finds nothing changed says nothing, and updating the Sheet from Export just opens it. You\'re only asked when somebody has changed something.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.188',
    date: 'November 5, 2026',
    title: 'Your settings follow you to any PC',
    changes: [
      'Settings sync (new section in Settings): your settings are kept on the share in a folder named after your Windows login (team\\users\\<login>), so any PC you sign in to picks them up when the app starts. The Google client secret and the saved processor password come too, encrypted so only your Windows account can open them. The team folder, logs folder, recent files and paths on a PC\'s own drives stay on that PC. The first time a PC finds your settings on the share it asks whether to use them, keep its own, or not sync.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.187',
    date: 'November 4, 2026',
    title: 'Sheets that look like the app, deliveries from the Equipment page',
    changes: [
      'Google Sheet and workbook: the AV Procurement Log tab is laid out like the Procurement page: the device column first and frozen, the headings in their colors, a band for each room, Company and Status as colored tags, banded rows, and the same column widths.',
      'Google Sheet and workbook: the Responsibility tab is laid out like the Responsibility page: each scope item a column with Furnished by and Installed by under it, each room a row, and the totals along the bottom. The description of the work and what is still to be agreed follow underneath.',
      'Equipment: each part shows whether it has been delivered (Not delivered, 6 of 18 delivered, or Delivered). Press it to log a delivery of that part.',
      'Equipment: choosing Untagged keeps a part out of every package, even when a package rule would take it (a Display rule taking a Display back box). The pin next to it puts it back on the rules.',
      'Equipment: a part typed in a room with a catalog model but no manufacturer or part number takes them from the catalog, so it can be found by its manufacturer (StarTech, for example).',
      'Deliveries: purchase orders and deliveries start folded. Expand all opens them.',
      'Log a delivery: What arrived is one box. Type a name, manufacturer or part number and the matching parts drop down under it.',
      'AV procurement: the sideways scrollbar stays at the bottom of the window when the page is scrolled partway up.',
      'AV procurement: Company is a dropdown on each line: CTS (OFOI), OFCI, CFCI or None.',
      'Equipment: Edit lists every room the part is in. Each room has a link that opens it on that part, and a name box to rename the part in just that room. The new names show on the AV procurement log.',
      'Equipment: the list can be sorted by Who buys, from its heading or the Sort menu.',
      'Deliveries: a delivery logged with How many left blank counts the number the box showed (the job\'s quantity). It used to count as none, so the part still said Not delivered. Deliveries already logged that way now count as the whole lot.',
      'Equipment and AV procurement: delivered is green and part delivered (1 of 2) is orange, on the Equipment tag and in the procurement Delivered column.',
      'Equipment: filters for Ordered, Not ordered, Delivered and Not delivered, each with its count. The Sort menu can order the list by Ordered date or by how much has been delivered.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.186',
    date: 'November 4, 2026',
    title: 'Who buys it on the Equipment page, from the procurement log already there',
    changes: [
      'AV procurement: lines typed on the log (or copied in from the contractor\'s sheet) are matched to the room line they name (same room, same part by name or model) and count as that line. Their company (OFCI, CFCI, CTS) now shows on the Equipment page, and the room line isn\'t listed a second time.',
      'Equipment: a Who buys column shows each part\'s company from the procurement log. Press it to change it for every room. On a narrow window it sits beside the part name.',
      'Equipment: a line on the procurement log that matches nothing in its room (a part the room has since changed) is listed as On the procurement log only - not in the quote. It adds no money to the job and no unpriced warning.',
      'Updates: Later on the update notice hides it until the app is opened again, even if a newer release turns up in the meantime.',
      'Updates: the update section in Settings shows again (it could fail to draw in 0.5.185).',
    ],
  ),
  ChangelogEntry(
    version: '0.5.185',
    date: 'November 4, 2026',
    title: 'Lines added on the AV procurement log are on the Equipment list',
    changes: [
      'Equipment: a line added by hand on the AV procurement log is on the Equipment list too, one unit per line, in the room it names. A name the catalog knows joins that part and takes its price; anything else is listed under Other items as unpriced until it has a price.',
      'AV procurement: a line added by hand follows its part\'s orders and deliveries in the Ordered and Delivered columns, and its OFCI/CFCI tag can be set from the Equipment page.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.184',
    date: 'November 4, 2026',
    title: 'Every item on the AV procurement log, following orders and deliveries',
    changes: [
      'AV procurement: the sideways scroll bar stays at the bottom of the window when the window is resized or the built-in browser is docked or closed, instead of sitting partway up.',
      'Built-in browser: Open in a new window opens the page in its own window of your default browser. The project\'s Google Sheet has the same button next to Open.',
      'Deliveries: each delivery shows its part\'s current name from the Equipment list, so renaming or changing a part there shows up on the Deliveries pane and in the workbook too.',
      'Equipment: Swap is now Change out. Changing out a part across the project keeps its procurement log lines, with their status and dates, on the new part.',
      'AV procurement: every item the rooms buy is on the log now: equipment, rack hardware, cabling and other items.',
      'AV procurement: new Ordered and Delivered columns fill in by themselves from the orders and the delivery log, so the log shows when each item was ordered (PO and date) and how many have arrived.',
      'Equipment: each part shows who buys it (OFCI, CFCI, CTS (OFOI)). Press the tag to change it, and it is set on that part\'s procurement line in every room. A tag set on the procurement log shows here too.',
      'Equipment: the Edit button (in place of Rename) changes a part in every room it is in: its name, manufacturer and part number (saved to the catalog), and who buys it. Its orders and deliveries stay with it.',
      'Deliveries: Log a delivery and Log several are at the top of the page.',
      'Deliveries: a part whose units have all been logged as arrived is left off the What arrived list (and Log several), so the same delivery isn\'t logged twice.',
      'Cost estimate: the add button on rack hardware says Add this line to the device catalog (not the parts list), and adding any line to the catalog fills in the manufacturer and part number already on it.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.183',
    date: 'November 4, 2026',
    title: 'Lock the zoom, aspect and every calculator setting per projector',
    changes: [
      'Projection calculator: the zoom, the projector or lens picked, the aspect, Size by, and From screen size or From distance each have a lock now, like the number boxes. A locked setting stays as it is.',
      'Projection calculator: Lock all locks every number and choice at once (Unlock all frees them).',
      'Projection calculator: Save keeps every setting and lock with that projector or screen in the project file, and it opens again the same way.',
      'Projection calculator: closing with unsaved changes asks whether to save them with the device.',
      'Projection calculator: the lens picked is kept by name, so it is still the right lens if the projector\'s lens list changes.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.182',
    date: 'November 4, 2026',
    title: 'Crash details from Windows in the log',
    changes: [
      'Logs: after the app closes unexpectedly, the next start adds what Windows recorded about it to the log: a crash with the module it happened in, the app being closed for not responding, a shutdown, sign-out or power loss, or low memory. It\'s written about 20 seconds after start, so it doesn\'t slow down startup.',
      'Logs: a native crash record (and its crash dump file name) is copied into the next session\'s log too, instead of only the separate error log.',
      'Starts a little faster: the Windows version for the log is read directly instead of by running a separate program.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.181',
    date: 'November 4, 2026',
    title: 'Readable from on its own row, event space test timer',
    changes: [
      'System setup: Event Space Timer (active_event_space) is a choice of Normal (3hr), Event (6hr) or Test (2min). Test shows the room\'s shutdown warning after 2 minutes so you can check it quickly. Set it back to Normal afterward.',
      'Floor plan: Readable from sits on its own row under a screen or display\'s other controls, so turning it on no longer pushes it onto a new line.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.180',
    date: 'November 3, 2026',
    title: 'Right-click for details, devices by type, copy settings',
    changes: [
      'Floor plan: right-click a device, location or callout to open its details, as double-click does. Right-click no longer removes anything: click to select, then Delete. Location markers can be selected now too, and Delete takes one off the sheet while keeping the location.',
      'AV Flow: right-click a device to edit it, which turns Edit on. Right-click a connector to start a cable from it, then click or right-click the other end.',
      'Control Schematic: right-click a line to rename, recolor or re-route it. Right-click a box to turn Edit on: a box added by hand opens its own editor, and a config device offers its page on the Devices tab.',
      'Devices: By type breaks the devices down by type, with a chip for each to show or hide its tabs.',
      'Devices: Copy settings from... copies another device of the same type\'s settings onto this one. Name, IP address and the panel and GVE ids start unticked, since they belong to each unit. Ctrl+Z undoes the copy.',
      'Devices: the device manuals window says which folder the manuals come from, with a button to open it.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.179',
    date: 'November 3, 2026',
    title: 'Drawings without an estimate',
    changes: [
      'Floor plan and Cabling: opening either tab draws the room from its Devices tab the way the AV Flow tab does, so a room with no estimate gets its AV Flow, cabling and devices to place without a visit to the AV Flow first.',
      'Floor plan and Cabling: Place a device lists every device in the room, not just the estimate\'s: devices left off the estimate, and Devices-tab devices not drawn yet.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.178',
    date: 'November 3, 2026',
    title: 'Paste a floor plan, grouped buttons, undo after Tidy',
    changes: [
      'Floor plan: Ctrl+V, or the new Paste image button, uses the picture on the clipboard as the drawing: a screenshot, a picture copied from a browser or PDF viewer, or an image file copied in File Explorer. It is stored with the room like an imported one. With a drawing already on the sheet it asks before replacing it, and Undo puts the old one back.',
      'Floor plan: Readable from shows on every screen and display, scaled sheet or not. Without a scale, it takes you to setting one. Before, it just wasn\'t there.',
      'Floor plan: turning a cone, throw or viewing angle on while Viewing angles is off turns Viewing angles back on, so the switch no longer seems to do nothing.',
      'Ctrl+Z and Ctrl+Y work right after a toolbar button such as Tidy layout. They used to do nothing until something on the page was clicked.',
      'Floor plan and AV Flow: the toolbar buttons sit in boxed, named groups instead of one long row. On the floor plan, a selected device\'s bar is grouped the same way: Aim, Place, Cone and throw, Size, Projection and Readable from.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.177',
    date: 'November 3, 2026',
    title: 'Content types and build for deployment',
    changes: [
      'Floor plan: Readable from checks the content on the image, with the CTS dashboard\'s content types: video and photos read to 8 image heights, slides and large text 6, documents and web pages 5, spreadsheets and CAD 4. The plan shades where the content picked reads, marks where each other type stops, and a seat says which types it reads.',
      'File menu: Build for Deployment runs the ControlScript template\'s local_build.py for the open room or any rooms picked: base assets, layout, the room\'s own files, its device drivers and the Python check against its processor. Rooms that pass are copied to a distribution folder to send out, and it names any files in upload_to_root the program doesn\'t read. The template\'s builds (local_build.py and build-room.js) now leave the configurator\'s room_files and .editing folders and its loose room files out of upload_to_root.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.176',
    date: 'October 29, 2026',
    title: 'Readable from a distance',
    changes: [
      'Floor plan: Readable from, on a selected screen or display once the sheet has a scale. Click a seat on the plan or type a distance to see how far it is in feet and inches with centimeters, how far the image reads, and whether it is readable, too far or too far off to the side. The plan shades where it reads (out to 6 image heights, within 60 degrees either side, the same rule as the viewing angle reach and the CTS dashboard) and, past that out to 8 image heights, where it can be watched but not read.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.175',
    date: 'October 27, 2026',
    title: 'Collapse all, and readable models',
    changes: [
      'Project, Rooms: Expand all and Collapse all beside the sort. They open or fold every room and every priority at once.',
      'Project, Priorities and funding: each priority starts collapsed to its heading and subtotal. The arrow shows its rooms.',
      'A room down to one design no longer offers a design to choose, on its Cost page or on the project. New option still starts another.',
      'A config downloaded from a processor opens as a programmed room, on the Wizard. Before, it could open as a cost estimate when an estimate had been open just before it.',
      'Cost: when the Model column is too narrow for one line, the manufacturer goes on one line and the model and part number on the next, so it wraps instead of being cut short.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.174',
    date: 'October 27, 2026',
    title: 'Already installed, and copyable figures',
    changes: [
      'Cost, the tag button on a line: Already installed in the room. The line stays listed at its price and counts nothing in the total, the same as a furnished line, and its Extended cell reads installed. It isn\'t counted as in kind.',
      'Cost: the Model column keeps a readable width; a narrow window scrolls sideways instead of squeezing it away. Click a model to see everything on that line, select any of it, or Copy line to copy the whole line item. Editing the maker and part number is a button there.',
      'Project: every figure on the tab can be selected and copied: the totals, the budget, funding and each room.',
      'Project, Rooms: each room starts collapsed to its name, room total and buttons. The arrow at its left shows the figures, the file and the notes.',
      'The editors strip on the banner shows everyone who has the room or project open, shrinking to their pictures (names on hover) before it falls back to a +N list.',
      'Opening a project or room no longer shows a notice for each person who already has it open, since they\'re on the banner. Someone opening it after you still gets one.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.173',
    date: 'October 27, 2026',
    title: 'Cost presets keep the whole cost page',
    changes: [
      'Cost, Save as cost preset: saves the whole cost page: the devices, rack hardware and cable drawn in the room as well as the lines typed by hand, with labor, fees, the scope of work and the estimate notes. A drawn device is saved at the quantity and room price it has, and a part from stock stays marked that way. Before, only the typed lines went in, so a room like LANG 300 saved one item and two labor lines.',
      'Applying a cost preset adds its scope of work and notes under the room\'s own, unless the room already says the same thing.',
      'Save Room as Preset: the cost page part lists everything it will keep. Saved without the AV flow, the drawn devices go in as lines of their own; applied to a room that has its own cost page, the scope, notes and the prices typed on drawn devices come along too.',
      'Find on page searches 200 ms after you stop typing, the same wait as the CTS Dashboard\'s log search.',
      'App Config, Team chat in the top bar: puts the chat button beside the team count, top right, instead of the hover button at the bottom right. It\'s the same setting as the CTS Dashboard\'s. Off brings the hover button back.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.172',
    date: 'October 27, 2026',
    title: 'Find waits for you to stop typing',
    changes: [
      'Find on page waits until you stop typing for a second before it searches, so typing stays quick on long pages. Enter searches straight away.',
      'Find on page: the bar has an outline, so it stands out in dark mode.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.171',
    date: 'October 26, 2026',
    title: 'Find searches the whole page',
    changes: [
      'Find on page (Ctrl+F) searches the whole page, not just what is on screen: long lists and tables are searched to the bottom, and Enter scrolls to a match wherever it is.',
      'Find on page: the magnifying glass lines up with the text you type.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.170',
    date: 'October 26, 2026',
    title: 'Find on page',
    changes: [
      'Find on page: Ctrl+F opens a find bar on any page. It highlights every match on screen and jumps to each in turn: Enter or F3 for the next, Shift+Enter or Shift+F3 for the one before, Esc to close. The key can be changed in App Config, Keyboard shortcuts.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.169',
    date: 'October 24, 2026',
    title: 'Tag messages name you and the room',
    changes: [
      'Team, working on: tagging someone on a room, or taking them off, sends them a chat message that names you and the room ("Derek tagged you as working on room ARTS 209"), in every CTS app. Tagging or untagging yourself messages nobody.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.168',
    date: 'October 22, 2026',
    title: 'Logs export to the Desktop',
    changes: [
      'Logs: Export names the file after the app (Room_Config_Builder_logs_...) and the Save dialog opens on your Desktop.',
      'Unsaved work found: the button that throws the recovered copy away says Discard the unsaved work instead of Keep the file.',
      'Combine: a list or row that changed lists exactly what changed in it (each row added or removed, and each field\'s old and new value) instead of a count like "was 500 items, now 501 items". The combine history records the same lines.',
      'Cost, labor: changing a labor line (adding crew, say) no longer snaps back. A room whose only cost lines were labor gave a new labor line an id another line already had, so an edit to one landed on the other. Rooms saved that way are fixed when they open.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.167',
    date: 'October 22, 2026',
    title: 'Design options on the budget',
    changes: [
      'Project, Budget: a room with design options has the same design option menu beside its name as on the room list. Pick which design the project total counts without leaving the budget.',
      'The app fits itself to the screen it\'s on, the way the CTS Dashboard does. It\'s laid out for a 1920 x 1080 screen and scaled to fit the monitor, so a 1440p or 4K monitor shows the same layout more sharply and a small laptop gets it scaled down. Interface Size (App Config) zooms on top of that, and Follow Windows still leaves Windows\' scaling in charge.',
      'Dragging the window to another monitor resizes the app once, when you let go, rather than at every crossing.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.166',
    date: 'October 22, 2026',
    title: 'Online counts people, not apps',
    changes: [
      'Team: the online count on the team button, the members button and Online now counts each person once, even when they have more than one CTS app open.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.165',
    date: 'October 22, 2026',
    title: 'Options room by room and one by one',
    changes: [
      'Project tab: a room\'s options can be counted in the project total without turning on With options at the top. With options sets every room at once; each room can still go the other way.',
      'Project tab: the options and design option on a room\'s row are now small icons with a drop-down menu. Hover for what they say; the options menu counts the room\'s options or leaves them out, and each option by itself. The icon shows all counted, some, or left out in red.',
      'Project tab: the priority card uses the same small options icon, so it no longer crowds the room total and the remove button.',
      'Project tab: the budget card has an Options by room list: a switch for each room with options, and one for each of its options.',
      'Project tab: the room list\'s figures are left-aligned in fixed columns, so Equipment, Labor, Room total, In kind and Options line up from room to room, with the icons in set places after them.',
      'Project tab: the totals at the top show Without options, With all options and Options counted.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.164',
    date: 'October 21, 2026',
    title: 'Options on the project, room by room',
    changes: [
      'Project tab: With options at the top is back. It counts every room\'s optional upgrades in the project total, whatever each room\'s Cost tab shows.',
      'Project tab: each room with options has an Options chip on its row, in the room list and on the priority card. It shows what the options come to and whether they are in the project total; press it to leave that room\'s options out or count them again. A room left out reads Options off in red.',
      'Cost tab: the Optional upgrades card keeps its one switch. On a project room, a line under it says whether the project total counts this room\'s options, and why not when it doesn\'t.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.163',
    date: 'October 21, 2026',
    title: 'One switch for optional upgrades',
    changes: [
      'Cost tab: the Optional upgrades card has one switch. On, the options are counted and listed with the other parts; off, they are listed in their own section and left out of the total.',
      'The project total counts each room\'s options as that room\'s switch says. The Project tab no longer has its own With options switch or the options button on each room\'s row; it shows the total without options and with all of them.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.162',
    date: 'October 21, 2026',
    title: 'Design options and tied items',
    changes: [
      'Cost tab: design options. New option at the top of the Cost tab copies the whole room (drawing, racks, plans, cabling and quote) into a named option you can change into another build. Each option shows its room total; choosing one makes it the room, so every tab, the next save and the project total use it. The other options are kept in room_files\\design_options. Rename or remove them from the ... button; a removed option is moved to design_options\\removed.',
      'Project tab: a room with design options has a menu on its row to choose which one the project total counts.',
      'Cost tab: the Optional upgrades card has an Options in the project total switch for a room on a project. It\'s the same as the button on the room\'s row on the Project tab.',
      'Cost tab: tie items together from the tag button, like a mount with its display or a mic with its base. Removing or replacing either one asks first and names the other, and changing how many are bought says which items go with it. Untie from the same menu.',
      'Export to Google Sheets on a project with a live Google Sheet now updates that Sheet and opens it, instead of making another copy in Drive. If somebody typed into the Sheet, their edits are offered first, as on a save.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.161',
    date: 'October 21, 2026',
    title: 'Controls that fold and resize',
    changes: [
      'The controls above a page (Floor Plan, AV Flow, Racks, Cabling, Control Schematic, Catalog, Schema Editor and Flow Rules) can be dragged taller or shorter by the grip under them, like the side panes. A scrollbar shows when there is more than fits. Double-click the grip for the default height.',
      'Small Collapse all and Expand all buttons beside the page title fold or open every bar on the page at once.',
      'A page\'s title shrinks when its controls are folded, so the drawing gets the room.',
      'Floor Plan: the exports fold away with the toolbar, and the sheets, off-the-sheet, selected run, selected device and notation rows each fold to their names.',
      'Cabling and Control Schematic: the toolbar folds, and so does the Cabling row for what is selected.',
      'Catalog, Schema Editor and Flow Rules: the buttons fold (Save stays), and so do the catalog\'s search and filters and the description at the top of each schema and rules section.',
      'The folded project bar says Project bar, so it is clear what it brings back.',
      'The scrollbar on the tabs down the left side has its own room, so it no longer covers the selected tab.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.160',
    date: 'October 21, 2026',
    title: 'Drawings and pages at 150% and 200%',
    changes: [
      'AV Flow, Racks, Floor Plan, Cabling and Schematic: the drawings keep their text at drawing size whatever the Text Size is, so labels no longer spill out of their boxes or run under the cables at 150% and 200%. Use the zoom to make a drawing bigger. Exported pictures no longer change with your Text Size.',
      'Fixed at 150% and 200% text or Interface Size: the empty Floor Plan, Cabling and no-processor pages scroll instead of being cut off, the Schema Editor\'s coverage controls scroll above the list, and the Device Editor title, its price column and the Parts sort control fit.',
      'Faster drawing at large sizes: the floor plan image, the walls, the alignment grid and the AV Flow backdrop are no longer redrawn on every frame of a drag.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.159',
    date: 'October 21, 2026',
    title: 'Room to work at a large Interface Size',
    changes: [
      'Floor Plan, AV Flow and Racks: the bars above the drawing scroll, with a scrollbar, once they take more than half the page, so the drawing always keeps its share at a large Interface Size.',
      'Floor Plan: the Cable runs chips and the location counts (ceiling, rack, lectern and the rest) fold away to their names with the arrow in front of them.',
      'AV Flow: the fold button beside AV Signal Flow hides Find a device and the toolbar, and brings them back.',
      'Racks and Catalog: a fold button beside the page title hides the buttons; on Racks the rack tools row folds to its name too. Save catalog stays on screen.',
      'The project bar under the title (Project, the room name and the document buttons) hides with the up arrow at its left end. The thin strip left in its place brings it back.',
      'At an Interface Size above 125%, the tabs down the left side (Cost, Lifecycle and the rest) stay full size with their names, and scroll with a scrollbar when they do not all fit.',
      'Project, Rooms: clicking a room name opens that room on its Cost page, the same as the room picker and the priority list. On the open room it goes to the Cost page.',
      'No control module list: each room name opens that room on its Cost page with its devices that have no control module highlighted. The highlight stays until you leave the page.',
      'No control module list: Signal flow opens the room on the AV Flow page centered on that device, ringed so it stands out.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.158',
    date: 'October 21, 2026',
    title: 'Device manuals',
    changes: [
      'Devices: a Device manuals button beside the module manual opens the equipment maker\'s guides for the picked model, from the same Manuals catalog the CTS Dashboard reads. The module manual button is now called Module manual.',
      'Devices: a Manuals button beside the device tabs lists every device in the room with its manuals, and two reports of what\'s missing: device manuals for every model the modules support, and the module manual each python module still needs. Copy missing list puts the gaps on the clipboard.',
      'App Config: Manuals Folder says where device manuals come from. Blank reads the file share, or the Root Folder\'s manuals folder on a computer that can\'t reach the share. Use the file share sets it to the share. With no manuals in the folder, the manuals windows say so and ask for them to be added.',
      'Priorities and funding: the Department and Funding boxes keep up with typing. What you type is saved once the typing pauses, or right away on Enter or when you click away. It no longer re-totals the whole job on every letter.',
      'System: DTP Power Toggle 1 shows "(none - no button)" when it is blank, instead of an empty box. Any setting whose blank choice has a name shows that name the same way.',
      'System: every APC outlet in the new-room template supports reboot by default. Turn it off for an outlet that must only switch on or off.',
      'Python modules: the shared devices folder and the ControlScript template\'s modules carry each model group\'s commands and inputs, the Epson PowerLite laser module included.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.157',
    date: 'October 20, 2026',
    title: 'Each model\'s own commands',
    changes: [
      'Devices: the Keep Alive Command list and the Input and Aspect Ratio choices show only what the picked model has, when its python module says which models differ. A room\'s saved value its model doesn\'t have is flagged at load the same way a value the module lacks is.',
      'Modules: the Epson PowerLite laser module now covers the L610U, L730U, L570U and L890E families from Epson\'s command list (about 110 model names), and an L630U or L730U is offered only the inputs it accepts. Every other module that covers several models now lists its model groups, and says which of them lack a command or an input where the module itself knows: the IN1606 and IN1608 without the amp, the DTP CrossPoint 82 and 84, the SW HD 4K Plus sizes, and several Panasonic and Epson projector ranges.',
      'Project, Parts: on a part with no price, each room it is in is a link. It opens that room\'s Cost page with the part\'s line in the middle of the screen, outlined for a few seconds. On By room, the room\'s name does the same for its first unpriced part.',
      'Floor plan: the AV Flow tab\'s zoom bar sits over the sheet\'s corner: zoom out and in, Fit, 100%, and the magnifier (a lens beside the pointer that shows the sheet at full size, with its own zoom and size).',
      'Python module info editor: a module\'s model_support list is written back one entry per line rather than as one long line.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.156',
    date: 'October 19, 2026',
    title: 'Locked throws and remembered units',
    changes: [
      'Projection calculator: a throw distance entered in Throws (the projector\'s own or the room\'s) opens in the distance box already locked, so the screen size is worked from it. Unlock the box to try another.',
      'Floor plan: a selected projector has a Projection calculator button right after the screen it is paired with.',
      'Projection calculator: the units picked are remembered for next time, after the app is closed and opened again.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.155',
    date: 'October 19, 2026',
    title: 'Several screens at once',
    changes: [
      'Floor plan: Screen by size has How many. One click drops that many screens in a row, numbered Screen 1, Screen 2 and on after any already on the sheet, as one Undo step.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.154',
    date: 'October 19, 2026',
    title: 'Projector settings kept per projector',
    changes: [
      'Projection calculator: Save as the projector\'s throw distance also keeps that projector\'s settings (zoom, aspect, screen size, distance, lens shift, mounting and the units), so it opens again as it was. Apply keeps them too.',
      'Projection calculator: opened from the floor plan, the title is a drop-down of the room\'s projectors. Picking another keeps this one\'s settings and opens that one as it was saved.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.153',
    date: 'October 19, 2026',
    title: 'Room walls, locked-in calculations and worked-out reach',
    changes: [
      'Cost tab: each part on the Optional upgrades card shows its manufacturer, part number, model and category under its name, even while the options are left out of the room total.',
      'Projection calculator: opened on a projector or screen, Save keeps what was entered with that device, and it opens the same way next time, after the project is closed and opened again.',
      'Projection calculator and floor plan: Lock in records who approved a projector, screen or display, and when. While locked in, its angle, reach and size can\'t be changed in the calculator or on the floor plan, and its bar says who approved it. Unlock asks first and takes the approval off.',
      'Floor plan: a selected screen has a Diagonal slider in inches. The screen, its viewing angle and its reach redraw as it is dragged, to try sizes in the room, and one Undo puts it back.',
      'Floor plan: Room walls, once the sheet has a scale. Click two opposite corners of the room, then type its width along the front wall, its depth and its ceiling height in feet and inches, and say which side of the sheet the front wall is on. The walls are drawn with their lengths, the front wall named, and the square footage and ceiling under them; the button shows the room size and area.',
      'Floor plan: a selected device shows how far it is from the front, back, left and right walls, and says so in red when it is outside them.',
      'Projection calculator: opened from a floor plan with walls, the ceiling is the room\'s. It shows the screen\'s drop from the ceiling, and warns when the image runs above the ceiling, when the lens cannot sit below the ceiling even with its shift, and when the throw is longer than the room is deep.',
      'Floor plan: the reach of a screen, display or projector is worked out, not set by hand. A screen or display reaches six image heights, the farthest seat that can still read it, and follows its size. A projector reaches its paired screen, or its own throw distance, or the room\'s. The bar shows the reach; the Reach slider is only on cameras, mics and the like.',
      'Floor plan: Screen by size also takes the image measured on the wall as width x height, such as 11\'8" x 6\'5".',
    ],
  ),
  ChangelogEntry(
    version: '0.5.152',
    date: 'October 19, 2026',
    title: 'Screens by size and calculator locks',
    changes: [
      'Floor plan: Add device has Screen by size, for a room whose screen model isn\'t known. Pick the diagonal (type it or choose 100" to 165") and the aspect, and the image is drawn to that size. Any selected screen also has a Size button to set it the same way.',
      'Projection calculator: each box has a lock. A locked box cannot be typed in, and picking a projector spec or dragging the projector leaves it as it is.',
      'Projection calculator: in feet, the distance, screen size, image bottom and ceiling take feet and inches together: type 11\'8", 11\' 8", 11.5 or 140".',
    ],
  ),
  ChangelogEntry(
    version: '0.5.151',
    date: 'October 19, 2026',
    title: 'Power outlets, the AV Flow key and projector throws',
    changes: [
      'AV Flow: Power outlets lists every device in the room, not only the few that already had a power inlet. A device without one gets a POWER inlet when an outlet is set to feed it.',
      'AV Flow: Power outlets shows where each device is and lets you set its location on the same row. Fill in order can take everything in one location (the rack, the ceiling), and Add location makes a new one without leaving the window.',
      'AV Flow: the key lines every signal up on the same edge, AV cabling and network included, and no longer prints Network twice.',
      'Floor plan: a projector can be set to Auto from screen, and new ones start that way. Its reach is the distance to its paired screen and its angle is the one that fills the screen, kept within the lens zoom from the catalog. The bar says when the projector is too close or too far for its lens to fill the screen. Turned off, it keeps the beam it was showing.',
      'Floor plan: once the sheet has a scale, a projection screen starts at the size its catalog entry gives (such as 120") instead of a fixed 8 ft.',
      'Cabling: runs to a device with no location are left off the sheet instead of going to a Not placed yet box. A line above the sheet says how many were left off and which devices need a location. That line isn\'t part of the export.',
      'AV Flow: each box with a location says where it is on a line of its own at the top, under the name and model.',
      'AV Flow: with Edit on, drag the key anywhere on the drawing. Its pencil adds a note printed under the key, or puts the key back under the drawing.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.150',
    date: 'October 19, 2026',
    title: 'AV Flow toolbar groups and fewer crossing lines',
    changes: [
      'AV Flow: the toolbar buttons are in groups (Edit, Add and connect, Layout and view, Save and export), each with a name you can click to fold it away. The page title and device search sit on their own line above.',
      'AV Flow: Tidy layout also orders each column so as few cables cross as it can, moving each box level with what it is cabled to. Boxes with no cables keep their order.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.149',
    date: 'October 19, 2026',
    title: 'Labor tab layout',
    changes: [
      'Projects: on the Labor tab, an expanded room lists its crews and fees from the left edge instead of the middle.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.148',
    date: 'October 19, 2026',
    title: 'Removing a device from the AV Flow only',
    changes: [
      'AV Flow: the device edit window has a Remove from AV Flow only button. It takes the box and its cables off the drawing without adding it to the Cost page.',
      'AV Flow: in the device edit window, Rack U, Watts and BTU/hr line up with Name and Model.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.147',
    date: 'October 19, 2026',
    title: 'Finding devices, projector throws and locking',
    changes: [
      'AV Flow: a Find a device box in the toolbar. Type to search by name or model, or open the list and pick one, and the view jumps to that box and rings it for a few seconds.',
      'AV Flow: with Edit on, clicking a cable scrolls the cable list below the drawing to its row and highlights it. Clicking a row selects that cable on the drawing.',
      'Floor plan: each projector can keep its own throw distance. Click a projector to see its throw and set it; one without its own uses the room\'s.',
      'Floor plan: with more than one projector on the sheet, the Throws button lists every projector with its throw distance, plus the room\'s, to set them together.',
      'Projection calculator: opened on a projector, it starts from that projector\'s throw distance and saves back to it. The Throw distance box now lines up with the Aspect box.',
      'Floor plan: a Lock button on a selected device holds it in place. A locked device cannot be dragged, nudged with the arrow keys or removed with a right-click until it is unlocked, and shows a small lock on the sheet.',
      'AV Flow: moving one end of a cable now asks for the device first, from a list you can type into, then shows only that device\'s inputs or outputs to pick from.',
      'AV Flow: USB-C and USB connect without the adapter warning. A run between different plugs is listed as the cable it needs, such as USB-C to USB-A, in the cable list, the cable window, the cable schedule and the cable counts.',
      'AV Flow: a Dante port connects to a network switch port without the signal warning.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.146',
    date: 'October 17, 2026',
    title: 'Labor charges',
    changes: [
      'Cost tab: the tag button on any line can charge it to one of the room crews. Think lumber, conduit or parts a contractor or department needs. Lines you don\'t tag stay where they are.',
      'Charged lines move to a Labor charges section of their own, listed with the crew they go with and totaled before the room total. A switch counts them in the room total or leaves them out, like the optional upgrades.',
      'Projects: a With labor charges chip counts every room\'s charges in the project total or leaves them out. A Labor charges total sits beside it.',
      'Labor tab: fees charged with labor are listed per room and added up by job type and by who provides the labor, with labor and fees together.',
      'Estimate PDF, workbook and Google Sheet: each room has a Labor Charges section and a Labor charges line in its totals. The project Labor tab lists every fee charged with labor, and the Summary shows the labor charges total.',
      'Labor tab: the room list can also be sorted by labor amount, biggest first. In-kind labor and charged fees count.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.145',
    date: 'October 17, 2026',
    title: 'Buildings and departments',
    changes: [
      'Projects: the Buildings field has a drop-down listing every building on the job, with its room count and total. Untick a building to leave it off the project page, and the totals, rooms, equipment, labor and funding all follow. Every building is ticked when a project opens. A chip at the top shows what\'s hidden, with a button to show everything again.',
      'Exports and quote requests always cover the whole job, whatever buildings the page is showing.',
      'Priorities and funding: each room and line item has a Department. Under the budget figures, two tables break the budget down by building and by department: rooms, money set aside, share of the budget and what the rooms come to.',
      'Workbook and Google Sheet: the Summary tab lists the budget by building and by department.',
      'Labor tab: sort the rooms by project order, room name or priority. The job type and who-provides-it breakdowns are now above the room list, on the page and on the workbook tab.',
      'Labor tab: totals are worked out once per change. They used to be redone on every redraw.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.144',
    date: 'October 17, 2026',
    title: 'Project labor breakdown',
    changes: [
      'Projects: a new Labor tab lists every room with its labor cost, hours and the labor rates it\'s costed from. Open a room to see each crew line: job type, whether the rate is off the rate card or its own, techs, hours, rate, cost and who provides it.',
      'Labor tab: a breakdown by job type (department / contractor) with the rate, the rooms using it, hours and cost, and a breakdown by who provides it: paid by the job, our staff in kind, or another department.',
      'Projects: the Labor figure at the top of the page now opens the Labor tab.',
      'Workbook and Google Sheet: a new Labor tab with labor by room, by job type, by who provides it, and every labor line room by room.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.143',
    date: 'October 17, 2026',
    title: 'No more hangs on save',
    changes: [
      'Fixed: saving a project with its online copy froze the app. The whole job for the hidden Project data tab was read from the share one file at a time on the window, twice per save. Now it\'s read in the background a few files at a time, packed once for both the workbook and the Google Sheet, and compressed off the window.',
      'Backups before a save, and your own copies after it, run off the window.',
      'Opening a room reads its drawing, cost, rack and floor plan files in the background, and tidies an older room\'s loose files there too.',
      'Opening a project checks its rooms in the background, all at once.',
      'Team mode reads the saved file in the background after every save and open, and when combining.',
      'Reading the published workbook back after a save happens in the background.',
      'First-Time Setup checks its folders in the background.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.142',
    date: 'October 16, 2026',
    title: 'A project is never saved empty',
    changes: [
      'Fixed: closing a project while it was saving with an online copy could save an empty project over the real file. The save now finishes only for the project it started on. A project closed in the meantime isn\'t written anywhere.',
      'For a job published into its own folder, the online copy never writes its project copy over the project file itself.',
      'A project with no name and no rooms is never saved over a project file that has rooms.',
      'Every project save first keeps a copy of the file as it was, in a project_backups folder beside it (the last 20).',
      'Your own backups: every project you open or save is also copied into your own app data, in the backups folder (the last 60 of each). They\'re kept apart from the recovery copies, which are cleared on save. An empty project is never kept.',
      'Rooms: every save first keeps a copy of the whole room (the config and its drawing, cost and rack files) in room_files, backups (the last 10). Every room you open or save is copied into your own app data too (the last 30). A room closed or switched while it\'s saving isn\'t written, and an empty room is never saved over one that has its setup.',
      'Campuses: every save keeps a copy in campus_backups beside it (the last 20) and in your own app data. Saving a campus also backs up each project it points to before writing it, and never rewrites an empty project.',
      'The project workbook and the Google Sheet carry the whole job in a hidden Project data tab: the project file and every room\'s files. File, Open, Restore Project from Workbook puts the job back from a workbook or a Google Sheet downloaded as Excel. The project file already there is copied aside first, and room files already there are kept unless you ask to replace them.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.141',
    date: 'October 16, 2026',
    title: 'Tie in sequence, power outlets, no-spares jobs',
    changes: [
      'AV Flow: Tie in sequence ties one set of boxes named in order to another (12 decoders to 12 displays, 12 PCs to 12 encoders), or a run of one box\'s connectors, such as a power strip\'s outlets or a switcher\'s inputs. Pick the output and the input (HDMI 1 or HDMI 2, say), pair by the number in the names or in order, and pick the starting outlet or input. The list shows each run with a tick and what it would replace. One Undo takes them all off.',
      'AV Flow: Power outlets lists a power strip\'s outlets, each with a drop-down of every box with a power inlet, plus Fill in order for a set named in sequence. A box moved to a new outlet comes off its old one.',
      'AV Flow: Auto-route by name has a More ties button that opens Tie in sequence.',
      'Project page, Spares: No spares on this job turns off the No spare warnings for the project. The same switch turns them back on.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.140',
    date: 'October 16, 2026',
    title: 'Devices stay on the quote; route by name',
    changes: [
      'AV Flow: Recreate from config keeps the boxes you added by hand and the cables on them. It used to clear them, which took them off the Cost page too.',
      'AV Flow: removing a box from the drawing keeps it on the Cost page as a quoted line. Placing it back takes the line off again, so it\'s never quoted twice.',
      'AV Flow: Place undrawn lists every device not on the drawing (config devices and Cost page equipment) with a tick each, and places the ones you tick.',
      'AV Flow: Auto-route by name cables boxes whose names end the same, such as NAV Decoder Station 1 and Station 1, output to input on video. You see the list, with a tick each, before anything is drawn.',
      'NAV endpoints and the NAVigator are cabled to the network switch whichever way the switch or the NAV boxes go on the drawing: Add device, the Cost page, Place undrawn or the Devices panel.',
      'Cost page: an equipment line that isn\'t drawn has Place on the AV Flow on its menu. It draws the line without a config block. A line not in the catalog is drawn as a plain box.',
      'Cost page: adding a part always offers all three choices for equipment, rack hardware and other items: estimate only, estimate and AV flow, or estimate, AV flow and room config. Cable is estimate only.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.139',
    date: 'October 16, 2026',
    title: 'Edit shape, magnifier zoom',
    changes: [
      'AV Flow: Edit shape (in a device\'s Edit dialog) puts handles on the box\'s right edge, bottom edge and corner, so you can drag it wider or taller. The side connectors spread out to fill a taller box. Reset size puts it back, and Done hides the handles.',
      'AV Flow magnifier: - and + beside it change how big the lens shows the drawing (25% to 400%), and the size button makes the lens small, medium, large or extra large. Near the edge of the page the lens moves to the other side of the pointer.',
      'Catalog: the Netgear M4250-40G8F-PoE+ has ports 1-20 on the left, 21-40 on the right and power on the bottom.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.138',
    date: 'October 16, 2026',
    title: 'NAV endpoints on the switch in order',
    changes: [
      'AV Flow: in a room with a NAVigator, NAV endpoints are cabled to the network switch on its next free ports in order: encoders first, then decoders, then the NAVigator. It happens when they\'re added, and with Add all cables from config.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.137',
    date: 'October 16, 2026',
    title: 'Add many connectors, more categories',
    changes: [
      'Device Editor and the AV Flow device dialog: Add several adds a run of connectors at once (say 48) with one type, direction (input, output or both) and location (left, right, top or bottom), numbered from where you choose.',
      'New category: Network switch (no module), for switches with no control module behind them. It\'s offered as equipment but isn\'t tied to a config section or a base cost.',
      'Device Editor: Add or remove categories (at the bottom of the category menu) adds your own categories. They\'re saved with the catalog, so everyone using it sees them.',
      'Team chat: clicking anywhere off a picture you opened closes it, the same as the close button.',
      'Cost page: on a line whose part is already in the catalog, the catalog button now says Update (part) in the device catalog instead of Add this line. If that entry has no price, it says so, and the dialog asks for a list price before it saves. It used to just say the catalog already had an entry.',
      'Cost page: Other items is above Rack hardware.',
      'Cost page: the Optional upgrades card, above Equipment, also shows when only a labor crew is optional.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.136',
    date: 'October 16, 2026',
    title: 'Cost page tidy-up',
    changes: [
      'Optional upgrades card: Options in their own section shows only while Room total with options is on. When they\'re left out of the total, options are always listed apart anyway, so the switch did nothing. Options listed in their own sections are marked optional on the PDF.',
      'Cost page: the Optional upgrades card is at the top, above Equipment.',
      'Cost page: the row buttons line up on every table: the tag button, then replace, then the catalog, then the catalog price, then delete. On Other items and the cable lines the tag button moved into that column, and on cabling the base-cost button moved left of it.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.135',
    date: 'October 16, 2026',
    title: 'Cables from config, quantities across rooms',
    changes: [
      'AV Flow and the Cost page Cabling card: Add all cables from config draws every run the config describes, including ones deleted by hand. Boxes deleted by hand stay off. One press of Undo.',
      'Compare and copy: a part both rooms have in different numbers gets Copy quantity, and Copy all quantities does every one. A part typed on the Cost page takes the count. A drawn one in the open room is set the way the Qty box sets it, and in another room the count is quoted.',
      'Quantity minus and a lower typed count now take the units off even when they\'re cabled or in the config. Their cables come off, and a config device comes out of the room config with the count brought down. Taking a room from three projectors to two leaves two.',
      'Optional upgrade can be ticked on every line, drawn ones included, and on labor. Other items rows have the tag button too, with In kind and Furnished by. Remove options not bought takes a drawn optional part off the AV Flow and an optional crew off the labor.',
      'Cost page: an Estimate only switch at the top. Turned on, it hides the Wizard, Devices, System and Raw JSON tabs and deletes nothing. The room config, AV Flow, Floor Plan, Schematic, Cabling, Racks and Photos all stay. Turning it off converts it back to a programmed room.',
      'Other items: each line has Replace with another model, like the equipment, and can take any part in the catalog, mounts included.',
      'Project page: each room row shows its In kind value and its Options price. The totals strip at the top adds In kind and Options, and the Budget card shows the options, the in-kind value, a Rooms estimate with options switch, and the full list of in-kind items room by room.',
      'Project page: Deliveries and Quotes have swapped icons, and Equipment has its own.',
      'With a room open, the room close button stays beside the project close X on the Project tab, so you can close the room from there.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.134',
    date: 'October 16, 2026',
    title: 'Drawn parts swap across rooms, priority buys by line',
    changes: [
      'Compare and copy, Replace a part: you can now replace a part drawn on the other room\'s AV Flow, such as a camera or a Via Go. Its box takes the new model in place and keeps its cables and spot. It used to be grayed out.',
      'Project rooms whose priority buys only some categories, like P5 buying only projectors: each line has a Bought for priority tick on its tag button, and anything you add to the room is ticked for you. Lines left as existing show a box icon. Rooms whose priority buys everything have no tick.',
      'The project add-on for a priority, such as the P5 mount, is listed under Other items. Remove it to take it off that room only, or change its model, description or part and it becomes a line of that room, still bought for the priority.',
      'Cost page: Other items is above Cabling.',
      'Project page: the Packages tab is called Quotes.',
      'Optional upgrades: tick Optional upgrade on the tag button of any part added on the Cost page. An Optional upgrades card shows what the options come to and the room total with and without them, with switches for Room total with options and Options in their own section. The estimate PDF follows the switches and prints both totals.',
      'Optional upgrades, project page: With options beside the project total counts every room\'s options, and shows the total the other way. Each room with options has a button on its row to leave its options off the project total.',
      'Optional upgrades: Remove options not bought takes them off the room once it\'s gone out to buy without them.',
      'Equipment typed on the Cost page is left off as existing when the priority doesn\'t buy its category, the same as drawn equipment.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.133',
    date: 'October 16, 2026',
    title: 'Replace parts across rooms, sort the room menu',
    changes: [
      'Team chat: switching between light and dark mode with the chat open no longer trips over the chat button.',
      'Compare and copy: with Replace existing items on, a part only one room has gets a Replace a part menu. Pick a different part in the other room, such as its projector, and the copy takes that one off and puts this one on in its place. The confirm window lists what\'s taken off.',
      'Room menu in the title bar: Sort A to Z and Sort by priority at the bottom. By priority lists P1 rooms first, then P2 and on, with rooms that have no priority last. Your choice is remembered.',
      'AV Flow, Copy from a room: each copied device can be added as a new box, left out, or put in place of one this room has. A replaced box keeps its spot, cables, rack place and floor plan icon, and takes the model and part number from the other room. Replace matching types pairs them all by type in one press.',
      'Copy from a room, floor plans: each piece of gear placed on the copied sheets has a tick box. A sheet this room already has keeps its drawing and gets the ticked gear it doesn\'t have yet. Before, that sheet was skipped.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.132',
    date: 'October 16, 2026',
    title: 'Readable reaction counts',
    changes: [
      'Team chat: the number on an emoji reaction is now light or dark to suit the chip behind it, so it no longer shows as dark text in dark mode.',
      'Drawings: a dashed line or cable label with a broken length is skipped now. Before, the app kept trying to draw it forever.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.131',
    date: 'October 16, 2026',
    title: 'In kind: what we give from stock and labor',
    changes: [
      'Cost page: equipment, rack hardware, cabling and other items marked "In kind - from our stock" (the old Used from stock) are listed at what they\'re worth and left out of the total, the same as before.',
      'Labor: each crew has an in-kind button. "In kind - our staff" leaves its hours off the total and lists them at the rate as in kind. "By another department" does the same under that name.',
      'Totals: an In kind block under the total lists what\'s given and by whom (our stock, our labor, the owner, another department), with the in-kind value and the project value with it added.',
      'Estimate PDF, spreadsheet and text: an In kind table lists each line given, who gives it and its value, with the in-kind value and project value with in kind beside the totals. In-kind lines now say In kind where they used to say By others. The project workbook\'s building total adds the in-kind value of every room.',
      'Add equipment, cable, rack hardware or other items: tick "In kind - from our stock" to add a part from the shelf. Typed by name, it doesn\'t need to be in the catalog, and Value each sets what it\'s worth.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.130',
    date: 'October 16, 2026',
    title: 'Copy from other rooms, fewer combine nags, catalog combine details',
    changes: [
      'Cost items, Copy from another room: the room list was blank on jobs whose rooms each sit in their own folder, like the BSS test project. Rooms are named by their folder there now.',
      'Cost items, Copy from another room: Room file picks a room\'s config.json straight off disk, with no project needed. The project list starts with Open project file, then the open project and your recent projects. Rooms you opened lately are listed first, with a clock.',
      'Compare and copy: the window stays open after a copy, so you can copy one way and then the other before closing it. Both rooms are priced again after each copy.',
      'Compare and copy: Replace existing items lets you tick a part both rooms have. Copying takes the other room\'s line off and puts this one on in its place. A part drawn on the room\'s diagram can\'t be replaced from here.',
      'Room menu in the title bar: each room shows its priority on the job as P1, P2 and so on, and the button shows the open room\'s.',
      'Opening a job no longer rewrites it just because prices moved. Each PC re-priced every room at its own catalog prices and saved the totals into the shared job, so everyone else was asked to combine "room snapshots" for rooms nobody had touched. Rooms whose files changed are still noted and saved.',
      'Combine: a save that only differs in those room totals no longer asks you to combine, and the totals are left off the combine list and the combine history.',
      'AV Flow, Copy from a room: copies another room\'s AV flow, racks, floor plan sheets (with their drawings) and cabling sheet into this one, alongside what it has. Pick the room the same way as for cost items, then tick the parts. Jacks are renumbered for this room, and Undo takes the copy back off.',
      'Copy from a room: a device or rack part the other room uses that isn\'t in your catalog is listed first. Add each to the catalog, with the connectors drawn in that room and a category you can change, or leave it out of the copy with its cables and rack place.',
      'Combine, catalog: before you take another person\'s catalog save, a window lists each model they added or changed and every field, with your value and theirs. Each field taken goes in the combine history.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.129',
    date: 'October 15, 2026',
    title: 'Working-on tags: clear your own, a warning for others\', messages and history',
    changes: [
      'Working on tags: you can take off a tag someone else put on you. Every tag on the team page has an x, and the person button in the title bar unticks you.',
      'Working on tags: anyone can take anyone\'s tag off, but taking someone else off warns first. They get a direct message from you, and it\'s kept in their tag history.',
      'Working on tags: putting someone on a room, or taking them off it, sends them a direct message from you.',
      'Team page, Working on: History lists every change to your tags: who put you on what, and who took you off. Clear my tags now takes off the tags on you as well as the ones you placed (anyone you placed is told).',
    ],
  ),
  ChangelogEntry(
    version: '0.5.128',
    date: 'October 15, 2026',
    title: 'Sideways scrolling from the keyboard',
    changes: [
      'Save Room as Preset: the estate sheet name and jack prefix boxes line up.',
      'History, People: lists everybody who changed the job, its rooms or the campus. It only counted the job\'s own log, so people who worked in the rooms (like ngeiger and zpearse on the 600k refresh) were missing. Press a name to see their changes on the Changes tab, from every log. People is there when only a room is open too.',
      'Procurement log: the sideways scrollbar sits on the bottom edge of the window at all times. Before, it sat under the last row, or partway up the page. The last rows still scroll clear of the Screenshot and Export buttons.',
      'Scrolling sideways: when nothing is selected, Left and Right scroll the table or page under the pointer if it\'s wider than the window. In a text box they still move the cursor, and on a drawing with something selected they still move it. They\'re under Nothing selected in App Config, Keyboard shortcuts.',
      'Scrolling sideways: Shift and the mouse wheel scroll pages and tables sideways, and now have a test to keep it that way.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.127',
    date: 'October 15, 2026',
    title: 'Save a whole room as a preset',
    changes: [
      'File menu: Save Room as Preset saves the whole room as a room type: the AV flow, racks, floor plan sheets, cabling sheet layout, cost page, control schematic layout and the switcher inputs and outputs. The window sets its name, description, estate sheet name and jack prefix, and a tick for each part says what goes in.',
      'Room presets: a room made from one gets all of it. The cost page comes in whole when the room has none, keeping the room\'s own tax rate. A room with its own cost page gets only the preset\'s lines. Floor plan sheets come without their drawing images, which stay with the room they came from.',
      'App Config, Shared lists: the room and cost presets on the shared folder are listed, with what each holds and who saved it, a button to open each folder, and a delete button.',
      'Cost, Other items: a line off the catalog shows the catalog\'s price behind its unit price box and in Extended, the same as the equipment rows. It used to read blank and \$0.00 while the total still charged it. A price you type is this room\'s price for the line.',
      'Catalog: an entry can have no connectors. Deleting its POWER connector sets Power to None, so saving no longer puts it back. A part added to the catalog from Other items starts with none.',
      'Add equipment, cable, rack hardware and other items: All catalog items searches the whole catalog, says where each part goes, and files what you pick by its category: Equipment, Rack hardware, Cabling or Other items.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.126',
    date: 'October 15, 2026',
    title: 'Pick what to copy between rooms, and catalog autosave',
    changes: [
      'App Config, Autosave and recovery: Save the catalog automatically saves the device catalog on the same clock when it has changes. It merges with what others have saved, the same as Save, and waits while a changed entry has no category. It\'s off until you turn it on.',
      'Text boxes: Up and Down move a line in boxes on the Cost page, such as Scope of Work and Estimate Notes. They did nothing there before.',
      'Compare: tick the parts to copy, and copy either way: into this room, or into the other room, which is written to its cost file. A part the other room already has can\'t be ticked, and Tick all picks every missing part.',
      'Compare: you can now copy devices drawn on a room\'s diagram (projectors, switchers, speakers) and its counted cable runs. They go onto the other room\'s quote as added lines, under the same catalog model, quantity and room price.',
      'Cost items: Copy from another room opens the comparison ready to tick. Copying and applying a cost preset now list what\'s being added by category, add without replacing anything, skip what the room already has, and Undo removes them.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.125',
    date: 'October 15, 2026',
    title: 'Compare room costs, cost presets and text-box keys',
    changes: [
      'Catalog: saving a catalog entry that has no category asks for one, and says what each category limits the entry to: which lists offer it and how it\'s priced. Save without keeps it blank. Cancel stops the save.',
      'Catalog: the Category box says under it what the chosen category limits the entry to, and each category in the picker says the same when you hover over it.',
      'Keyboard shortcuts: App Config has a new In a text box section. Tab and Shift+Tab move between boxes, Up and Down move a line, and Home and End jump to the top and bottom of the box. You can change each one like the other shortcuts.',
      'Narrow windows: the sideways scrollbar on the Cost page, and on any page wider than the window, now sits on the bottom edge instead of partway up the page.',
      'Add equipment: devices filed under AV / Misc that have connectors (DTP extenders, speakers, network switches and the like) now show up in the search. Only AV / Misc entries with no connectors are treated as Other items.',
      'Cost: equipment added while the table is sorted by manufacturer goes into its manufacturer\'s group in alphabetical order instead of landing at the bottom of the table.',
      'Cost image and PDF: prices print as money, with the currency sign, commas and cents, so 11948 prints as \$11,948.00. Labor rates now show the currency sign too.',
      'Cost: Compare puts this room beside another room from this project or any other. Parts are matched by part number, and you see what only one room has, quantities and prices that differ, and the section and grand totals side by side. "Differences only" hides the parts that match.',
      'Cost: Cost items copies another room\'s added equipment, rack hardware, cable, other items, labor and fees into this room, with the prices typed on them. You can also save them as a cost preset in the cost_presets folder under the Root Folder and apply it to any room. Applying adds to what the room has (a fee it already has by name is skipped), and Undo takes it all back off.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.124',
    date: 'October 14, 2026',
    title: 'Team chat\'s X stays on top',
    changes: [
      'Team chat: the X that closes the chat now stays above other pop-ups, the way the chat window does. A dialog opened while the chat was up used to cover it.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.123',
    date: 'October 14, 2026',
    title: 'Shared folders by default, and a 0% tax warning',
    changes: [
      'App Config: a blank Root Folder now means the shared Configurator_Files folder on the file server when it can be reached, else the app\'s own folder.',
      'App Config: a blank Class Schedule now reads the file from the Calendar folder on the file server when it can be reached, else from the Root Folder.',
      'Find maintenance windows: At least has Other length... for any length to the minute, and Day from and to have Other time... for any clock time, so you\'re not stuck with the whole hours on the list.',
      'Tax rate: the box is outlined in red when the rate is 0%, on the Project tab, the room\'s cost page and the default in App Config.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.122',
    date: 'October 14, 2026',
    title: 'The chat count stands out',
    changes: [
      'Team chat: the unread count on the chat button is the color opposite your accent color, with black or white numbers, whichever reads. It used to be a solid white pill that never changed, which was hard to see on a light accent.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.121',
    date: 'October 14, 2026',
    title: 'Paths wait for you to finish typing',
    changes: [
      'App Config, Files and folders and Data files: a path is used once you stop typing for a moment, press Enter, or click out of the box. It used to fire on every letter typed or deleted: each keystroke went off to read a half-typed folder on the share, and the box was rebuilt under the cursor. A spinner shows in the box until the folder has been read.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.120',
    date: 'October 14, 2026',
    title: 'One tax rate for everyone on a job',
    changes: [
      'The tax rate is shared through the files. A job with no tax rate of its own takes the default of whoever opens or saves it with one, so the same job prices the same on every PC. Before, each person\'s own default was used, the totals came out different on each PC, and the job kept reporting its rooms as changed and asking to combine. A job set to 0% on purpose keeps 0%.',
      'A room that follows the base rate keeps the rate it was last saved at. If you have no default tax rate set, you price it at that rate instead of 0.',
      'A new project made on a PC with no default tax rate is left unset, so a colleague\'s rate can fill it in. It used to be set to 0%.',
      'Combine: a tax rate in someone else\'s save gets its own choice at the top of the window (use theirs or keep yours), and it says plainly that using theirs overwrites your tax rate. Where you both changed it, the choice says the same.',
      'Cost page, Edit in catalog: the List price and Education price boxes line up, and so do Category and Rack U. A helper line under one box used to push the other out of line.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.119',
    date: 'October 14, 2026',
    title: 'Room photos, and a pull before every publish',
    changes: [
      'New Photos tab for a room. Add photos and they\'re copied into a photos folder in the room\'s own folder, so they go wherever the room goes. They show as a grid. Click one to see it large, zoom in, and use the Left and Right arrow keys to step through. Photos copied into the folder by hand show up too. HEIC photos from a phone are listed and open in the Windows viewer.',
      'Online copy: Publish pulls the Google Sheet first and always asks before writing over it. If anything was typed into it, you see the changes first. If it can\'t be read (signed out, offline), it says so and asks before overwriting anyway. Before, a Sheet that couldn\'t be read was published over without a word.',
      'Online copy on save: if the Google Sheet can\'t be read first, the save leaves it alone and reports it as not updated, instead of writing over edits it couldn\'t check.',
      'Lists on every page, including the line lists in the Schematic and AV Flow edit panels, leave room at the bottom for the floating chat button, so you can scroll past the last row and click it.',
      'AV Flow: the moving arrows on a clicked line show in the magnifier too, at the magnifier\'s zoom.',
      'Schematic: zooms out much further. It used to stop once the drawing and a fixed margin around it filled the window, so you could barely zoom out on a small schematic at all.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.118',
    date: 'October 14, 2026',
    title: 'Bundles find their module',
    changes: [
      'Bundles and kits find their python module. A catalog model that\'s a driver\'s model with words added on the end now counts as that model, for example "ShareLink Pro 2000 Miracast & ShareNext US", "IN1808 IPCP SA LL" or "SMP 351 - 80 GB SSD". Adding one to the room config from the Cost page puts it in the right device family with the module filled in. It used to say no device family fits.',
      'Cost page: a new "Tie to a Python module..." choice on an equipment line. Pick the driver that talks to the product and the model is added to that driver\'s list of models, then the line is added to the room config. Every room after that finds the module for it. The "no device family fits" message offers the same thing.',
      'Combine: the window names who saved and on which PC ("jsmith on PC-9") instead of "Someone else". Opening a job saves the room check straight away, and that save never said whose it was.',
      'Combine: a job\'s rooms are shown by their name and id, like "BSS 103" (room10), instead of Room1, Room10.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.117',
    date: 'October 14, 2026',
    title: 'The magnifier works',
    changes: [
      'AV Flow: the magnifier works. Turning it on used to shrink the drawing area to nothing, the lens never heard where the pointer was, and in the installed app the picture it draws from was never taken. Now the square lens follows the pointer over the drawing, full size and sharp, with its minimap in the corner.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.116',
    date: 'October 14, 2026',
    title: 'Calmer highlights, a zoom bar, a magnifier that works, tidy schematic',
    changes: [
      'AV Flow: a zoom bar over the drawing, like the screenshot tool\'s, with zoom out, the zoom percentage, zoom in, fit the whole drawing on screen, and actual size. The mouse wheel now zooms all the way out too, and zooming after Fit to view behaves.',
      'AV Flow: the magnifier is a square that follows the pointer and shows that part of the drawing full size and sharp, with a minimap in its corner showing where in the room you are. It no longer turns the screen black.',
      'Schematic: Tidy layout spaces everything out evenly, with the processor in the middle and the devices around it in a full circle, grouped by how they connect. With more than 16 devices they\'re laid out as a table under the processor instead. One Undo puts it back.',
      'Cost: the device names editor for a line of config devices says what kind each one is (Switcher device 1, Power device 2) instead of SWITCHERDEVICE_1.',
      'Project: Refresh re-reads the rooms in the background and keeps the figures on screen until the new ones are in. It used to freeze the window while thirty rooms were read off the share.',
      'Rooms: locked, ready-to-approve and approved rooms are outlined again, in muted colors with a faint wash, instead of a solid fill. The outline eases in over a moment when the state changes and then stays still. No pulsing, no glow. The colors still lean toward your accent color and read on light and dark themes.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.115',
    date: 'October 14, 2026',
    title: 'Tidy layout, zoom out with a magnifier, cables not drawn',
    changes: [
      'Rooms: locked, ready-to-approve and approved rooms are now a solid tinted row with a colored stripe down the left. No outline, no pulsing. The colors lean toward your accent color while staying four different colors, and the room button at the top becomes a solid pill in the color.',
      'AV Flow: Tidy layout (always on the toolbar) lays the drawing out again so nothing overlaps: sources on the left, switching and processing in the middle, displays and projectors on the right. With more than six displays or projectors they\'re drawn as a table instead of one tall column. One press of Undo puts it back.',
      'AV Flow: zoom out as far as you like, and Fit to view now fits any room however small that makes it. Turn on Magnifier and a lens follows the pointer showing that part of the drawing full size.',
      'Cost: the cabling table has a Not drawn column for cable the job needs that isn\'t a run on the diagram. Add cable puts its count there, and Spares are now their own count on top of it.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.114',
    date: 'October 13, 2026',
    title: 'Room colors you can see, smoother syncing',
    changes: [
      'Rooms: the lock and review colors are checked against what they sit on (the page, the menu or the title bar) and darkened or lightened until they stand out, in light and dark mode and with any accent color. Once a room\'s outline has pulsed it settles to a quiet line and a light wash instead of glowing.',
      'Speed: when someone else saves the room or project you have open, the copy on the share is now read in the background instead of holding up the window, and History reads the other rooms\' and jobs\' logs in the background too.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.113',
    date: 'October 13, 2026',
    title: 'Locked rooms stand out',
    changes: [
      'Rooms: a room you\'re working on shows the same lock as one someone else has, in green instead of red, and says "Locked by you". The lock and editing badges are larger.',
      'Rooms: the room list on the Project page, the room drop-down, the room button at the top and the Priorities list outline each room in its state: red when someone else has it locked, green when you do, amber when it\'s ready to approve, blue when it\'s approved and ready to order. The outline pulses a few times when the state changes, then stays lit.',
      'Save: when someone else has the open room locked, a red lock and the word Locked sit beside the Save button. Pressing it asks whether to take them off the room, as Save does.',
      'Profile: your picture is much larger in Your profile, and your avatar in the top-right corner grows while the pointer is on it.',
      'Team chat: the hovering chat button is now your accent color, and its unread count is shown in the inverse colors.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.112',
    date: 'October 13, 2026',
    title: 'Hovering chat button shows up',
    changes: [
      'Team chat: the hovering chat button in the bottom-right corner now appears once the team chat has connected. In 0.5.111 it never showed.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.111',
    date: 'October 13, 2026',
    title: 'Hovering chat, combine details, typed cable lengths',
    changes: [
      'Team chat: the chat button now hovers in the bottom-right corner of the page, as in the CTS Dashboard, and fades back when the pointer is away. The chat icon at the top right is gone.',
      'Rooms: the editing and locked badges on a person\'s picture are larger, and the Priorities list on the Project page shows who\'s working on each room.',
      'Working together: a save made while another copy was checking the file (still being written, or held by the share) no longer loses its "saved the room - Combine" message. The check tries the file again for a few seconds instead of skipping that save.',
      'AV Flow and Cost: you can type a cable length in feet as well as pick it from the list. That works on the cable dialog, the Cable lengths list and the cost sheet\'s Add cable.',
      'AV Flow: a newly added device no longer lands on top of another. It moves down until it\'s clear.',
      'Combine: the message, the button and the review window now name the room, project and campus (for example "jsmith saved BSS 103 on Bessey Hall"), and the window lists the file and when the save was noticed. Changes are grouped under what they belong to. Open any line for its file, its place in the file and the whole value before and after. Rooms on a job go by their folder name instead of "room10".',
      'History: What has been changed now also shows other people\'s changes to every other room on the job (Other rooms) and, for a job on a campus, every other job there and its rooms (Campus). Each line says the job and room it was made in, and opening it shows the file it\'s kept in.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.110',
    date: 'October 12, 2026',
    title: 'Cost estimate readable in portrait',
    changes: [
      'Cost estimate: on a narrow or portrait window the page now scrolls sideways (scroll bar along the bottom) instead of squeezing the Device and Model columns until you can\'t read them.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.109',
    date: 'October 11, 2026',
    title: 'Chat opens on the newest message; favorite threads; who is working on what',
    changes: [
      'Team chat: every channel and thread now opens on its newest message. The chat used to stop partway up a long thread.',
      'Team chat: star a channel, room thread, project or direct message (the star beside its name at the top, or Add to favorites in its ... menu) and it moves to a new Favorites section at the top of the list. Star it again to put it back.',
      'Team page: a Working on list shows what everyone is tagged on (tickets and rooms) and which app each tag was made in (Dashboard, Builder or Instructor). Tags you placed have an x, and Clear the tags I placed takes them all off at once.',
      'Team: an app whose online note couldn\'t be replaced on the share (another PC had it open) no longer looks offline to everyone else. It writes the note in place instead.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.108',
    date: 'October 11, 2026',
    title: 'Typed quantities that go down, and part of a line from stock',
    changes: [
      'Cost estimate: typing a lower Qty on a drawn line now takes the extra units off the diagram, like the minus button, once you press Enter or click away. Cabled units and units in the room config stay, and the quote keeps the number you typed.',
      'Cost estimate: part of a line can come from stock (or anyone else) while you buy the rest. Pick "Only some of them..." on the line\'s furnished button and type how many. Only the bought ones are added to the total, and the quote notes how many are furnished.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.107',
    date: 'October 10, 2026',
    title: 'Crop on the screenshot tool',
    changes: [
      'Screenshots: the annotation editor has a Crop tool (beside the hand). Draw a box around the part to keep and press Apply crop. Copy and Save PNG then take only that part. The box shows its size in pixels while you draw it, the marks stay editable, and Reset crop brings the whole picture back.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.106',
    date: 'October 10, 2026',
    title: 'Settings the same in every CTS app, and light or dark at first start',
    changes: [
      'Application Configuration: Application updates (shortcuts, checking for a new version, the release folder) is now always the first card and Application logs the second, as in every CTS app. The rest follow in alphabetical order.',
      'Application logs: View logs, Open log folder and "Show log times in" (read the logs in this computer\'s time zone, UTC or a fixed offset), with the log folder setting under them.',
      'First-Time Setup asks light or dark as well as the accent color, starting on whatever Windows is set to.',
      'Log viewer: opens at the newest line straight away, even on a very long log.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.105',
    date: 'October 10, 2026',
    title: 'Team chat sections fold, and room threads reopen in a click',
    changes: [
      'Team chat: each section of the chat list (Channels, Room threads, Projects, Direct messages, Online now) folds to its heading with a click. The Room Config Builder remembers its own folds, apart from the other CTS apps. A folded section still shows the thread you have open, and its heading counts what\'s unread in it.',
      'Team chat: under Room threads, "Reopen a room thread" lists every room thread that\'s closed or was never opened here. Click one to bring it back. With more than six there\'s a box to find a room.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.104',
    date: 'October 10, 2026',
    title: 'No more save prompts for untouched rooms, and faster job loading',
    changes: [
      'Rooms: opening a room no longer marks it as changed when nothing was. A box on the AV Flow titled differently from its device in the config takes the config name as the room opens. That used to count as an unsaved edit, so switching away asked you to save. It happened on 14 of the 30 rooms on the 600k refresh job.',
      'Projects: opening a job reads six rooms at a time instead of one after another, so a big job on the shared folder loads several times faster.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.103',
    date: 'October 10, 2026',
    title: 'Tabs back to how they were, and quicker room switching',
    changes: [
      'Tabs: pages are no longer kept loaded after you leave them. It used about twice the memory and didn\'t speed up switching rooms, so each tab is built fresh when you open it again, as before. A new tab now zooms in slightly as it fades in.',
      'Rooms: switching rooms shows the new room as soon as it\'s loaded. Checking the job for rooms changed on other computers carries on in the background instead of holding up the switch.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.102',
    date: 'October 9, 2026',
    title: 'No more freezing when opening a room',
    changes: [
      'Opening a room on a project no longer freezes the window while the shared folder is slow. Checking the job\'s other rooms for changes used to happen one file at a time with the window stopped. That took half a minute on a 30-room job tonight. Now it checks them all at once in the background, and the window keeps drawing.',
      'Typing no longer waits on the shared folder. The title bar and banner checked it on every keystroke (whether there was a save to undo, whether the campus sheet was there).',
      'Combining saves no longer holds up the save after it, since the combine history is written in the background. A big combine puts at most 25 lines on the room\'s own history, with the rest under History > Combines, so it can\'t push out older entries.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.101',
    date: 'October 9, 2026',
    title: 'Raw JSON header on narrow windows',
    changes: [
      'Raw JSON: on a narrow window the "Applied" status moves under the page title instead of running off the edge.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.100',
    date: 'October 9, 2026',
    title: 'Who is on each room, and zooming tabs',
    changes: [
      'Project: each room on the Rooms list shows who\'s on it, as their picture with a small badge and the words beside it. The badge shows editing it now, working on it (a lock when it\'s locked for you), ready to approve, or approved and ready to order. The room menu in the title bar shows the same pictures.',
      'Rooms: the review marks are now called Ready to approve and Approved - ready to order.',
      'Tabs: changing tabs zooms. The new page grows in over the old one, which keeps growing and fades away.',
      'Tabs: the Schema editor stays ready once visited too, and measures the new template if the template setting was changed while you were away from it.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.99',
    date: 'October 9, 2026',
    title: 'Raw JSON and the catalog stay ready too',
    changes: [
      'Tabs: Raw JSON and the device catalog now stay ready once visited. Anything typed in Raw JSON is still applied the moment you switch tabs, and catalog edits still reach the rest of the app straight away. The catalog stays ready when another room is opened.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.98',
    date: 'October 9, 2026',
    title: 'Wizard, Devices and System stay ready too',
    changes: [
      'Tabs: the Wizard, Devices and System pages now stay ready once visited, like the drawing and cost pages. If the room was changed on another tab while you were away from one, it\'s rebuilt when you come back, so its fields always show the room as it is.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.97',
    date: 'October 9, 2026',
    title: 'Faster tab switching, and quiet while away',
    changes: [
      'Tabs: the AV Flow, Floor Plan, Cabling, Racks, Schematic, Cost, Lifecycle and Project pages stay ready once visited, so going back to one is instant and keeps its scroll and selection. They\'re rebuilt fresh when another room is opened.',
      'Tabs: each page fades in as it\'s shown.',
      'While the PC is locked or the window is minimized, the app stops checking the shared folder for chat, "working on" tags and other people\'s saves, and stops all animations. It still shows as open to colleagues, and catches up the moment you\'re back.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.96',
    date: 'October 9, 2026',
    title: 'Room locks, reviews, and choosing what to combine',
    changes: [
      'Rooms: while someone else is tagged as working on a room, it\'s locked. Save asks whether to take them off the room first, and saves only once they\'re off. Tag yourself on the room to save alongside them.',
      'Rooms: mark a room Ready for review, then Review complete once it\'s been checked, from the review button beside "working on" in the title bar or on the room\'s row on the Project page. Marking it ready again starts a new review.',
      'Rooms: the room menu in the title bar and the Rooms list on the Project page show an icon for someone working on a room (a lock when it\'s locked for you), ready for review, and review complete. Hover an icon for who and when.',
      'Combining saves: each change from the other person\'s save has its own box. Untick any you don\'t want, and your copy keeps what it had there. Approve all and Approve none tick or clear the lot.',
      'History: a new Combines tab lists every combine per room, per project or per campus, with the time, who combined whose save, and each line approved or left out when expanded. A copy of the file is kept, timestamped, before each combine.',
      'History: the combine log is saved with a backup and timestamped copies. The Combines tab says whether the backup matches the log, and Combine them merges the two when they differ.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.95',
    date: 'October 9, 2026',
    title: 'Add-on counts per room, and a tidier funding card',
    changes: [
      'Cost: a priority add-on, like a projector mount, takes the quantity set on a room\'s Cost tab (the plus, or a number typed in the box), so a room with two projectors can buy two mounts. Clear the box to go back to the priority\'s count. The project total follows.',
      'Project: on Priorities and funding, the budget figures and each priority\'s rooms fold away, and the rooms sort by name, budget or room total. Each room shows its total beside its budget, red when it comes to more, and each priority shows the rooms\' total under its budget. A room\'s name opens it on its Cost tab.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.94',
    date: 'October 9, 2026',
    title: 'Project note readable in every theme',
    changes: [
      'Cost: the project note at the top of a room\'s Cost tab has its colors measured against the theme in use, so its text and buttons read in Classic and Auris, light and dark, whatever accent you pick. Purchased - quote the whole room is a solid button that stands out from the note.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.93',
    date: 'October 9, 2026',
    title: 'Easier to read project note',
    changes: [
      'Cost: the buttons on the project note at the top of a room\'s Cost tab (Show the whole room, and Purchased - quote the whole room) are drawn in the note\'s own dark ink, so they read clearly against it.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.92',
    date: 'October 9, 2026',
    title: 'Rooms priced the way the project buys them',
    changes: [
      'Cost: a room opened from a project whose priority buys only part of a room ("Replaces only Projector") is priced the way the project buys it, with a note saying so and how many lines are left off as existing. Show the whole room switches to everything in the room and back.',
      'Cost and projects: Purchased - quote the whole room breaks a room off from its priority, so a requote prices the complete room instead of only the projector it already has. Back to what the priority buys puts it back. The project\'s quote follows it too.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.91',
    date: 'October 9, 2026',
    title: 'Room to work on the floor plan',
    changes: [
      'Floor plan: zooms out as far as it takes to see a large sheet whole. The old limit stopped short once the sheet filled the window.',
      'Floor plan: each group of the toolbar folds away to its name, and the button by the Floor Plan title folds the whole toolbar, for room to work on the sheet.',
      'Floor plan: a screen or display\'s color now colors its working area, and Throws and angles sets a color for each of its contrast ranges (7:1, 15:1, 50:1, 80:1).',
      'Floor plan: a screen or display\'s Reach sets how far back its working area is drawn. It starts at six image heights.',
      'Floor plan: clicking a slider\'s number opens it as shown, so you get 12\' 5" instead of 12.42. Leaving it unchanged changes nothing.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.90',
    date: 'October 9, 2026',
    title: 'Room light that adds up',
    changes: [
      'Floor plan and projection calculator: room light on a screen is now worked out from how much light the screen sends back, not its gain. A gain screen used to bounce back more room light as well as more picture, so it never helped and its working area was always narrower. Now a higher-gain screen holds contrast better straight on, as it does in a real room.',
      'Floor plan: a screen or display\'s working area shows a band for each content type it reaches (passive viewing, basic decisions, analytical decisions, full-motion video), so more room light narrows it a step at a time instead of making it vanish. Green is the content you picked and above. Amber is what it falls back to.',
      'Floor plan: when a screen is too dim for the content, it says what contrast it does reach straight on, and draws how far the next one down still works.',
      'Projection calculator: starts from the room light set on the floor plan, and names the content type the contrast is good for.',
      'Catalog: 82 classroom projectors added from projectorcentral.com, with list price, brightness, throw, lens shift, power and connectors. That\'s every Sharp/NEC, Panasonic, Epson and Sony classroom model still in production that the catalog didn\'t have, plus other makers\' classroom models released in 2026.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.89',
    date: 'October 8, 2026',
    title: 'Throws matched to the screen',
    changes: [
      'Floor plan: a projector and its screen stay matched to one image. A longer or shorter reach, or a wider or narrower throw, resizes the screen to the image it lands, and the screen\'s brightness and viewing distance follow. Make a screen wider and its projector zooms to fill it.',
      'Floor plan: the end of a projector\'s throw draws the image, labeled with its width, diagonal, throw ratio and brightness. It turns red when the lens can\'t zoom that far.',
      'Floor plan: Throw to screen sets a projector\'s reach to its screen and zooms it to fill the screen.',
      'Floor plan: click any number beside a slider (facing, angle, reach, width, line weight, and the calculator\'s zoom) to type it in. Lengths take feet and inches (12\' 6", 12 6 or 150"), and a typed reach or width can go past the slider\'s end.',
      'Floor plan: each throw, cone and viewing angle can have its own color (click the dot beside it in the device bar), and the key shows it. Throws and angles lists every one on the sheet so you can show, hide or recolor each, or all at once.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.88',
    date: 'October 8, 2026',
    title: 'Projector specs in the catalog',
    changes: [
      'Catalog: projectors keep their resolution, aspect, contrast, light source and life, zoom, lens shift, weight and noise, from projectorcentral.com, and the Device Editor shows them. Picking a projector in the projection calculator fills in its lens shift.',
      'Catalog: 209 projectors filled in from projectorcentral.com, with the power draw of 90 that had none.',
      'Sequential names start at 1 with the first unit of a series, and devices added on the AV Flow carry on the numbering of those already in the room instead of starting again.',
      'Numbers already on units are kept. "Screen 4" and "Screen 5" stay 4 and 5 instead of turning into a second Screen 1 and 2, and a new unit goes on the end. Taking the other of a pair off leaves the one left without a lone "1".',
      'Floor plan: while Measure or Set scale is on, clicks only measure. You can\'t pick up devices, places or labels on the sheet by accident.',
      'Floor plan: a Viewing angles switch hides or shows the cones, throws and viewing angles on screen. The export still offers a copy with or without them.',
      'Cost: the equipment table is sorted by manufacturer unless a room picks another order.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.87',
    date: 'October 8, 2026',
    title: 'Units numbered in sequence',
    changes: [
      'Cost: raising the quantity of a device on the AV Flow adds the extra units to the AV Flow, named on in sequence, so each one can be placed on the floor plan and the racks. 12 "Network PDU TV" and one more gives "Network PDU TV 13". One fewer takes the highest-numbered unit off when nothing is cabled to it. Otherwise only the quote\'s count comes down.',
      'Cost: several units on one line are named in sequence after the line\'s name, or after the name they share: "Computer Monitor 1", "Computer Monitor 2". A unit given a name of its own keeps it.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.86',
    date: 'October 8, 2026',
    title: 'Model search waits for a pick',
    changes: [
      'Devices page: the Model box works like the Python Module box. Typing only searches the list, and the model applies when you pick one (Enter picks the top match) or leave the box. Before, a pause in typing saved it and threw the cursor out of the box.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.85',
    date: 'October 8, 2026',
    title: 'Module search waits for a pick',
    changes: [
      'Emoji picker: the emoji under the mouse moves (in the full list and in search results) and is shown large with its name at the bottom of the picker, so you can see how it\'ll look before picking it.',
      'Team chat, with the style codes hidden (the eye): Backspace and Delete step over the hidden codes and take the letters you can see, and erasing a styled word takes its codes with it. No more half codes left behind.',
      'Devices page: typing in the Python Module box only searches the list. A module applies when you pick one from the list or Browse (Enter picks the top match), or when you leave the box if you typed the name by hand. Applying a module reads its .py file and defaults, which was too much to do on every letter.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.84',
    date: 'October 8, 2026',
    title: 'Typing a model no longer lags',
    changes: [
      'Devices page: the Model, Module and Input boxes write what you type once typing pauses, instead of on every key. A model is looked up in the catalog and carried to the AV Flow, the floor plans and the estimate, so typing or erasing one lagged badly. Picking from the list still applies at once.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.83',
    date: 'October 8, 2026',
    title: 'The project chat joins the team chat',
    changes: [
      'Smoother editing: the words boxes of the config form (names, labels, notes) are written when typing pauses, or when you click away, instead of on every letter. Each letter used to redraw the whole app.',
      'Estimate: the equipment rows stay where they are while you rename a device. They\'re put in order again when you come back to the page, or pick from the Sort menu.',
      'Editing together: "saved changes to this room" (and its merge button) only comes up when their save holds something your copy doesn\'t have.',
      'The project chat is now the project\'s thread in the team chat. It\'s the same chat as the CTS Dashboard and Instructor Contact, saved in the team folder, so you can read and answer it from any of them. There\'s one chat button now, the team chat\'s. Its sidebar lists every project\'s thread under Projects, and a button at the top of the chat goes to the project open here.',
      'A project\'s older chat (its <project>_chat folder beside the project file) and the old Everyone chat are copied in the first time they\'re opened here, under the people who wrote them. The old folders are left as they were.',
      'Search every project (the magnifier in the top right) lists every project on the share, each with a Chat button for its thread, and searches what was said in the project threads.',
      'Settings > Working together has a switch for the team features. Turn it off for a copy used on its own, away from the file share: no chat, no project threads, nothing written to the share.',
      'Renaming a device in the config form no longer lags. The name is written when typing pauses (or when you click away) instead of on every letter, which redrew the AV Flow, the floor plans and the estimate each time.',
      'Text effects: pick a different effect for the next word and each word keeps its own. The preview plays both, and half-deleted codes no longer show in it.',
      'The team page is as wide as the window allows, so every app\'s full name fits.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.82',
    date: 'October 8, 2026',
    title: 'Team chat fits the window; every emoji; #word threads',
    changes: [
      'Emoji: the picker has every emoji (about 1,500), with a search box. Type part of a name ("thumbs", "flamingo") and Enter picks the first one found. The common ones stay at the top.',
      'Start a thread by typing #word at the start of a message: "#lunch anyone?" posts "anyone?" in #lunch, starting it if it\'s new, and every CTS app sees it. The box says where the message will go before you send.',
      'With the codes hidden (the eye on the formatting bar), a message with a text effect is shown above the box as it will look, the effect playing.',
      'A long phrase with a text effect wraps instead of running off the side of the chat.',
      'The floating team chat shrinks to fit a smaller window and stays wholly on screen. It goes back to the size you left it when the window grows.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.81',
    date: 'October 8, 2026',
    title: 'Floor plans keep everything in reach; an All CTS apps chat',
    changes: [
      'Floor Plan: adding a drawing to a sheet that already has devices, '
          'markers or notes on it enlarges the drawing (keeping its shape) '
          'until it covers all of them, so nothing ends up past the edge '
          'where you can\'t reach it.',
      'A sheet with things past the edge of its drawing says so, with an '
          'Enlarge to fit button. Floor plan settings has a Drawing size: '
          '- 10%, + 10% and Enlarge to fit everything. A calibrated scale '
          'follows the drawing.',
      'Team chat: a new "All CTS apps" conversation, seen in every app, sits first in the list. Under it is this app\'s own conversation (the dashboard\'s "Everyone" is now "CTS Dashboard", with all its history), and you can open the other apps\' conversations from the list too.',
      "Who is online shows the version of the app each person has open, on the team chart and in the chat's Online now list.",
      'Animated emoji come from the team folder on the share (the whole set is kept there), then this PC, and the internet only when the share can\'t be reached or the app runs on its own.',
      'Floor Plan: you can drag the device, screen, projector, camera and settings boxes out of the way of the sheet. The same goes for the projection calculator, color pickers and cable colors.',
      'Projection calculator: a picture of the throw from the side at an angle. It shows the projector, its throw distance, and the screen with its width, height, diagonal and how far the bottom of the image is above or below the lens. Drag the projector closer or farther and the image grows or shrinks with it. Outlines mark the zoom\'s telephoto and wide ends. Drawn for light and dark mode.',
      'Projection calculator: a Units button (as on ProjectorCentral): throw distance and image size each in feet, inches, centimeters or meters, and brightness in foot-lamberts or nits. The boxes, results, tables and picture all follow, and the choice is kept for the next calculator until the app is closed.',
      'Projection calculator: a brightness gauge with what kind of room the image suits, and how far the lens shift can move the image up, down and to the sides.',
      'Devices on the floor plan are tied to their box on the AV Flow, not to the name on the estimate. Renaming a device or swapping its model no longer frees it to be placed again. Each unit is placed once, under its own name, and the name follows it everywhere. Devices placed before this are tied up the first time the room opens.',
      'Renaming a device on the floor plan renames it on the AV Flow, the config and the estimate.',
      'Floor Plan: a projector or screen box has the pairing menu too, so you can choose which projector goes with which screen.',
      'Cost: the name on a line of one device renames that device everywhere. A line of several has a dropdown of each one\'s name and an Edit names box.',
      'Catalog: displays have a viewing angle and cameras a field of view. A display, camera or projector placed on the floor plan starts with its cone from the catalog (a projector\'s from its throw ratio, reaching the room\'s throw distance), and the device box has a Catalog button to put it back.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.80',
    date: 'October 7, 2026',
    title: 'Team chat effects, moving emoji and a who-is-where chart',
    changes: [
      'Team chat style buttons switch: pressing a style that\'s on takes it off, and a new color, font, size or effect replaces the old one. Switching styles no longer leaves underline or strikethrough lines behind.',
      'Effects (the sparkle button on the formatting bar): Big, Small, Shake, Nod, Ripple, Bloom, Jitter and Explode, like an iPhone. They play when the message appears. Click the words to play them again.',
      "Emoji move, like in Teams (Google's animated Noto Emoji, kept on this PC after the first time), and a message of only emoji shows them large. You can switch both off in the Effects menu.",
      'Who is online: each app has its own color (Dashboard blue, Room Config Builder purple, Instructor Contact teal) in light and dark mode. The team page is a chart: a row per person, a column per app, with the page and room in each. In the chat, someone with several apps open is one row with a dropdown of their apps.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.79',
    date: 'October 7, 2026',
    title: 'Team chat with the CTS Dashboard, and shared room edits',
    changes: [
      'The team chat from the CTS Dashboard is here too (the speech bubble '
          'with people beside the project chat): direct messages, groups, '
          'room threads, topics, formatting, pictures and GIFs. It\'s the '
          'same chat as the dashboard and Instructor Contact, and each '
          'message says which app it came from.',
      'Who is online shows everyone in any CTS app, which app, and the room '
          'they\'re looking at.',
      'The open room has a "working on" button in the title bar: tag '
          'yourself or a colleague (they get a message). The CTS Dashboard '
          'shows the same tag on the room.',
      'Settings: Team Folder (blank uses the dashboard\'s), and Shared Rooms '
          'Folder. Save Room As starts in the shared rooms folder, and each '
          'save leaves a copy of the room there (switch it off below).',
    ],
  ),
  ChangelogEntry(
    version: '0.5.78',
    date: 'October 7, 2026',
    title: 'Descriptions in Check Defaults',
    changes: [
      'Check Defaults shows an (i) next to each key it can add back. Hover '
          'it to see what the key is for.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.77',
    date: 'October 7, 2026',
    title: 'Device names on the AV Flow, and saved rooms open as saved',
    changes: [
      'A device\'s box on the AV Flow is titled with the device\'s name from '
          'its config, including in rooms saved with an older title. '
          'Renaming the box on the AV Flow renames the device too.',
      'A room the app has saved opens exactly as saved: no fields such as '
          'keep_alive_qualifier are added back. Press Convert to run the '
          'conversion on it again.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.76',
    date: 'October 6, 2026',
    title: 'GIF search works out of the box',
    changes: [
      'GIF search in the chat now uses KLIPY, with a key built into the app, '
          'so it works with nothing to set up. You can still set a key of '
          'your own under Application Configuration > Working together.',
      'With no GIF key at all, the GIF button takes a link to a GIF and '
          'sends that.',
      'The log now notes when the screen stops drawing and when it comes '
          'back, very slow frames, the window being hidden or moved to '
          'another screen, and the key pressed just before the window '
          'closed. It\'s there to help track down freezes and black screens.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.75',
    date: 'October 6, 2026',
    title: 'Room quantities from the Sheet, and a better chat',
    changes: [
      'A projection screen on the signal flow gets its motor control wired '
          'automatically: to a screen controller, a relay on the control '
          'processor, or a wall switch placed beside it, whichever is free '
          'first. The order, and which of the three are allowed, are set on '
          'the Flow Rules tab under Projection screens.',
      'In the published workbook and Google Sheet, every other figure follows '
          'a room tab\'s Qty: the line\'s Extended and the room totals, All '
          'Items, Parts by Room and Core Components all read it.',
      'Pull brings room quantities back: change a Qty on a room\'s tab, set '
          'it to 0 or delete the row, and the room\'s estimate follows. A '
          'line added by hand changes or comes off. A device counted off the '
          'drawing takes the typed count, staying on the drawing at 0. Other '
          'edits on a room\'s tab are still listed in the history file.',
      'The Keyboard shortcuts section is one line per shortcut with its keys '
          'drawn as keycaps, and opens without the stutter.',
      'Chat: the search is a button that opens a bar over the conversation, '
          'filtering it and marking what matched, with All chats beside it '
          'for every project. The chat is laid out more cleanly, with the '
          'window choices in one Layout menu and messages from one person '
          'grouped.',
      'You can edit chat messages after posting, and they say (edited) for '
          'everyone once you have.',
      'Emoji reactions on chat messages: point at a message for quick ones '
          'or the full set, and click a reaction to add or take back yours.',
      'Pictures and GIFs in the chat. Paste a screenshot straight into the '
          'message box with Ctrl+V, add a picture from a file, or search '
          'GIFs online and pick one to send. GIF search needs a Tenor key, '
          'set under Application Configuration > Working together.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.74',
    date: 'October 6, 2026',
    title: 'Keyboard shortcuts and a throw diagram',
    changes: [
      'The projection calculator draws its answer like Projector Central '
          'does: a side view with the screen, the projector, the beam, the '
          'zoom range and where lens shift lets the lens sit, and a top view. '
          'The ceiling height is a new field.',
      'The calculator\'s screen size can be typed in feet as well as inches.',
      'Typing in the Catalog search no longer stutters. The list catches up '
          'when you pause.',
      'Boxes on the cabling drawing grow to show all of their text. Select '
          'one and drag its corner to resize it. Right-click and Fit to text '
          'sizes it to the text again.',
      'Keyboard shortcuts for what\'s selected on a drawing: Delete removes '
          'it and the arrows move it (Shift for a bigger step) on the floor '
          'plan, the signal flow in Edit mode, the cabling drawing and a '
          'picked-up rack device, which moves a U at a time. Esc lets go.',
      'A selected projector, camera, display or screen on the floor plan '
          'turns with [ and ], widens and narrows its cone with . and , , '
          'reaches further or less with = and -, and shows or hides the cone '
          'with V.',
      'Keyboard shortcuts in Application Configuration lists every shortcut '
          'and what it does, and you can change any of them: click the keys '
          'and press new ones.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.73',
    date: 'October 6, 2026',
    title: 'Extron prices updated',
    changes: [
      'The shared catalog has Extron\'s current list and education prices '
          'for 339 products, read off extron.com. Most went up about 10 '
          'percent. 32 products gained an education price they didn\'t '
          'have, and two list prices that were typed wrong are corrected.',
      '206 Extron products that Extron has retired are now marked retired, '
          'so they drop out of the pickers. Rooms that already use them keep '
          'their prices and connectors.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.72',
    date: 'October 6, 2026',
    title: 'Where screens and displays work',
    changes: [
      'Every projector and lens in the catalog has a Calculator button that '
          'opens the projection calculator with its throw ratio and lumens. '
          'A projector sold without a lens is offered the same maker\'s '
          'lenses.',
      'Displays in the catalog have a Brightness field in nits.',
      'Room light on the Floor Plan toolbar: how much light lands on the '
          'screens and what the content needs, from passive viewing to '
          'full-motion video. Screens and displays then show where the '
          'picture holds that contrast, out to six image heights, or say '
          'when it\'s too dim.',
      'Displays on a floor plan are drawn as wide as the panel, sized from '
          'the model on a scaled sheet, with the viewing area flaring from '
          'their edges like a screen. The calculator also sets a screen\'s '
          'gain and width.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.71',
    date: 'October 6, 2026',
    title: 'Projector specs and catalog filters',
    changes: [
      'The catalog has throw ratios and lumens for most projectors, from '
          'projectorcentral.com, so the projection calculator fills itself '
          'in. Models sold without a lens take the throw from the lens on '
          'the estimate.',
      'Hide warranties on the Catalog tab hides warranty extensions and '
          'service plans.',
      'US models only on the Catalog tab hides models made for other '
          'markets: UK, EU and other plug and plate versions, Epson EB- and '
          'CB- projectors, and Panasonic projectors for China, Europe and '
          'Asia. Both switches are remembered.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.70',
    date: 'October 5, 2026',
    title: 'Projection calculator and measuring',
    changes: [
      'The Floor Plan toolbar is grouped: the sheet and its look on the '
          'first line, with the exports at the right, and the drawing tools, '
          'the lists and the measuring tools on the second. Sheet, label and '
          'cable colors share one Colors menu.',
      'Projection calculator: throw distance from the screen size, or the '
          'image size from the distance, with brightness in foot-lamberts '
          'and nits, contrast in room light, lens shift and mounting height, '
          'brightness over distance and how it falls off to the side.',
      'The calculator takes the throw ratio and lumens off the catalog. '
          'Projectors and lenses have Throw ratio and Brightness fields in '
          'the Device Editor, and fall back to what their notes say. A lens '
          'on the estimate is offered for the projector beside it.',
      'Each room has a throw distance: set it with Throw distance on the '
          'Floor Plan toolbar, or save it from the calculator. The calculator '
          'starts from it.',
      'Projection screens on a floor plan are drawn as wide as the screen, '
          'and can show a viewing area that flares out from both edges, '
          'shaded brighter toward the middle.',
      'A projector\'s throw is shaded by distance. On a scaled sheet it '
          'carries rings giving the distance and how bright the image would '
          'be there.',
      'Select a projector or screen to see how far the projector sits off '
          'the screen\'s center line. Square to screen moves and turns the '
          'projector onto it, Aim at screen just turns it, and Square to '
          'projector turns the screen.',
      'Measure on the Floor Plan toolbar, once the sheet has a scale: click '
          'two points to get the length in feet and inches.',
      'Export PNG can leave the viewing angles, throws and their labels off '
          'the picture.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.69',
    date: 'October 5, 2026',
    title: 'Live device edits and Set scale',
    changes: [
      'Selecting a device on a floor plan puts sliders for its direction, '
          'cone angle and reach above the sheet, and the cone moves as you '
          'drag. The edit dialog shows its changes on the sheet as you make '
          'them too, and Cancel puts them back.',
      'Set scale on the Floor Plan toolbar: click both ends of something '
          'whose length you know, type its length in feet and inches, and '
          'the sheet is scaled from it. The button then shows the scale.',
      'The Floor Plan toolbar is laid out in two lines: the sheet\'s own '
          'settings first, starting with Plan settings, then the drawing '
          'tools, with the exports at the right.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.68',
    date: 'October 5, 2026',
    title: 'Devices on floor plans and cabling',
    changes: [
      'Floor plans have an Add device menu listing the equipment on the '
          'room\'s estimate, A to Z and each name once. Pick one and click '
          'the sheet to place its icon; a sheet takes as many of each as the '
          'estimate buys, and raising the quantity there makes room for more.',
      'Projectors, cameras and displays on a floor plan can be turned to '
          'face the way they point, and can show a field of view, throw or '
          'viewing angle cone with its own width and reach.',
      'The Device button on the Cabling tab offers the same estimate list '
          'with the same limits, and a projector or camera box can be turned. '
          'Other device still picks any icon.',
      'Duplicating a floor plan sheet now keeps its paper color.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.67',
    date: 'October 5, 2026',
    title: 'Animated menu button',
    changes: [
      'The menu button at the top left turns into an X while the menu is '
          'open, and back when it closes.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.66',
    date: 'October 5, 2026',
    title: 'Driver logins filled in',
    changes: [
      'The driver defaults review now ticks the driver\'s username and '
          'password when the device has none, so a Kramer VIA GO picks up its '
          'default login. A login already set is still left alone.',
      'Moving a device into another family now keeps its username along with '
          'its address and password.',
      'In the menu under your picture, the light and dark mode switch now sits '
          'with Your profile, and Application Configuration sits above Help.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.65',
    date: 'October 5, 2026',
    title: 'Room on the top bar',
    changes: [
      'When the top bar fills up, colleagues who have the file open show as '
          'just their picture. Hover over one to see their name, which room '
          'they\'re in and whether they\'ve got unsaved changes.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.64',
    date: 'October 5, 2026',
    title: 'Quieter about the catalog',
    changes: [
      'Starting the app no longer says a colleague has the catalog open just '
          'because they have the app running. It only speaks up once they\'re '
          'actually editing it.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.63',
    date: 'October 5, 2026',
    title: 'Where it stands, wider and optional',
    changes: [
      'The "where it stands" pop-up when a project opens can be turned off: '
          'untick "Show when a project opens" on it, or use the switch in App '
          'Config. The button on the Project tab still shows it any time.',
      'On a wide screen "where it stands" is wider, with the details beside '
          'the overview, so more of it fits without scrolling. Narrow screens '
          'keep the tall single column.',
      'The scroll bar in "where it stands" no longer covers the text.',
      'Closing a room while a project is open takes you back to the Project '
          'tab.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.62',
    date: 'October 5, 2026',
    title: 'Rooms no longer open as changed',
    changes: [
      'Opening a room no longer marks it as changed when you haven\'t '
          'touched it. Leads and boxes the config calls for are still drawn '
          'in when it opens, and they\'re saved with your next save.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.61',
    date: 'October 4, 2026',
    title: 'Chat and room type fixes, and the Auris look',
    changes: [
      'Opening another project while the chat was checking for messages '
          'could skip loading that project\'s chat, then pop up every old '
          'message as new. New messages in Everyone could also go missing at '
          'that moment. Both are fixed.',
      'In the separate chat window, accented letters and symbols no longer '
          'turn into garbage characters now and then.',
      'A chat message that couldn\'t be sent is put back in the box instead '
          'of being lost.',
      'The chat stays where you scrolled to while you read back; it only '
          'jumps to the bottom for a new message or another channel.',
      'The chat does less work while it\'s closed.',
      'Hyflex room type: the matrix and the DSP are joined on their DMP '
          'expansion sockets (the lead used to land on the DSP\'s audio '
          'output), and the power controller has all eight outlets, so the '
          'doc cam and USB switch get their power leads.',
      'Active learning room type: the ceiling speakers are driven by the '
          'matrix\'s 70V amplifier rather than straight off a DSP line '
          'output.',
      'Room types already saved in a shared folder keep their old wiring; '
          'delete the Hyflex and Active learning files there to get the fixed '
          'ones.',
      'In the Auris style, dialogs, menus, tooltips and messages lift off '
          'the page with a soft glow in dark mode and a soft shadow in light.',
      'When the device info editor can\'t write a driver because its '
          'folder is read-only, it says so and tells you how to fix it.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.60',
    date: 'October 4, 2026',
    title: 'A cleaner look and smoother motion',
    changes: [
      'In the Classic style, cards are flat with a thin outline, dialogs and '
          'menus have rounder corners, tooltips are easier to read and '
          'messages along the bottom float above the page.',
      'Switching tabs fades the new page in, and the highlight in the side '
          'menu glides to the tab you picked.',
      'Changing the theme settings is quicker.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.59',
    date: 'October 3, 2026',
    title: 'A New File button in the side menu',
    changes: [
      'While no room is open, the side menu starts with New File, the page '
          'for a new file, a new project or a campus. It folds away when a '
          'room is opened, as the room tabs drop in.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.58',
    date: 'October 3, 2026',
    title: 'Tabs in the built-in browser; the chat docks at the top or bottom',
    changes: [
      'The built-in browser has tabs: a link opened while it\'s up becomes a '
          'new tab, + opens an empty one (type an address or something to '
          'search for), and each tab closes on its own. Tabs not in front '
          'keep their pages.',
      'A docked browser takes its share of the window and the rest of the '
          'app makes room for it, so scroll bars reach their last rows.',
      'The chat can be docked across the top or the bottom of the window '
          'too. Use the buttons in its title bar, or App Config > Working '
          'together. Drag its inner edge to make it taller; the page makes '
          'room for it.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.57',
    date: 'October 3, 2026',
    title: 'The built-in browser docks where it should; a clearer deployment '
        'target',
    changes: [
      'The built-in browser sits in the same layer as dialogs and menus, so '
          'its "where this window sits" menu opens by its button, docking to '
          'a side works at any interface size, and you make a docked browser '
          'larger by dragging its inner edge. A resize shows an outline and '
          'only applies when you let go of the mouse, so there\'s no lag.',
      'File > Deployment target: the X that clears the target is inside the '
          'search field, so it reads as clearing the field, not '
          'closing the window.',

      'The side menu: Cost, Lifecycle, Wizard, Devices, System, Raw JSON, '
          'Schematic, AV Flow, Floor Plan, Cabling and Racks stay folded away '
          'until a room is open or a new one started, then drop in one after '
          'another.',
      'Combining the changes a colleague saved always shows you first what '
          'will be added (each change, where it is and what it was) and waits '
          'for you to confirm. Places you both changed are still asked about '
          'after.',
      'When somebody else is editing, their picture shows at the top '
          '(dimmed while they\'re only looking) with the Combine button beside '
          'it. The message that they opened the file shows once, and a waiting '
          'save is announced once instead of at every autosave.',
      'Chat: you can delete your own messages (the bin by the time) and add '
          'a picture with the picture button by Send. Click a picture to see '
          'it full size. Each message shows the picture of whoever wrote it '
          'beside the name.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.56',
    date: 'October 3, 2026',
    title: 'An Everyone chat; search every chat and project; a wider chat; '
        'older rooms show their data again',
    changes: [
      'An Everyone channel for anybody who uses the app, kept in the chat '
          'folder in the Root Folder on the share. It\'s there with or without '
          'a project open, and @ names anybody who has opened the app.',
      'Search every chat and every project: the search button on the title '
          'bar, or in the chat. Projects are found by name anywhere under the '
          'Root Folder, messages by what was said, who said it or the room. '
          'Click one to open it. If its project isn\'t open, that opens first.',
      'Drag the chat slide-out\'s left edge to make it wider. Its fill '
          'the screen button puts the chat in one half and the search in the '
          'other.',
      'Rooms whose files were named for config.json by an older version '
          '(config_cost.json and the rest, beside config.json or in a config '
          'folder) show their data again, and they\'re moved into room_files '
          'under the room\'s name when you open them.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.55',
    date: 'October 3, 2026',
    title: 'Export by Convert; the chat on the title bar only; your logo kept '
        'on the share; a roomier profile',
    changes: [
      'Export has moved down a row, beside Convert. The chat opens from its '
          'button on the title bar; the button that floated in the lower '
          'left is gone (notices of new messages still show there).',
      'The chat opens as a slide-out unless App Config > Working together '
          'says otherwise. Moving it from its own title bar lasts until the '
          'app is closed; turn on "Remember the last way it was opened" to '
          'keep it.',
      'The estimate logo chosen in Your profile is copied to the shared '
          'folder beside the avatars (assets\\logos, under your login), with '
          'a copy kept on this computer, so an estimate always has its logo '
          'even when the file it was picked from moves or the share is out '
          'of reach.',
      'Your profile is wider, so the scroll bar no longer sits on the '
          'Estimate PDF settings, and has a button by its title to make it '
          'fill the window.',

    ],
  ),
  ChangelogEntry(
    version: '0.5.54',
    date: 'October 3, 2026',
    title: 'Smoother dragging of the browser and the chat',
    changes: [
      'Dragging the built-in browser window or the floating chat panel '
          'now follows the pointer smoothly: the window moves as it is '
          'instead of being redrawn on every movement, and it starts '
          'moving the moment you press the mouse button.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.53',
    date: 'October 3, 2026',
    title: 'Project chat; a fuller history; Google sign-in with no setup; '
        'the toolbar rearranged; smoother typing',
    changes: [
      'Project chat: a conversation kept with the job, in a '
          '"<project>_chat" folder beside the project file, so everybody who '
          'opens it sees the same thing. No server needed. There\'s General, a '
          'channel per room, and one per tab people talk about. Open it from '
          'the chat button in the top right or the hover button in the lower '
          'left, as a slide-out, a floating panel you can drag, or a window '
          'of its own; the buttons in its title bar move it between the '
          'three.',
      'Type @ in the chat to name anybody who has opened the job or is in '
          'its history. A message that names you is drawn bold in the '
          'warning color, and the chat icon turns into a red @ until you '
          'read it. Other new messages show a count, and a notice in the '
          'lower left. A question, or a message naming you, opens the chat '
          'by itself (App Config > Working together turns that off).',
      'History: every change now records the name, email and computer '
          'beside the Windows login, and the room and tab it was made on. '
          'Rows read "Name (login)"; click one for everything recorded about '
          'it. The history can be searched and narrowed to one person, and '
          'a new People tab lists everybody who has opened the job, with '
          'when they first and last did and how many changes are theirs.',
      'The toolbar: the screenshot, Export and the chat are in the top '
          'right. Light/dark and Help are in the menu under your picture.',
      'Google sign-in with no setup: App Config > Working together has a '
          'Sign in with Google button that covers both the workbook upload '
          'and the live Google Sheet. The OAuth client is built into the app '
          '(GOOGLE_CLIENT_ID and GOOGLE_CLIENT_SECRET in secrets.json), so '
          'you don\'t need a JSON file. Your own client still works, under '
          'Advanced.',
      'Smoother typing in a room: the unsaved dot on Save is checked a '
          'quarter of a second after the keys pause instead of on every '
          'keystroke, and the check for who else has a file open no longer '
          'reads the file share on the screen\'s own thread.',
      'Who else is editing shows up within a few seconds: your copy tells '
          'the others as soon as you change something, and checks for them '
          'every two seconds instead of five.',
      'The live Google Sheet is no longer cleared and rewritten on each '
          'publish: only the cells that changed are written, so the Sheet\'s '
          'own version history shows what actually changed.',
      'Pull updates shows the whole picture first: every change that will '
          'be merged into the job, and every edit that will be dropped '
          '(typed in a tab the app can\'t read back, or a cell it couldn\'t '
          'read), each listed in full.',
      'A built-in browser: Google Sheets open in a floating window inside '
          'the app that can be dragged, resized or made to fill the screen. '
          'App Config > Working together turns it off.',
      'Updates are one click: the notice offers Close and Update, which '
          'installs straight away. There\'s no second Update to press.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.52',
    date: 'October 2, 2026',
    title: 'Room files named for the room; best match first in building '
        'search; the Excel workbook checked tab by tab; avatars show at once',
    changes: [
      'A room loaded from the processor layout (rooms\\SCI248\\code\\'
          'upload_to_root\\config.json) names its AV flow, cabling, cost, '
          'floor plan, history and racks files for the room '
          '(SCI248_cost.json), not for the folder (upload_to_root_cost.json). '
          'Files already named for upload_to_root are renamed when the room '
          'is opened. config.json keeps its name. Recent files, project '
          'pricing and the campus view show the room\'s name too.',
      'Building and room searches put the building whose code was typed '
          'first: "SCI" lists Science before Behavioral and Social Science. '
          'Then codes and rooms that start with what was typed, then names '
          'with a word that does, each alphabetical.',
      'The workbook in the synced folder is now compared with what was last '
          'published on every tab and every cell, the same as the live '
          'Google Sheet. Edits to a room\'s tab are listed before a save or a '
          'publish writes over them, and kept in the history file. Formula '
          'cells are compared as formulas, so a total that moved because a '
          'quantity changed isn\'t listed as an edit of its own; a formula '
          'typed over with a figure is.',
      'Avatars are drawn from a copy on this computer, so they show as soon '
          'as the app opens. The copy is checked against the file share in '
          'the background and replaced when the share\'s picture changes, or '
          'removed when it is taken off the share.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.51',
    date: 'October 2, 2026',
    title: 'Nothing typed in the Google Sheet is written over unseen; '
        'updates are noticed while you work',
    changes: [
      'Every tab of a project\'s live Google Sheet is now compared with '
          'what was last published, cell by cell. It used to check only Core '
          'Components, Deliveries and Purchase Orders, so a row changed in a '
          'room\'s tab was missed by every pull and written over by the next '
          'save.',
      'Those edits are listed with the rest whenever you pull, and before '
          'every publish (on save and from the Online copy box), saying the '
          'tab, the row, the column, and what it said before and now. The '
          'app can\'t bring an edit on a report tab back into the room, so '
          'those are marked for you to make by hand, and the whole list is kept in '
          'the project\'s .online_history.txt file before the Sheet is '
          'written over.',
      'Publish in the Online copy box now checks for edits first, the same '
          'as a save does. It used to write straight over them.',
      'Edits typed before this version\'s first publish can\'t be found: '
          'the comparison starts from the next publish.',
      'A new release is offered within half an hour of landing, the same as '
          'the CTS Dashboard. The check used to wait until nothing was '
          'unsaved, which could be the rest of the session. Installing still '
          'asks about unsaved work before the app closes.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.50',
    date: 'October 2, 2026',
    title: 'Closing a project leaves the Project page; online edits are '
        'kept in a history file',
    changes: [
      'Changes brought in from a project\'s Online copy (the workbook in '
          'the synced folder or the live Google Sheet) are also listed in a '
          'history file beside the project, named after it and ending '
          '.online_history.txt: when, who, where they came from, and each '
          'change as the review showed it.',
      'Closing a project always goes to the Cost tab. With a room open that '
          'is the room\'s cost; with none it is the start screen, with the '
          'recent files. Before, it could stay on the closed project\'s page, '
          'or go to Settings or the catalog.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.49',
    date: 'October 2, 2026',
    title: 'Publish a project to a live Google Sheet',
    changes: [
      'A project\'s Online copy can publish to one live Google Sheet as well '
          'as, or instead of, the synced folder. The Sheet is rewritten in '
          'place, its link is kept on the project so everybody publishes to '
          'the same one, and edits typed into it are pulled back the same way '
          'as from the folder.',
      'The Google client in App Config can be loaded from the JSON file '
          'Google Cloud downloads for it.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.48',
    date: 'October 2, 2026',
    title: 'Combine works again, and saves by others are flagged',
    changes: [
      'The Combine button on the top bar works again when somebody else '
          'saves a room or project you have open.',
      'A save by somebody else to the open room or project shows a badged '
          'Combine button on every tab, naming which file they saved.',
      'The Catalog tab shows a sync icon beside Reload when somebody else '
          'saves the catalog. Pressing it brings their changes in.',
      'Saving a room or a project no longer offers to open the file. It\'s '
          'the one you already have open. Open folder is still offered.',
      'Picking a room from the title bar while on the Project tab goes to '
          'that room\'s Cost tab. On any room tab, the tab stays and shows '
          'the room picked.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.47',
    date: 'October 2, 2026',
    title: 'Save a changed Cost line to the catalog',
    changes: [
      'A Cost line whose manufacturer, part number or price was changed '
          'from the catalog has a button at the right of its row that saves '
          'those changes to the catalog.',
      'Saving a project whose online copy is open or locked shows a brief '
          'notice naming the file, and the log records it. The project '
          'itself still saves.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.46',
    date: 'October 2, 2026',
    title: 'DTP power toggle buttons',
    changes: [
      'System settings have a dtp_power_toggle_1 key for the panel button '
          'that turns DTP power off and on at an IN1808 port. It\'s a '
          'dropdown of the ports that can do it (7, 8 or 1B), and blank '
          'means no button.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.45',
    date: 'October 2, 2026',
    title: 'Manufacturer and part number editable on the Cost page',
    changes: [
      'Click a line\'s Model cell on the Cost page to edit its '
          'manufacturer and part number. An edited line leaves the '
          'catalog: a warning says so, its price is kept as a room price, '
          'and a broken-link icon marks it. You can restore it from the same '
          'box.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.44',
    date: 'October 1, 2026',
    title: 'Settings moved to the profile and the File menu',
    changes: [
      'The gear button is gone from the title bar. Application '
          'Configuration opens from the profile menu now.',
      'The deployment target is on the File menu, which names the room '
          'that is set.',
      'Theme, colors, interface and text size, and the Estimate PDF settings '
          'are in your profile instead of Application Configuration.',
      'The box that shows when you hover over someone editing has a solid '
          'background.',
      'Names in the +N list of editors are in normal text instead of gray.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.43',
    date: 'October 1, 2026',
    title: 'Original app icon restored',
    changes: [
      'The app icon is back to the original hard hat and gear.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.42',
    date: 'October 1, 2026',
    title: 'Calendar invites easier to find',
    changes: [
      'Every open To-do shows "Calendar invite" beside its date, on the To do '
          'list and on the timeline\'s job list. Use it to add the to-do to '
          'your calendar or email it as an invite.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.41',
    date: 'October 1, 2026',
    title: 'Settings errors fixed, and up to five people editing at once',
    changes: [
      'Fixed: opening and shutting a Settings section, then scrolling, made '
          'the text boxes in it fail: a stream of errors, and boxes you '
          'couldn\'t click or type in.',
      'Each room on the procurement log folds to its heading, with Collapse '
          'all and Expand all.',
      'The profile holds your name, email and avatar; the theme, colors and '
          'sizes are back in App Config under Appearance.',
      'Out of the box the app works from its own folder, devices and '
          'documentation included. First-Time Setup says whether the file '
          'server can be reached, and Set to file server only works when it '
          'can.',
      'Combining saves no longer treats the defaults a room is given when it '
          'opens as somebody\'s edit, and it never joins two short values such '
          'as room numbers. Only notes and other text are kept side by side.',
      'History, completed and deleted notes are signed with the same name as '
          'the editing chips.',
      'With more than three people editing, the top bar shows three and a '
          '+N list of the rest. Each person\'s chip and list entry says which '
          'room they have open and which tab they are on.',
      'Long options in the System and Devices drop-downs are cut short with '
          'an ellipsis instead of running past the box.',
      'A blank av_flow_rules.json is installed with the app.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.40',
    date: 'October 1, 2026',
    title: 'Settings in sections, your profile, and deliveries on the order',
    changes: [
      'Settings are in sections that fold open and shut: deployment target, '
          'pricing, editing behavior, updates, autosave, logging, files and '
          'folders, working together, data files, shared lists and the '
          'processor connection. Logging has a section of its own.',
      'A profile button beside the gear shows your avatar, name and email, '
          'and opens your profile or Application Configuration. Your name, '
          'email, avatar, theme, colors and sizes are set in your profile.',
      'Hovering over someone who has the same file open shows their avatar '
          'large.',
      'The devices and documentation folders on the file server are the '
          'default for everybody who can reach it, whatever their Root '
          'Folder.',
      'Each purchase order on the Deliveries page folds to its heading, with '
          'Collapse all and Expand all.',
      'Logging a delivery of a part puts its PO on that part\'s order on the '
          'Equipment list, and marks it arrived once the whole quantity is in.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.39',
    date: 'October 1, 2026',
    title: 'Combining saves keeps everybody\'s work; reminders, attachments '
        'and avatars',
    changes: [
      'On the job list, Add lights up as soon as you start typing.',
      'A job note can be sent out as a calendar reminder: Add to my '
          'calendar opens it in Outlook, and Email as invite opens a new '
          'email with it attached. A note with no date asks for one.',
      'Pictures and documents can be attached to a job note. They are '
          'copied into a folder beside the project file; pictures and PDFs '
          'open in the app, anything else in its own program.',
      'Merges and saves of shared files now wait their turn instead of '
          'running together, with a Syncing chip while they work. Bringing '
          'in somebody else\'s project save no longer re-reads every room.',
      'On the Cost tab the tax name, tax rate and PDF boxes sit in one '
          'line; the rate\'s note no longer pushes its box down.',
      'Combining somebody else\'s save keeps everybody\'s new items: two '
          'notes, lines or rooms added at the same time are both kept, where '
          'one of them used to be lost.',
      'The combine window says in plain words what was changed, and keeps '
          'both versions wherever it can. Where it can\'t, you have to choose '
          'each one before Combine. Nobody\'s work is thrown away by default.',
      'The history has a Finished tasks tab: every completed or deleted '
          'job-list note, grouped by who finished it, with a filter for one '
          'person.',
      'Setting a note to Waiting on asks what it is waiting for, and takes '
          'files to go with it. The reason shows on the note.',
      'The timeline lists every job-list note, dated or not, and exports as '
          'a spreadsheet, a list (copied or saved) or a picture.',
      'App Config has Your avatar: a picture shown instead of your initials '
          'when others have the same file open. It is kept in the Root '
          'Folder\'s assets\\avatars (on the file share when that\'s the '
          'root).',
      'The Root Folder starts with av_flow_rules.json (blank, or the one '
          'installed with the app) and the devices and documentation '
          'folders, filled from the installed copies.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.38',
    date: 'October 1, 2026',
    title: 'Room for the scroll bar on First-Time Setup',
    changes: [
      'First-Time Setup leaves room on the right for its scroll bar, so it '
          'no longer sits on the Browse buttons.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.37',
    date: 'October 1, 2026',
    title: 'Setup starts on the app\'s own folder, with the file server a press away',
    changes: [
      'A new install starts with the Root Folder on the app\'s own folder. '
          'First-Time Setup shows the file server\'s Configurator_Files '
          'folder with a Set to file server button. An install already '
          'reading from the file server stays on it.',
      'Until a first file has been opened, the Open dialog starts in the '
          'Projects folder on the file server.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.36',
    date: 'October 1, 2026',
    title: 'The project total holds still while a room opens',
    changes: [
      'Opening a room from a project no longer makes the total jump up and '
          'back down. While the room is loading it is counted as its file '
          'says, and from memory once it has loaded.',
      'The Procurement and Responsibility grids show one scroll bar down '
          'the right and one along the bottom, instead of an extra pair '
          'beside the room column and under the headings.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.35',
    date: 'October 1, 2026',
    title: 'A steady project total; your own procurement columns',
    changes: [
      'The project total no longer jumps when a room is opened. Opening a '
          'room reads again only the rooms whose files have changed.',
      'Opening a project checks every room\'s files and records what each '
          'room priced at in the project file. When rooms changed since the '
          'last time, the Project tab names them with their old and new '
          'totals.',
      'Rooms at a priority that buys only some items, or that adds items, '
          'are taxed at the job\'s rate again. They had been quoted with no '
          'tax.',
      'The procurement log\'s Columns button adds your own columns, deletes '
          'built-in ones and ticks them back on, and has Delete all to start '
          'the columns over. Added columns are saved with the project, filled '
          'in by pressing a cell, and go into the picture and the '
          'spreadsheet.',
      'A column can also be deleted from its heading.',
      'Add rooms back lists the rooms taken off the procurement log with a '
          'check box each, so only the ones ticked come back.',
      'Moving a column on the Procurement and Responsibility pages is '
          'smoother: the line shows which side it will land, the sheet '
          'scrolls when the column is held near an edge, and a drop on a '
          'heading\'s edge still lands.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.34',
    date: 'October 1, 2026',
    title: 'Faster typing on the Cost tab; search and sorting for parts and deliveries',
    changes: [
      'Typing a name, description, manufacturer, part number or note on the '
          'Cost tab no longer lags. The change goes in when you pause, '
          'press Enter or click away, instead of on every key.',
      'On the Cost tab, a room on its project\'s tax rate shows the rate: '
          '"Project rate: 9.25%" above the box, and the rate in the box.',
      'The Deliveries page has a search box that finds deliveries and '
          'purchase orders by item, PO number, vendor, location or room.',
      'On the Deliveries page each delivery folds down to its heading line, '
          'Collapse all and Expand all do the lot, and the Purchase Orders '
          'and Delivered sections fold too.',
      'The Equipment page has a Sort by menu: order-by date, part, unit '
          'price, extended price, lead time, package or quantity, with an '
          'arrow that reverses the order.',
      'Adding a delivery or a purchase order shows each part with its '
          'manufacturer, model and part number, and the search finds parts '
          'by any of those as well as by name.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.33',
    date: 'October 1, 2026',
    title: 'The procurement log follows the rooms',
    changes: [
      'The procurement log follows the rooms. Every piece of equipment and '
          'hardware on a room is on the log, and a line shows the name the '
          'room has for it now. Rename or swap a part and the log, its '
          'spreadsheet and its picture change with it. A line whose item has '
          'left the room is flagged, not dropped.',
      'A whole room section can be removed from the procurement log, and '
          'removed lines can be put back from the toolbar.',
      'On the Procurement and Responsibility pages, drag the right-hand '
          'edge of a heading to set the column width. The width is kept '
          'with the project; double-click the edge to put it back.',
      'On the Cost tab, a line that is quoted but not drawn can have spares, '
          'the same as a drawn one.',
      'On the Cost tab, the name of every equipment, rack hardware and cable '
          'line can be edited, including lines counted off the diagram, so a '
          'row of twelve boxes can have one title instead of twelve '
          'names. Cleared, it goes back. Any text on the page can be '
          'selected and copied.',
      'On the Cost tab, the line above the Tax rate box says where the '
          'rate comes from: the project, the default, or this room.',
      'On the Project Rooms page the Equipment, Labor, Room total, Notes and '
          'buttons line up from row to row.',
      'Install windows are now called maintenance windows.',
      'A to-do with a due date is on the Timeline until it is done.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.32',
    date: 'September 30, 2026',
    title: 'Opening a file no longer marks it edited',
    changes: [
      'Opening a room no longer marks it as changed. A room on its '
          "project's tax rate was reading as edited the moment it opened.",
      'Somebody else with a file open is named only once they\'ve '
          'changed it (unsaved work, or a save since they opened it), not the '
          'whole time they have it open.',
      'On the Cost tab the Model heading sits directly over the model text.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.31',
    date: 'September 30, 2026',
    title: 'Procurement headings: rename them, whole words',
    changes: [
      'Pressing a Procurement column heading now lets you retitle the '
          'column as well as color it. The title is kept with the project '
          'and used by the spreadsheet and the picture; blank goes back to '
          'the usual one.',
      'A column heading never splits a word across two lines. It wraps '
          'between words, and a word too wide for its column is set a '
          'little smaller instead.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.30',
    date: 'September 30, 2026',
    title: 'Interface size; a full-height procurement grid',
    changes: [
      'App Config has an Interface Size: the whole window is drawn at the '
          'size picked there, whatever the Windows display scaling is. 100% '
          'is the size the app is at Windows 100%; Follow Windows keeps the '
          'old behavior. It runs from 50% to 200%. Text Size still applies on '
          'top, and now runs from 70% to 200%.',
      'The Procurement grid is a full window tall instead of the space left '
          'under the headings. Scrolled to, it fills the screen with its '
          'sideways bar at the foot.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.29',
    date: 'September 30, 2026',
    title: 'Build date; movable procurement columns',
    changes: [
      'Procurement columns can be dragged into a new order by the grip on '
          'each heading. The order is kept with the project and used by the '
          'spreadsheet and the picture.',
      'The Procurement grid fills the window, so its sideways scroll bar is '
          'at the foot of the screen. Click the bar or drag it, or hold Shift '
          'and turn the mouse wheel.',
      'A project has a build date, beside the tax rate. Equipment with no '
          'install date of its own is aged from it on the replacement plan, '
          'so a new building has its lifecycle from the day it opens. A year '
          'on its own can be typed.',
      'The room picker in the title bar has "Close this room", which leaves '
          'the project open.',
      'On the Cost tab, equipment and other items have one Add button each, '
          'like rack hardware and cabling. The dialog takes a catalog part, '
          'or just a name whose details can be filled in on the line later. '
          'The Model column sits a little clear of the name beside it.',
      'Warnings say a part is "missing pricing" and an item is "missing a '
          'vendor and will not be tracked". A job with no spares says so once '
          'on the workbook instead of twice.',
      'The Packages page describes vendors as the companies that will be '
          'sent a quote for equipment related to the current project.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.28',
    date: 'September 30, 2026',
    title: 'Procurement column colors and picture',
    changes: [
      'On the Procurement page, press a column heading to give it a color of '
          'its own, or put it back to its default. The colors are kept with '
          'the project, and the spreadsheet (on its own or in the project '
          'workbook) colors its headings to match.',
      'The Procurement page has an Image button: the whole log as a '
          'picture, in the column colors, to save as a PNG, copy, or '
          'annotate.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.27',
    date: 'September 30, 2026',
    title: 'Manufacturer and part number on every cost line',
    changes: [
      'Every table on the Cost tab (equipment, rack hardware, cabling and '
          'other items) shows each line\'s manufacturer, model and part '
          'number. A line added by hand, with no catalog part behind it, has '
          'its own manufacturer and part number to type, in the Add dialog '
          'and on the line. The room exports carry a Manufacturer column.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.26',
    date: 'September 30, 2026',
    title: 'Online Copy folder',
    changes: [
      'In Online Copy the folder can be typed or edited in place, and Choose '
          "opens in the job's own folder.",
    ],
  ),
  ChangelogEntry(
    version: '0.5.25',
    date: 'September 30, 2026',
    title: 'Estimate notice; procurement log in the workbook',
    changes: [
      'The Procurement page zooms and scrolls both ways with the device '
          'column held in view. The column headings are colored boxes of one '
          'size, and company, status and install phase show as colored '
          'labels. Each date can be typed or picked from a calendar, in the '
          'grid or in the line editor.',
      'The project workbook has an AV Procurement Log sheet, the same as the '
          'Procurement page exports.',
      "The project workbook's Responsibility sheet is the same as the one the "
          'Responsibility page exports.',
      'The standard terms are now the Estimate Notice, set in App Config and '
          "shown in their own box on the Cost tab, apart from the room's own "
          'notes. Room estimates print it last, on the PDF and in Excel; the '
          'project workbook leaves it off. Rooms that had the terms in their '
          'notes have them taken out when opened.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.24',
    date: 'September 30, 2026',
    title: 'Procurement log; a project tax rate; frozen room column',
    changes: [
      'Workbook sheets keep column A (the room or item name) in view when '
          'scrolling right, in Excel and in Google Sheets. The title wraps in '
          'column A instead of being merged across, and a note or a long '
          'sentence is labeled in column A with its text across the rest of '
          'the row.',
      "On the workbook's Summary, a long list of buildings wraps in column B.",
      'A tax rate can be set for the whole project, beside the project number, '
          'and every room uses it unless the room sets its own. Settings has '
          'a default tax rate that new projects start with. Clearing a '
          "room's tax rate puts it back on the project's.",
      "On the Cost tab, a line that is in the room config has a menu on its "
          'tick: "Not part of the room config" or "This product never needs '
          'a module" removes its device block and keeps it on the diagram and '
          'the estimate.',
      'The workbook\'s list of things to check before sending, and the '
          'warnings on the Project tab, say "1 part has" and "5 parts have" '
          'instead of "5 parts has" or "part(s)".',
      'The Project tab has a Procurement page: the AV procurement log for '
          'the contractor, room by room, with the status of each submittal '
          'and who it went to ("Submitted to DPR"), install phase, lead time, '
          'P6 dates and the date required on site. Fill it from the rooms or '
          'add lines by hand, and export it as a spreadsheet.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.23',
    date: 'September 30, 2026',
    title: 'Class schedule in the workbook; progress on job-wide edits',
    changes: [
      'The project workbook has a Class Schedule tab when install windows are '
          'on the timeline: a chart of the windows by date for each room, each '
          "room's week in half-hour slots with its classes and windows, and "
          'the classes meeting in those rooms.',
      'Part names on the room tabs, All Items, Parts by Room, the order '
          'timeline, spares, purchasing and vendor tabs link to their row on '
          'Core Components, and read their model and price from it.',
      'Swapping a confidence monitor to a Dell model names it a PC monitor.',
      'Swapping, renaming or pricing a part in every room shows a progress bar '
          'and no longer holds up the window while the rooms are read and '
          'written. Each room reads only the files the change needs.',
      'The room lists in the swap and rename previews leave room for the '
          'scrollbar.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.22',
    date: 'September 30, 2026',
    title: 'Rename on swap; a log file per day',
    changes: [
      'Swapping a part across the project can rename it too: a name typed '
          'in the swap preview goes on every swapped box and its control '
          'device, in every room.',
      'A new Rename button beside Swap on the project parts list names every '
          'box on that product, in every room, without changing the model.',
      'The session log starts a new file when the date changes, so an app '
          'left open overnight keeps each day\'s activity in its own file. '
          'The old file ends cleanly and the new one names it.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.21',
    date: 'September 29, 2026',
    title: 'New rooms come drawn',
    changes: [
      'A room saved for the first time (a new room, or one built from a '
          'project line item) gets its AV Flow file in room_files straight '
          'away, with its devices placed and the routing drawn from the '
          'config, as the AV Flow tab would on first opening.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.20',
    date: 'September 29, 2026',
    title: 'Everything from the shared folder',
    changes: [
      'File > Use Shared Folder for All Settings points the Root Folder at '
          'the shared Configurator_Files folder and clears every file and '
          'folder chosen elsewhere, so the catalog, rates, vendors and the '
          'rest are all read from there.',
      'Changing the Root Folder now reloads labor rates, base costs, '
          'delivery locations and vendors from the new folder instead of the '
          'files read before.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.19',
    date: 'September 29, 2026',
    title: 'A folder per room',
    changes: [
      'System Settings has Startup/Shutdown Audio Input and Output: a '
          'switcher input tied to the room audio at startup and shutdown. '
          'Both are blank in the default config.',
      'Each room is saved in a folder named for it, as config.json (the '
          'name the processor reads), with its signal flow, racks, floor '
          'plans, cabling, cost, history and backups in a room_files folder '
          'beside it. A room saved the old way is moved into this layout the '
          'next time it is opened, and the project follows it; save the '
          'project afterwards to keep the new link.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.18',
    date: 'September 29, 2026',
    title: 'One shared folder, edited together',
    changes: [
      'The Root Folder defaults to the shared Configurator_Files folder on '
          'doit-files. Anything that folder doesn\'t carry (the modules, '
          'manuals, template and buildings list) still comes from the '
          'app\'s own folder.',
      'Several people can have the catalog and the other shared files open '
          'and save at the same time. Each save waits its turn and keeps what '
          'others saved since you opened the file, instead of writing over '
          'it. A save held up for a moment by another person or a virus scan '
          'is retried instead of failing.',
      'Catalog entries, and items in the other shared lists, record who '
          'added them and who last changed them, and when. The Device Editor '
          'shows it above each entry.',
      'Every estimate carries the standard terms in its notes, now including '
          'the 60-day validity and approval wording, on the Cost tab, the PDF '
          'and the Excel exports. Notes you wrote are kept, with the terms '
          'after them, and older wording is brought up to date.',
      'Logging works as it does in the Extron debugger: one log per session, '
          'kept 30 days, every line stamped with its time zone, a header '
          'naming the version and machine, a note when the last session did '
          'not close properly, and a memory reading every minute. Settings '
          'has a Log Folder.',
      'Long sessions: the catalog\'s undo no longer copies the whole catalog '
          'on every change anywhere in the app, and keeps 20 steps instead '
          'of 60. A network drop is logged once, not every few '
          'seconds.',
      'Updated to the latest components, including the standalone Material '
          'library. Some light-theme text on colored panels is slightly '
          'softer.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.17',
    date: 'September 29, 2026',
    title: 'A folder per room, and a steadier catalog',
    changes: [
      'Each room\'s files now live in a folder named after the room, beside '
          'its config: the AV flow, racks, floor plans, cabling, cost, '
          'history, control schematic, backups, change log and imported '
          'pictures. The folder holding your rooms shows just the room, '
          'project and campus files. Rooms saved the old way are moved into '
          'their folder when you open them.',
      'Core Components lists only the products on the job. Devices with no '
          'control module are on the Control Gaps sheet.',
      'Pulling the online copy back finds a part even after the catalog has '
          'given it a part number or model since the copy was published. A '
          'row it still can\'t match is listed, not passed over as '
          'unchanged.',
      'Device Editor: typing in an entry no longer lags. The page remembers '
          'the open entry, search, filters, scroll position and unsaved '
          'changes when you go to another page and come back. Save catalog '
          'stays at the top right, and the other buttons wrap below it when '
          'the window is narrow.',
      'The Root Folder setting shows the app\'s own folder when nothing else '
          'is chosen, and the installer lets users save the files in it, so '
          'the catalog can be saved after a fresh install. A save that '
          'fails says where and why.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.16',
    date: 'September 28, 2026',
    title: 'Core Components comes back, and priority add-ons',
    changes: [
      'Online copy: pulling it back now reads Core Components too. A '
          'changed unit price becomes this job\'s price for that part in '
          'every room that has it, a changed name renames those devices, and '
          'a changed model is swapped in across the job. Then you\'re asked '
          'whether to update the catalog too (price, part number, or a new '
          'model).',
      'Publish-on-save no longer writes over a workbook whose Core '
          'Components has edits nobody has pulled; it holds and asks, as it '
          'already did for deliveries and purchase orders.',
      'Priorities: Replaces only can name items as well as categories, and '
          'take anything from the catalog. Add-ons quote extra items for '
          'every room at a priority (two speakers per room, say) on the '
          'project quote, without changing the room files.',
      'A cost line whose devices share a name shows it once, not once per '
          'device.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.15',
    date: 'September 28, 2026',
    title: 'Summary crew hours linked',
    changes: [
      'Project workbook: the Summary\'s crew hours and total labor hours '
          'add up each room\'s Labor section too.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.14',
    date: 'September 28, 2026',
    title: 'Summary totals linked, and rooms by priority',
    changes: [
      'Project workbook: the Summary\'s Rooms table reads each room tab\'s '
          'totals, and its Building total adds up the rooms that count.',
      'Priorities and funding: each priority has Add rooms, there is an Add '
          'priority button for the next one, and each room has a button to '
          'take it off the job. Rooms can be typed or pasted straight into '
          'any priority, an existing one or a new one.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.13',
    date: 'September 28, 2026',
    title: 'Workbook totals as formulas, and editable quantities',
    changes: [
      'Project workbook: each room\'s part names, models and part numbers '
          'also read from Core Components, and every total is a formula '
          '(the room totals, fees, tax, Parts total and the All Items room '
          'totals), so an edit on Core Components carries all the way '
          'through.',
      'Cost tab: Qty can be typed on every line, drawn ones included. The '
          'drawing keeps its own count, shown in the box until a quantity is '
          'typed; clear it to follow the drawing again.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.12',
    date: 'September 28, 2026',
    title: 'Master-list prices, faster project open, one doc cam',
    changes: [
      'Project workbook: each room\'s unit prices, and those on All Items, '
          'read from the part\'s row on Core Components. Change a price there '
          'in Excel or Google Sheets and every room with that part follows. '
          'A room priced differently keeps its own figure.',
      'Opening a project reads its rooms in the background with a progress '
          'bar, instead of the window freezing while a large job loads.',
      'A room type\'s document camera is no longer drawn twice when the room '
          'is opened.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.11',
    date: 'September 28, 2026',
    title: 'Room sorting, parts by room, and updated room types',
    changes: [
      'Find install windows: the rooms are a drop-down checklist, with '
          'Select all and Deselect all, in alphabetical order.',
      'The title bar\'s room picker lists rooms alphabetically by room code.',
      'Project > Rooms can be sorted by order added, room name or priority.',
      'Project > Equipment has a By room view: each room\'s parts, with '
          'quantity, unit price and a room total.',
      'The Budget card shows what remains after the rooms\' estimate.',
      'The three 2 Display room types have one APC in the rack and a SurgeX '
          'SX-DPP-102 behind each display, instead of three APC units.',
      'Catalog prices filled in from the RYG estimates sheet for 15 models '
          'that had none, including the Sony display, the Shure mics and the '
          'AVer cameras.',
      'Room types now use the DTP CrossPoint 82 4K IPCP Q SA switcher, the '
          'DTP3 CrossPoint 42 USB, and the tabletop TLP Pro 835T and 1035T '
          'touch panels. The 42 USB, 835T and 1035T are new in the catalog, '
          'and the 82 4K Q has current prices.',
      'Device Editor: entries that come with the catalog are no longer '
          'marked as yours. Yours, and My entries only, now mean entries you '
          'added in the app.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.10',
    date: 'September 28, 2026',
    title: 'Campuses you build, and replace-only priorities',
    changes: [
      'A priority set to replace only some categories now leaves the rest of '
          'its rooms off the project entirely: not bought, not installed, and '
          'not on the project export. The room files still list everything, '
          'and the totals say how many lines were left off as existing.',
      'Project workbook: where each part goes is now the Parts by Room tab, '
          'one column per room with the quantity, instead of a long "Rooms:" '
          'line under every part on Core Components.',
      'The Screenshot and Export buttons no longer cover the last rows of a '
          'page. Every page scrolls far enough to clear them.',
      'A project is no longer treated as a campus. File > New Campus starts '
          'empty, and a campus can hold rooms as well as projects. The Campus '
          'button on a project appears only once it is on a saved campus, and '
          'opening a campus no longer changes the open project.',
      'Open Recent and the start screen have Remove missing files, which '
          'forgets only the files that were moved or deleted.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.9',
    date: 'September 28, 2026',
    title: 'Projector-only priorities, and an All Items sheet',
    changes: [
      'A priority can buy only some categories, e.g. priority 5 buys only '
          'Projector. Use the Buys button on its heading under Priorities and '
          'funding. Everything else in those rooms is listed as "Furnished by '
          'existing" at no cost, and the room files are not changed.',
      'The project workbook, in Excel and Google Sheets, has an All Items '
          'sheet after the Summary: every priced line in every room, then '
          'each room\'s total against its target. Room names link to the '
          'room\'s own tab, and each room tab links back to All Items and the '
          'Summary.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.8',
    date: 'September 28, 2026',
    title: 'Several buildings, priorities and funding on a project',
    changes: [
      'Project > Buildings takes more than one building, separated by '
          'commas: "ARTS, HOLT, PAC".',
      'Paste a room list... on Project > Rooms adds one line item per line. '
          'Blank lines and repeats are skipped, and each room\'s building '
          'code is added to the job\'s buildings. Build or Swap on a line '
          'turns it into a real room when you get to it.',
      'Paste a room list... also reads spreadsheet columns: room type, '
          'Central or Dept, and a target price. Blank lines between groups '
          'can set priority 1, 2, 3 and so on.',
      'Project > Rooms has a Priorities and funding card: rooms grouped by '
          'priority with a subtotal for each, and the source and target price '
          'of every room. The budget is the maximum. Money can move between '
          'rooms, but a target that would go over the maximum is refused.',
      'The maximum can be locked. Unlocking it asks first, and the Budget '
          'card shows it with a lock while it is locked.',
      'Build all from room types... on the line items builds a room file '
          'for each line from its room type\'s preset, in the project\'s '
          'folder, and puts it on the job in place of the line. A line keeps '
          'its priority, source and target when it becomes a room.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.7',
    date: 'September 25, 2026',
    title: 'Fits a scaled display, and a setup program',
    changes: [
      'Display scaling: the window now always opens inside the screen. At 125% or 150% scaling its default size was larger than a laptop screen, so it opened with its bottom and right edge out of sight.',
      'Device Editor: the "Pick a model" note scrolls instead of running off '
          'the bottom of a short window.',
      'Setup program: the app can now be installed for everyone into '
          'Program Files, with optional Start menu and desktop shortcuts. '
          'Settings, recovery copies and logs stay in each user\'s '
          '%APPDATA%\\RoomConfigBuilder as before.',
      'Install windows added from Find install windows show on Project > '
          'Timeline\'s dates line as "Install - <room number>", including on '
          'a job with no parts yet.',
      'The project workbook\'s Order Timeline sheet lists the install '
          'windows: date, day, room, time and notes. A job with install '
          'windows and no parts still gets the sheet.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.6',
    date: 'September 25, 2026',
    title: 'Screenshot and export the install window timeline',
    changes: [
      'Find install windows has a screenshot button and an Export menu at '
          'the top right.',
      'The screenshot is the whole timeline, every room and every day in '
          'the range, not just what\'s on screen, ready to copy or to '
          'annotate and save as a PNG. It is titled with the job and the '
          'dates, and carries no how-to text.',
      'Export saves the timeline as Excel (.xlsx) or plain text, or copies '
          'it: the planned install windows first, then each room\'s classes '
          'and free windows day by day.',
      'The preset estimate notes now also say what is excluded: electrical, '
          'conduit, raceway, patching and painting (arranged through '
          'Facilities Management Services), and new or repaired network '
          'jacks (a Telecommunications Services request). Estimates '
          'that already have notes keep them.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.5',
    date: 'September 25, 2026',
    title: 'Install window timeline, and the corner buttons tuck away',
    changes: [
      'The screenshot button floats in the lower right corner, just above '
          'Export, and drops into the corner itself when there is nothing '
          'to export. It has left the title bar.',
      'Screenshot and Export fade and shrink into the corner until the '
          'pointer comes near, so they no longer sit over the last rows of '
          'a page. Each wakes up on its own.',
      'Find install windows has a Timeline view (the default): each day is a '
          'row with its classes drawn as blocks and the free stretches '
          'between them in green, like the debugger\'s Room Timeline. Click '
          'a free block to put it on the job; it turns solid. Runs of free '
          'days share one row. The List view is still there.',
      'Find install windows is quicker with long date ranges and several '
          'rooms: each room\'s days are worked out once per change of '
          'settings, and only the rows on screen are built.',
      'PDF wording and Base costs windows are wider, and their scrollbar '
          'sits beside the boxes instead of over them.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.4',
    date: 'September 24, 2026',
    title: 'Install windows from the class schedule, and screenshot sizing',
    changes: [
      'Project > Timeline has an Install windows card. Find install windows '
          'reads the Facilities class schedule export (the same '
          'FacilitiesLinkClassScheduleDaily.csv the CTS-Dashboard uses) and '
          'lists, for each room on the job, when it\'s free: the stretches '
          'between classes and the whole days with nothing booked (breaks, '
          'the weeks between terms).',
      'Choose the date range, how long a window has to be, the working day, '
          'and whether weekends count. Click a window to put it on the '
          'timeline; click it again to take it off. The windows are saved '
          'with the project.',
      'The schedule file is set in Settings (Class Schedule) or from the '
          'finder itself.',
      'Screenshot annotation window, matching the CTS-Dashboard: the title '
          'and Copy / Save PNG / close stay on the top row at any window size, '
          'and only the drawing tools wrap underneath.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.3',
    date: 'September 24, 2026',
    title: 'File menu text in full, and Settings fills the window',
    changes: [
      'File menu lines no longer lose their last word on Windows (Open '
          'Project... could show as just "Open"). A menu line never wraps now '
          'and has a little room to spare.',
      'The processor transfer windows say Upload Config and Download Config '
          'too, in the title and on the button, to match the File menu.',
      'Settings fills the whole window under the title bar, and scrolls with '
          'the mouse wheel or the scrollbar wherever the pointer is. The gear, '
          'its X or Esc still close it.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.2',
    date: 'September 24, 2026',
    title: 'Clearer File menu, and the estimate PDF is back on Export',
    changes: [
      'The Export button on the Cost tab lists the estimate as PDF, Excel, '
          'text and clipboard again. They were missing whenever you switched '
          'to the Cost tab from another page.',
      'The File menu says what each item does: New Room, New Project, New '
          'Campus, Open Room..., Open Project..., Open Campus.... Open Recent '
          'shows each file\'s name with its full folder under it.',
      'Download and Upload in the File menu are now Download Config and '
          'Upload Config.',
      'Opening a room picks its deployment processor automatically when the '
          'processors list has exactly one for it. It matches on the building '
          'code and room number (AGYM 129), or failing that the file name, '
          'and never guesses between two processors with the same name.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.1',
    date: 'September 24, 2026',
    title: 'A File menu, Settings as a window, and Export in the corner',
    changes: [
      'A File menu (the three lines in the top-left corner): New and Open for '
          'a room, a project or a campus, Open Recent opening to the side, '
          'and Download from / Upload to the processor.',
      'Settings opens as a window over the page you were on. Clicking the '
          'gear again, its X, or Esc closes it and puts you back. The gear is '
          'the far-right button, with Help just left of it, and the '
          'screenshot beside the light/dark toggle.',
      'Save is in the right-hand corner of the second row, beside Convert.',
      'Export floats in the lower right and lists what\'s open (the room, '
          'the project, the campus), each once. The workbook is no longer '
          'offered twice (the Project tab\'s and AV Flow\'s own workbook '
          'buttons are gone, and on the Cost tab the estimate is listed once).',
      'Two tests that failed on Linux/macOS pass everywhere now. The older '
          'Panasonic PT-VMZ driver copy no longer claims the same models as '
          'pana_vp_VMZx, which the app was already using for them.',
    ],
  ),
  ChangelogEntry(
    version: '0.5.0',
    date: 'September 24, 2026',
    title: 'Editing together, a tidier toolbar, budgets and Google Sheets',
    changes: [
      'Several people can have the same room, project or catalog open from a '
          'shared folder. Everybody else who has it open shows on the banner '
          'with their Windows user name (a pencil means they have unsaved '
          'changes). When one of them saves, a "<name> saved - Merge" button '
          'brings their changes in; anything you both changed is listed for '
          'you to pick. Save merges first too, so the second person to save '
          'never erases the first. You can turn it off in App Config.',
      'The files stay JSON. That\'s what makes the merge work on any shared '
          'or synced folder. config.json is exported exactly as before.',
      'Title bar: Save is now at the far left, with Undo, Redo and History '
          'beside it. Export, the light/dark toggle, Settings and Help are at '
          'the far right.',
      'One Export menu replaces the workbook, publish and per-tab export '
          'buttons, and on the Cost tab it also holds the estimate as PDF, '
          'Excel, text or clipboard. The Cost tab\'s own Screenshot, Save AV '
          'Setup and Export buttons moved into the toolbar\'s Screenshot, '
          'Save and Export menus.',
      'Upload workbook to Google Sheets (Export menu): straight into your '
          'Google Drive as a Sheet once a Google client is set in App Config, '
          'otherwise it saves the .xlsx and opens Google Sheets to upload it.',
      'Catalog spec sheets: set a shared Spec Sheet Folder, attach a sheet to '
          'any device (filed as <maker>/<model>.pdf) and open it from the '
          'catalog. Sheets named after the model are found automatically.',
      'Project budget: set a total budget on the Project tab and add planned, '
          'committed and spent lines as the job goes, with remaining and the '
          'rooms estimate shown beside it.',
      'Keyboard: Ctrl+S saves, Ctrl+Shift+S is Save All, Ctrl+Alt+S is Save '
          'As.',
      'Updates install in one click: the update notice and App Config both '
          'have Close and Update, which closes the app, installs and opens it '
          'again (you\'re still asked about unsaved work first). Options... '
          'on the notice is the old step that also offers shortcuts.',
    ],
  ),
  ChangelogEntry(
    version: '0.4.3',
    date: 'September 23, 2026',
    title: 'The update notice installs again, and Windows 11 in the log',
    changes: [
      'Updates: pressing Update on the update notice now goes on to the '
          '"Close and Update" step. Before, the click itself made the '
          'notice disappear for two minutes, so an update could only be '
          'installed from App Config.',
      'The log, and logs copied or exported from the log viewer, name '
          'Windows 11 correctly, with its release and build (for example '
          '"Windows 11 Enterprise 25H2 (build 26200.6899)"). Windows tells '
          'apps that every Windows 11 machine is Windows 10, so the log used '
          'to say Windows 10.',
    ],
  ),
  ChangelogEntry(
    version: '0.4.2',
    date: 'September 23, 2026',
    title: 'A log viewer, and help that can fill the window',
    changes: [
      'App Config > View logs opens the log viewer: '
          'the recent log files, newest first with this session\'s marked, '
          'and a search and Problems only to '
          'find the part that matters. The expand button makes it fill the '
          'window.',
      'Copy puts this file, what is shown, or all recent logs on the '
          'clipboard, ready to paste into a ticket, an email or a Teams '
          'message. Export saves the same as a .txt file to attach. Both '
          'start with the app, its version, the computer and the user, so '
          'whoever gets it knows where it came from.',

      'Help has an expand button beside the close button: it makes the help '
          'book fill the window instead of stopping at a fixed size, for '
          'reading a long topic or the changelog without scrolling a narrow '
          'column. Press it again to go back. The choice is remembered until '
          'the app closes.',
    ],
  ),
  ChangelogEntry(
    version: '0.4.1',
    date: 'September 22, 2026',
    title: 'Estimate PDF options, shipping and search',
    changes: [
      'You can change the estimate PDF title on the Cost tab to "CTS '
          'Estimate", "Audio Visual Estimate" or anything else. Left blank it '
          'still says Estimate.',
      'PDF subtitle, beside the title, changes the line printed under it. '
          'Left blank it shows the room name, as before.',
      'PDF wording lets you rename the other fixed words on the PDF: the '
          'section headings, Project, Date, Prepared by, Shipping, Subtotal '
          'and Total. Reset all puts them back.',
      'Add text or list sections to the Cost tab, each with its own title. '
          'They print on the PDF above the pricing or below the totals, and '
          'can be moved up and down. They are in the Excel and text exports '
          'too, in the same place.',
      'The Scope of Work and Estimate Notes are now in the Excel and text '
          'exports of the estimate, as well as on the PDF. Each room tab of '
          'the project workbook carries the scope, notes and custom sections '
          'of that room too.',
      'The accent color chosen for the estimate PDF now colors the title and '
          'header bands of every Excel report too. Light colors get dark text '
          'so the bands stay readable.',
      'Pick from logo, under the accent colors in App Config, opens your logo '
          'so you can click any spot on it to use that color, or choose from '
          'its main colors.',
      'Shipping per item: turn on Shipping on the Equipment card and every '
          'table (equipment, rack hardware, cabling and other items) gets a '
          'shipping-per-unit box, for a display or lectern that ships at its '
          'own price. '
          'It shows as its own line in the totals, on the PDF and in the '
          'exports. Tax shipping decides whether tax is charged on it.',
      'Labor now shows crew hours and total hours on the Cost tab, the PDF, '
          'the Excel and text exports and the project totals.',
      'Search boxes have an X to clear them: the catalog, the pickers for '
          'devices, parts, processors and rates, and the building search.',
      'Catalog search: when a match is hidden by the category, "My entries '
          'only" or retired filter, the list says so and offers Show all '
          'matches.',
      'Narrow windows: the catalog form wraps instead of pushing Education '
          'price off the edge, the Cost tab and every page scroll sideways '
          'with a scrollbar instead of cutting content off, and the tax and '
          'totals boxes rearrange to fit.',
    ],
  ),
  ChangelogEntry(
    version: '0.4.0',
    date: 'September 21, 2026',
    title: 'Desktop and Start menu shortcuts',
    changes: [
      'When you press Update, the "Update to version …?" notice now offers to '
          'add a Desktop shortcut and a Start menu shortcut. Each box only '
          'appears when the app does not have that shortcut yet, and both '
          'start unticked. Nothing is added unless you tick it.',
      'App Config > App Updates has the same thing as buttons under '
          'Shortcuts, so a shortcut can be added at any time without waiting '
          'for an update. Once a shortcut is there the button says so.',
      'Any shortcut that opens this copy of the app counts, whatever it is '
          'called. New ones are named Room Config Builder and go in your own '
          'Desktop and Start menu, so they need no administrator permission. '
          'If a shortcut can\'t be made, the update still goes ahead.',
    ],
  ),
  ChangelogEntry(
    version: '0.3.2',
    date: 'September 18, 2026',
    title: 'Safer saving, and no convert notice for converted rooms',
    changes: [
      'Opening a room that is already in the current format no longer says '
          'it needs converting, or puts a count of 0 on the Convert button. '
          'Notes about the file (a key the default template doesn\'t have, '
          'a module to set by hand, a device count that looks too low) were '
          'being counted as changes.',
      'Those notes can still be read: when a file has notes but nothing to '
          'convert, the Convert button opens them without showing a count.',
      'Saving can no longer leave a room file empty. The file used to be '
          'emptied before the new copy was written, so if the app closed in '
          'that moment the room was left at 0 bytes and would not open. Rooms, '
          'their AV flow, schematic and cost files, projects, campuses, App '
          'Config and the price, labor, vendor and delivery lists are now '
          'written to a new file first and swapped in once it is complete.',
      'A room file that won\'t open now says why instead of doing '
          'nothing. An empty file names the _previous.json backup beside it, '
          'which holds the room as it was before the last save.',
    ],
  ),
  ChangelogEntry(
    version: '0.3.1',
    date: 'September 18, 2026',
    title: 'Estimate PDF logo corner and accent color',
    changes: [
      'The logo on the estimate PDF can print in the top left or top right '
          'corner (App Config > Estimate PDF > Logo corner). With the logo on '
          'the left, the Estimate title and the building and room number move '
          'to the right. Right is still the default.',
      'You can change the estimate PDF\'s accent color (the headings, rules '
          'and total band) in App Config > Estimate PDF. Pick one of the '
          'swatches, any color off the color wheel, or Default for the navy '
          'it has always printed in.',
      'The theme accent and secondary color pickers in App Config have a '
          'color wheel swatch too, for any color that is not on the grid.',
    ],
  ),
  ChangelogEntry(
    version: '0.3.0',
    date: 'September 17, 2026',
    title: 'Estimate notes, the release folder and the laptop plates',
    changes: [
      'A new estimate starts with the standard qualifications in Estimate '
          'Notes: that equipment costs are preliminary and may vary with final '
          'product selection, availability, shipping and tax; what the '
          'miscellaneous materials allowance covers; and that work beyond the '
          'scope described may cost more. Edit or delete them like any other '
          'text. They only go in when the box is empty.',
      'Every page of the estimate PDF is now footed with "Estimate for" and '
          'the building and room number, so a page read on its own says which '
          'room it belongs to. Who prepared it is still printed on the first '
          'page beside the date.',
      'An estimate-only room no longer draws the laptop plates on the AV '
          'flow. Every room template carries a number in input_hdmi and '
          'input_usb whether or not the room has been designed yet, so in a '
          'room being priced those numbers said nothing.',
      'Converting an estimate to a programmed room no longer draws a second '
          'laptop beside one already on the AV flow. A laptop added by hand '
          'out of the catalog is recognized as the room\'s laptop whatever it '
          'was named.',
      'The release folder the app watches for updates can be set in App '
          'Config > App Updates: type or paste a path, or press Browse, then '
          'Save. The line under the box says whether the folder can be seen '
          'from this computer, the choice is remembered and survives an '
          'update, and Use default folder puts it back.',
    ],
  ),
  ChangelogEntry(
    version: '0.2.0',
    date: 'September 17, 2026',
    title: 'Estimates',
    changes: [
      'New rooms can be created as "estimate only". The Wizard, Devices, '
          'System and Raw JSON tabs stay hidden until the room is converted '
          'to a programmed room; the cost estimate, schematic, AV flow and '
          'racks work as normal. Rooms saved as "AV only" open as estimates.',
      'Convert to programmed room, on the Cost tab, brings the hidden tabs '
          'back and can build the control blocks from the drawing.',
      'The building and room number of an estimate are set on the Cost tab.',
      'Scope of Work and Estimate Notes sections on the Cost tab, saved with '
          'the room.',
      'Export the estimate as a PDF, with your logo in the top right corner '
          'and who prepared it.',
      'App Config has an Estimate PDF section for the logo, your name and a '
          'contact line.',
      'Help shows the app version and this list of changes.',
      'Estimate-only rooms start empty: no template devices, and no PC, '
          'document camera or receivers added to the AV flow automatically.',
      'Add from catalog on the Cost tab asks where equipment goes: the AV '
          'flow and room config, the AV flow only, or the estimate only.',
      'The control schematic waits until the room has a processor, and '
          'offers to add one from the catalog.',
      'Crashes are written to the error log with a crash dump, and a session '
          'that did not close normally is noted the next time the app starts.',
    ],
  ),
  ChangelogEntry(
    version: '0.1.10',
    date: 'September 8 - 17, 2026',
    title: 'Updates, timers and the responsibility matrix',
    changes: [
      'The app checks the release folder for a newer version and installs it '
          'when you ask.',
      'Warm-up and cool-down timers in the module editor and on the '
          'schematic, and how long the room takes to come up.',
      'AV flow rules fixed for USB devices and speakers.',
      'Fixed a tab that could hang.',
      'Responsibility matrix drop-downs, zeroing out and numbering.',
      'The Epson BrightLink driver is counted in the module tally.',
    ],
  ),
  ChangelogEntry(
    version: '0.1.9',
    date: 'September 1 - 7, 2026',
    title: 'Module editor, lifecycle charts and deliveries',
    changes: [
      'Module editor, with the file path of each module.',
      'Open Recent menu for rooms, projects and campuses.',
      'Current models on the room and project lifecycle plans.',
      'Lifecycle charts with hover readouts, and strips that fit narrow '
          'windows.',
      'The in-app help book, rewritten in plain language.',
      'Manual editing of surveyed rooms, and a manual room equipment dialog.',
      'Campus information added to the refresh plan files.',
      'Bulk deliveries, saved delivery locations and a default vendor list. '
          'The equipment page shows what has been delivered, and a project '
          'can list where its deliveries go.',
      'Quote requests can go to several vendors at once.',
      'Speaker output routing fixed; timeline overlap fixed.',
      'Screenshot tool works at any window size.',
    ],
  ),
  ChangelogEntry(
    version: '0.1.8',
    date: 'August 25 - 31, 2026',
    title: 'Undo, purchase orders and campuses',
    changes: [
      'Multi-level undo and redo, including pricing.',
      'Purchase order tracking.',
      'Read Excel files, and a sync folder for Excel and Google Sheets.',
      'Campus view, manual edit mode for campus projects, and a base list of '
          'rooms.',
      'Rooms can be added to the cost projection by hand and converted to '
          'real rooms, and to the timeline before they exist.',
      'Screenshot annotation, zoom on image previews, and fit to screen.',
      'Lifecycle target, sorting, export and price editing by double-click.',
      'Cable colors, color picking for responsible parties, and contrast '
          'fixes.',
      'New start screen layout.',
      'Beginner guide, and a PDF version of the guide.',
      'Laptops can be flagged as never controlled.',
      'Chapters in exported PDFs, and error handling through the app.',
    ],
  ),
  ChangelogEntry(
    version: '0.1.7',
    date: 'August 21 - 24, 2026',
    title: 'Projects, room types and the lifecycle rail',
    changes: [
      'Projects: rooms on a job, deadlines, pricing, to-dos, plans and a '
          'project workbook.',
      'Lifecycle rail and spares.',
      'Room types that stamp in a room\'s usual equipment, locations and '
          'cabling.',
      'Animation on the signal flow.',
      'Room history and sign-in data.',
      'Manufacturer search, "never in config", and replacing rack parts.',
      'New app icon, banner and navigation rail, and a new project and room '
          'setup screen.',
      'Opening a project folder can pick a file inside it.',
    ],
  ),
  ChangelogEntry(
    version: '0.1.6',
    date: 'August 17 - 20, 2026',
    title: 'Presets, automatic routing and the schema editors',
    changes: [
      'Room presets, with defaults for modules and devices.',
      'Automatic routing and connection lines on the AV flow, drawn so '
          'overlapping runs pull apart instead of sitting on each other.',
      'Snap to grid, grid lines that do not export, and a blank background '
          'page for drawing floor plans on.',
      'Editors for the UI schema and the signal flow rules.',
      'Clear buttons for the schematic and the AV flow.',
      'The schematic view works with AV LAN and IDF drop-downs.',
      'USB in the AV flow, with the DMP, AV Bridge and document camera '
          'defaulting to the PC.',
      'Device merging by item type, with the model renamed to match and a '
          'banner when a device is swapped.',
      'Presenter mode and the annex in the schema, a relay port, and cable '
          'length spares.',
      'Updated config builder guide.',
    ],
  ),
  ChangelogEntry(
    version: '0.1.5',
    date: 'August 8 - 13, 2026',
    title: 'Pricing, floor plans and racks',
    changes: [
      'Cost estimates with catalog pricing, MSRP and labor rates.',
      'Devices can be left off the cost estimate.',
      'A retired list, and catalog items taken from the diagrams.',
      'Floor plans and cabling, with movable labels and bendable lines.',
      'Rack builder and rack editor.',
      'AV signal flow drawings with curved lines, a color picker, a legend '
          'and a report.',
      'Undo for the drawings.',
      'Correct keys per device type in the configurator.',
      'Module stubs kept identical, and module settings and defaults.',
    ],
  ),
  ChangelogEntry(
    version: '0.1.4',
    date: 'August 1 - 3, 2026',
    title: 'Saving, undo and edits as you type',
    changes: [
      'A Save button, and undo from the backup file.',
      'Edits apply as you type and are written to the file when Save is '
          'pressed.',
      'Per-device mute in the schema.',
      'New room configs include the environment block, and system keys are '
          'pruned or restored when device counts change.',
      'Export writes the JSON as well.',
      'Colors cleared for edited text on headers, and the config dictionary '
          'updated.',
    ],
  ),
  ChangelogEntry(
    version: '0.1.3',
    date: 'July 23 - 31, 2026',
    title: 'Reporting, reboot commands and the encrypted password',
    changes: [
      'The processor password is encrypted, and autofill changed to match.',
      'Reboot commands, and an environment setting for the processor type.',
      'Changes to the report and to how items are written to the config.',
      'SFTP searching is space-agnostic, and the snackbar on open was fixed.',
      'Fixed a timer after a successful upload that could break the app, and '
          'a bug with new timers and an existing environment.',
      'Schema changes for VGA and for new config items; the group is left '
          'off scalers and switchers.',
      'A Python file that checks the documentation against the module files.',
    ],
  ),
  ChangelogEntry(
    version: '0.1.2',
    date: 'July 14 - 17, 2026',
    title: 'Module documents, device info and the schematic',
    changes: [
      'Control schematic view and an exported report, with more schematic '
          'options and the button moved.',
      'Module documentation with a built-in PDF viewer and annotations.',
      'More model detail on the device info fields, and modules and '
          'documents assigned to the configurator builder.',
      'Excel export by column, with GUI fields tied to the touch panel, so '
          'removing one removes the panel entry.',
      'A Deny button on the startup prompt, and a toggle for deleting '
          'without being asked.',
      'New app icon, and changes to how the schematic lines are drawn.',
      'Fixed the screenshot tool and a drop-down that did not load.',
    ],
  ),
  ChangelogEntry(
    version: '0.1.1',
    date: 'July 7 - 13, 2026',
    title: 'Schema-driven configs',
    changes: [
      'The whole app is driven by the UI schema, with key mapping for older '
          'configs, so devices and settings are set from the JSON instead of '
          'anything hard-coded.',
      'The backup is named from the room in the file, and is written after '
          'key mapping so the name matches what the file actually contains.',
      'Model naming and key matching reworked, with more red flags for '
          'possible typos and a count of unneeded legacy keys.',
      'Auris theme, a secondary color, a color picker and a text size '
          'option.',
      'File settings moved into app data, with search, a New file button and '
          'a changed save location.',
      'Connection settings on the menu, and a toggle to set files to their '
          'default values.',
      'Fixed autosave, the building name, and the file paths for modules and '
          'buildings.',
    ],
  ),
  ChangelogEntry(
    version: '0.1.0',
    date: 'May 25 - 27, 2026',
    title: 'First release',
    changes: [
      'Edit a room config with a picker for every field.',
      'Download and upload configs over SFTP.',
      'System settings, light mode and saving.',
      'Module function names and the parser.',
    ],
  ),
];
