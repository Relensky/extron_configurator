# Room Config Builder: agent API

This guide is for an AI agent or a script that makes and fills in rooms,
estimates and projects through the running Room Config Builder. Every call
goes through the same code a person's typing goes through, so:

- every tab (Wizard, Devices, AV Flow, Cost, Project) shows the change at once;
- each change is on Undo, and the person can take it back;
- unsaved changes are tracked, and nothing reaches a file until you save;
- a save backs up the old file first, the same as the Save button.

## 1. Turn it on and connect

1. In the app, open **App Config** and switch on **Allow agents to use this
   app**. It listens on `http://127.0.0.1:47821` (the port can be changed
   there). Only this PC can connect.
2. Read the connection file the app writes when the API starts. It is
   `agent_api.json` in the app's settings folder
   (`%APPDATA%\RoomConfigBuilder\agent_api.json` on Windows):

   ```json
   {
     "url": "http://127.0.0.1:47821",
     "port": 47821,
     "token": "9f3c...",
     "pid": 12345,
     "version": "0.5.306+318",
     "docs": "http://127.0.0.1:47821/api/docs"
   }
   ```

   The token is new each time the app or the API starts. Read it again
   after a `401`.
3. Send `Authorization: Bearer <token>` on every request. Don't send an
   `Origin` header; requests with one are refused (it stops web pages from
   calling the API).

If the file is missing, the API is off or the app isn't running. Ask the
person to start the app and turn the API on; don't try to start it yourself.

## 2. Routes

| Method | Path | What it does |
| --- | --- | --- |
| GET | `/api/health` | `{"ok": true}` when the app is up. No token needed. |
| GET | `/api` | Every command, with its arguments and whether it writes. |
| GET | `/api/docs` | This guide. |
| GET | `/api/status` | The same as the `status` command. |
| POST | `/api/call` | One command: `{"command": "...", "args": {...}}`. |
| POST | `/api/batch` | Several: `{"calls": [{"command": ..., "args": ...}], "stopOnError": true}`. |

Every answer is JSON. Success is `{"ok": true, "result": ...}`. A refusal is
`{"ok": false, "error": "what to do instead"}`, with status 400 for a bad
argument, 404 for an unknown command or file, 409 for the wrong state (no
room open, unsaved work), 401 for a bad token. Read the error; it says what
to do next.

Calls run one at a time, in the order they arrive. A batch stops at its first
refusal unless `"stopOnError": false`.

### Example (PowerShell)

```powershell
$c = Get-Content "$env:APPDATA\RoomConfigBuilder\agent_api.json" | ConvertFrom-Json
$h = @{ Authorization = "Bearer $($c.token)" }
$body = @{ command = 'room.set'; args = @{ section = 'SYSTEM_SETUP'; values = @{ gui_full_room_name = 'BSS 110' } } } | ConvertTo-Json -Depth 10
Invoke-RestMethod -Method Post -Uri "$($c.url)/api/call" -Headers $h -ContentType 'application/json' -Body $body
```

### Example (curl)

```sh
curl -s -X POST http://127.0.0.1:47821/api/call \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"command":"estimate.addLine","args":{"model":"DTP CrossPoint 84 4K","qty":1}}'
```

## 3. How the program's data fits together

- A **room** is one `config.json` file: the settings the Extron processor
  reads. It has a `SYSTEM_SETUP` section (room name, building, device counts
  such as `dev_projectors`) and one numbered section per device
  (`PROJECTORDEVICE_1`, `CAMERADEVICE_2`, ...). Values are mostly strings,
  even numbers, because the processor reads them that way. Keep the type a
  key already has.
- Beside the config the room keeps its drawings and its **estimate** (the
  bill of materials). Devices drawn on the AV Flow are counted onto the
  estimate on their own. Parts that aren't drawn (mounts, spare cable, a box
  of blanks) are **typed lines** you add.
- The **catalog** is the shared equipment list with prices. It is read-only
  through this API.
- The **AV Flow** is the room's drawing: one box per device, with ports, and
  cables between ports. A box with a model is priced on the estimate. A box
  a device family claims (a projector, a camera) also has a config section,
  and takes that section's id and name.
- A **room type** (preset) is a starting room: its usual devices, locations,
  jack numbering and cable runs.
- A **project** is a building job: a file that lists room config files, plus
  job details, budget, vendors, buying packages, spares, to-dos, schedule
  and notes. Each of those lists is a **collection** (section 5).

Only one room and one project are open at a time, the same as on screen.

## 4. A typical session

### Make a room and put it on a job

1. `status` - see what is open, and whether there is unsaved work.
2. `project.open` (or `project.new`).
3. `room.presets`, then `room.new` with a `preset`, the `building` and
   `room` number, a `folder` to save it in and `addToProject: true`.
4. `room.devices` to see what the room type drew; `room.addDevices` for more
   catalog devices; `room.addCable` to wire them; `room.removeDevice` for
   what the room doesn't have.
5. Fill in the config (next list), then `room.save`.

### Fill in a room

1. `room.open` with the config's path (or `project.openRoom`).
2. `room.families`, then `room.setDeviceCount` for each family the room
   needs.
3. For each device section: `room.models`, then `room.applyModel`, then
   `room.set` for site values such as `ip_address`, `btn_name`.
4. `room.set` on `SYSTEM_SETUP` for the room's own settings.
5. `room.drawFromConfig` so the drawing, and so the estimate, has the
   devices the config now names.
6. `estimate.get` to see what the drawing counts; `catalog.search` and
   `estimate.addLine` for parts that aren't drawn; `estimate.setPrice`
   where a quoted price differs; `estimate.setText` for the scope of work.
7. `room.save`. Then `status` to check nothing is left unsaved.

### Edit a project

1. `project.get` for the whole job, or `project.collections` then
   `project.list` for one of its lists.
2. `project.set` for job details, dates and the budget; `project.add`,
   `project.update` and `project.remove` for list items; the `package.*`
   commands for quotes and awards.
3. `project.estimate` to check the totals, then `project.save`.

Fill in only what you were given or can look up. Leave a value blank rather
than guess an IP address, serial port or password.

## 5. Commands

`GET /api` is the full, current list with every argument. In short:

### General

| Command | Arguments | Does |
| --- | --- | --- |
| `status` | | What is open, its file, and any unsaved work. |

### Room configuration

| Command | Arguments | Does |
| --- | --- | --- |
| `room.open` | `path`, `discardUnsaved?` | Opens a config with its drawings and estimate. |
| `room.save` | `path?` | Saves in place (backup first), or Save As to `path` (refused if a file is there). |
| `room.close` | `discardUnsaved?` | Closes the room. |
| `room.get` | `section?` | The whole config, or one section. |
| `room.sections` | | Each section with its family, model and module. |
| `room.families` | | Device families: key, label, prefix, current count, max. |
| `room.setDeviceCount` | `family`, `count` | The Wizard's count. **Rebuilds that family's sections from defaults**, so set counts before filling devices in. |
| `room.set` | `section`, `property` + `value`, or `values` | Sets keys in a section. Not for `model`. |
| `room.removeKey` | `section`, `property` | Removes a key. |
| `room.models` | `section` | The models offered for a device section. |
| `room.applyModel` | `section`, `model` | Sets model and module and writes the module's defaults over the section. |
| `room.replace` | `config` | Replaces the whole config, as the raw JSON editor does. Must have `SYSTEM_SETUP`. |
| `room.undo` / `room.redo` | | The room's Undo and Redo. |

### Making rooms

| Command | Arguments | Does |
| --- | --- | --- |
| `room.presets` | | The room types, with how many devices, jacks and runs each brings. |
| `room.new` | `preset?`, `mode?`, `building?`, `room?`, `path?` or `folder?`, `addToProject?`, `label?`, `discardUnsaved?` | Makes a room as New Room does: the template, the room number, then the room type's drawing and control blocks. `mode` is `programmed` (default) or `estimate`. With `path` (a new file) or `folder` (its own folder under it, named the way the app names rooms) it is saved; `addToProject` puts it on the open project. Unsaved until then. |
| `room.setIdentity` | `building?`, `room?` | The building and room number, and the full room name made from them. |
| `room.setMode` | `mode` | `programmed` builds control blocks for what an estimate room has drawn; `estimate` hides the control side again. |

### Drawing (AV Flow)

| Command | Arguments | Does |
| --- | --- | --- |
| `room.devices` | `ports?`, `id?` | The boxes on the drawing (id, label, model, location) and the room's locations. `id` gives one box with its ports. |
| `room.addDevices` | `devices` (`[{model, qty?, label?}]`), or `model`, `qty?`, `label?` | Draws catalog devices, as the device picker does: priced on the estimate, with control blocks for the ones a family claims. Returns the boxes as drawn; a box given a block takes the block's id and name. |
| `room.updateDevice` | `id`, `label?`, `location?`, `note?` | Renames a box, moves it to a location (id or name, `""` for none), or sets its note. |
| `room.removeDevice` | `id`, `keepOnEstimate?` | Takes a box and its cables off the drawing, and off the estimate unless `keepOnEstimate`. A config device keeps its section; change the count for that. |
| `room.cables` | | The cables: id, label, ends and signal. |
| `room.addCable` | `from`, `fromPort`, `to`, `toPort`, `signal?`, `label?` | Draws a cable between two ports (ids from `room.devices`). |
| `room.removeCable` | `id` | Takes a cable off. |
| `room.drawFromConfig` | `all?` | Draws the config's devices and the cabling the config states, as the AV Flow tab does. `all` also puts back boxes taken off by hand. |

### Estimate (bill of materials)

| Command | Arguments | Does |
| --- | --- | --- |
| `estimate.get` | | Every priced line (`equipment`, `hardware`, `cabling`, `other`), totals, and the typed `lines` you can edit. |
| `estimate.addLine` | `list?`, `model?`, `description?`, `manufacturer?`, `partNumber?`, `category?`, `qty?`, `unitPrice?`, `taxable?` | Adds a part that isn't drawn. `list` is `equipment` (default), `hardware`, `cable` or `other`. A catalog `model` is priced from the catalog; without one, give `description` and `unitPrice`. |
| `estimate.updateLine` | `id`, any of the fields above, `spare?` | Changes a typed line. |
| `estimate.removeLine` | `id` | Removes a typed line. |
| `estimate.setPrice` | `key`, `price` | This room's price for any line, by its `key` from `estimate.get`. `null` goes back to the catalog price. |
| `estimate.setText` | `scopeOfWork?`, `notes?`, `title?`, `subtitle?` | The estimate's words. |
| `estimate.setLine` | `key`, `qty?`, `name?`, `optional?`, `furnishedBy?`, `laborCrew?` | Any line, by its `key`: how many to buy, its name, an optional upgrade, who furnishes it instead of this job (`""` for others, `null` to buy it again), the crew it is charged to. |
| `estimate.setTax` | `percent?`, `label?` | The room's own tax rate; `percent: null` goes back to the project's. |
| `estimate.addFee` | `name`, `percent`, `taxable?` | A percentage fee, such as freight. |
| `estimate.updateFee` | `id`, `name?`, `percent?`, `taxable?` | Changes a fee (ids under `fees` in `estimate.get`). |
| `estimate.removeFee` | `id` | Takes a fee off. |
| `estimate.setShipping` | `show?`, `taxable?`, `key?` + `each?` | Shows shipping, taxes it, or sets shipping per unit on one line. |

A drawn device comes off the estimate by coming off the drawing:
`room.removeDevice`.

### Catalog (read-only)

| Command | Arguments | Does |
| --- | --- | --- |
| `catalog.search` | `query`, `limit?` | Matching parts, priced at this PC's tier. |
| `catalog.get` | `model` | One entry, whole. |

### Quotes

Vendor quotes on the open project's packages (the Quotes tab). `rfq` is a
package id or name, `vendor` a vendor id or name.

| Command | Arguments | Does |
| --- | --- | --- |
| `quote.list` | | Every package and each vendor's answer: price, file, whether it has been read and adds up. |
| `quote.scan` | `file`, `ai?`, `format?` | Reads a quote PDF into lines and totals and stores nothing; no project needed. `format` `csv`, `tsv` or `text` also returns it in that form. |
| `quote.add` | `file`, `rfq?`, `vendor?`, `ai?` | Adds a quote PDF to the project in one step. Without `rfq` it goes on the package the quote matches best; without `vendor` the vendor is guessed from the file name and letterhead. A vendor name not on the job is added, and a vendor not on the package is invited. Returns where it went and its check. |
| `quote.read` | `rfq`, `vendor`, `file?`, `ai?` | Reads the quote PDF line by line and stores it on the bid. Without `file` it reads the PDF already attached; a new `file` also records the quote. Text reading needs no AI; `ai: true` sends the PDF to Azure OpenAI, for scans or quotes the text reader can't make add up. Returns the reading and its check. |
| `quote.check` | `rfq`, `vendor` | The read quote against its package: `parts` (needed, quoted, unit prices against the estimate, how each was matched), `extras`, `likeForLike`, `missingAtEstimate`, `clean`, and `issues` as sentences. |
| `quote.compare` | `rfq` | The priced bids best first. Read quotes rank like for like (the package's quantities at their prices, left-out parts at the estimate, plus freight and fees); typed ones on their total. |
| `quote.match` | `rfq`, `vendor`, `line`, `part` | Ties line `line` (from 0) to package part `part` (a key from `quote.check`). `"-"` means not on the job, `""` goes back to automatic matching. |

A reading adds up (`balances`) when its lines total the quote's own subtotal;
one that doesn't was probably not read whole.

### Project

| Command | Arguments | Does |
| --- | --- | --- |
| `project.get` | | The project as its file holds it, with room ids. |
| `project.new` | `name?`, `building?`, `discardUnsaved?` | Starts a project. It has no file until saved with a `path`. |
| `project.open` | `path`, `discardUnsaved?` | Opens a project file. |
| `project.save` | `path?` | Saves (backup first); `path` is needed the first time. |
| `project.close` | `discardUnsaved?` | Closes the project. |
| `project.set` | `name?`, `building?`, `projectNumber?`, `stakeholder?`, `notes?`, `currency?`, `buildDate?`, `deadline?`, `taxPercent?`, `budget?`, `budgetLocked?`, `spareCoverTarget?`, `includeLaborCharges?`, `includeOptional?`, `noSpares?` | Job details, dates (YYYY-MM-DD; `null` clears), tax rate (`null` back to the app default), budget and job-wide switches. A locked budget is refused unless `budgetLocked: false` comes with it. |
| `project.addRoom` | `path`, `label?` | Adds a room config to the job. |
| `project.updateRoom` | `id`, `label?`, `notes?`, `included?` | Changes a room on the job. |
| `project.removeRoom` | `id` | Takes a room off the job. Its file is kept. |
| `project.moveRoom` | `id`, `delta` | Moves a room up (`-1`) or down (`1`) the list the quote reads in. |
| `project.openRoom` | `id`, `discardUnsaved?` | Opens one of the job's rooms into the editor. |
| `project.parts` | `query?` | The master parts list: every part across the rooms, with the `key` the spares, package and schedule commands take, its package, lead time and need-by date. |
| `project.estimate` | | The job's totals: each room, each package, and the grand total against the budget. |
| `project.setPart` | `part`, `leadDays?`, `needBy?`, `track?`, `package?` | One part's lead time, the date it is wanted by, its delivery track, or the package it is bought in (`""` back to the package rules). |
| `project.patch` | `fields` | Last resort, for a field no other command covers: sets top-level keys of the project file as `project.get` shows them. One Undo step. The log, `rooms` and the id counters are refused; a key that doesn't come through as given is refused and nothing changes. |
| `project.undo` / `project.redo` | | The project's Undo and Redo. |

### Project lists (collections)

Most of a job is lists. One set of commands works on all of them, each
change going through the step the Project tab uses:

| Command | Arguments | Does |
| --- | --- | --- |
| `project.collections` | | The lists, what each holds, and the fields `add` and `update` take. |
| `project.list` | `collection` | Every item in one list, as the project file holds it. |
| `project.add` | `collection`, `fields` | Adds an item; returns its `id` and the item. |
| `project.update` | `collection`, `id`, `fields` | Changes an item. Fields left out are kept. |
| `project.remove` | `collection`, `id` | Takes an item off. |

The collections:

| Collection | Holds | Notes |
| --- | --- | --- |
| `rooms` | The room config files on the job. | Add takes `path` and `label`. Update takes `label`, `notes`, `included`, `priority`, `funding`, `department` and `targetPrice` (refused if it takes the targets over the budget). |
| `manualRooms` | Line items on the refresh plan: rooms with no config file. | Funding fields as for rooms. |
| `vendors` | The companies the job buys from. | |
| `packages` | The buying packages put out to quote. | Bids and the award go through `package.*`. |
| `budgetLines` | What is planned, committed or spent against the budget. | |
| `spares` | Spares the job buys, for a room or the building. | Add takes `partKey` (from `project.parts`); update takes `qty` and `note`. |
| `todos` | The job's list of things to do. | `state` is `open`, `blocked` or `done`. |
| `tracks` | The phases the job delivers in. | |
| `purchaseOrders` | Purchase orders raised on the job. | |
| `deliveries` | What has arrived, one row per lot. | |
| `responsibility` | Who furnishes, installs and does each piece of scope. | |
| `procurement` | The AV procurement log for the contractor. | |
| `installWindows` | When each room can be worked on. | `start` and `end` are minutes after midnight. No update: remove and add. |
| `plans` | The building's drawings, as files. | |

`update` (and the fields `add` sets after making an item) checks every field
came through as given. A misspelled field, or a value in the wrong form, is
refused and nothing changes; `project.list` shows the fields as stored.
Dates are `YYYY-MM-DD`.

### Buying

`rfq` is a package id or name, `vendor` a vendor id or name.

| Command | Arguments | Does |
| --- | --- | --- |
| `package.invite` | `rfq`, `vendor` | Invites a vendor to quote. |
| `package.uninvite` | `rfq`, `vendor` | Takes a vendor off. Refused once they have won it. |
| `package.markSent` | `rfq`, `vendor?`, `sentOn?` | Records that the request went out, to one vendor or all of them. |
| `package.setBid` | `rfq`, `vendor`, `quotedOn?`, `amount?`, `reference?`, `file?`, `expectedOn?`, `notes?` | Records a quote by hand. For a quote PDF use `quote.add`. |
| `package.decline` | `rfq`, `vendor`, `declined?` | The vendor declined to quote (or, `false`, didn't). |
| `package.award` | `rfq`, `vendor`, `poNumber`, `awardedOn?`, `expectedOn?`, `amount?`, `file?` | Awards the package on a PO, as Award does: the PO is recorded and the package's parts marked ordered on it. |
| `package.clearAward` | `rfq` | Takes the award back. The PO stays. |
| `package.moveParts` | `parts` (list of keys), `to` | Pins parts to a package, or `""` back to the package rules. |

### Build and upload

These touch the template's dist folder and a real processor. Call them only
when the person asked for a build or an upload in this conversation.

| Command | Arguments | Does |
| --- | --- | --- |
| `room.build` | `rooms` (`["THMA130"]`, or one string), `prune?` (default `true`), `skipCheck?` (default `false`) | Runs the ControlScript template's `local_build.py` for those template rooms, as Build for Deployment does: `--prune-modules` (or `--all-modules` with `prune: false`), and `--skip-check` when asked. The template is the one Build for Deployment remembers, else the open room's. Built rooms are copied to the distribution folder when one is set. Returns, per room: `status` (`ready`, `unchecked`, `notSafe` or `failed`), `drivers` ("Drivers pruned: N kept (...)" or "All drivers"), the built config's `BUILD` section, `missingModules` (named in the config but not shipped; should never happen), `readyAt`, and `logTail` (that room's part of the output). Refused (409) when one of the rooms is open with unsaved changes. |
| `room.upload` | `room`, `extraFile?` | Uploads the open room to its processor, as Upload to Processor does. `room` is the processors.json `roomName`, such as `"THMA 130"`; the address and the saved processor password come from the app. `/config.json` goes up with the `BUILD` section of the room's last build (`<template>/dist/<Room>/upload_to_root/config.json`), or the config's own when there is no build. `extraFile` left out sends the build's WhereUsed sheet too, if there is one; a path sends that file; `""` sends config.json alone. Returns `build.source` (`dist`, `config` or `none`), the `BUILD` sent and the status lines. |

`room.upload` is refused with 409 when no room is open, the room has unsaved
changes (it sends what is saved; call `room.save` first) or no processor
password is saved; and with 400 for a room not in processors.json, a room
whose `gve_bldg` and `gve_room` are not that processor's room, a missing
`extraFile`, or any `ip`, `host` or `password` argument. A failed transfer
is 502. No answer ever holds the processor's address or password.

**The BUILD section.** `local_build.py` writes it into the built copy only:
`device_modules_pruned` (true when only the room's drivers shipped),
`device_modules` (the driver names shipped, without `modules.device.`),
`built_at` and `built_by`. When the drivers were pruned the touch panel's
config editor refuses to change a device's model or module, or the `dev_`
counts. Don't write it with `room.set`; build the room again instead.

## 6. Rules for agents

- **Build or upload only when the person asked for it.** `room.upload`
  changes what a live room runs; `room.build` replaces the room's dist
  folder. Asked to prepare a room, stop at `room.save` and tell the person
  it is ready to build or upload.

- **Never pass `discardUnsaved: true` unless the person told you to throw
  their work away.** Save first, or ask.
- **Save only when the person asked for the work to be saved.** Unsaved
  changes are on screen and on Undo; the person can review them first.
- A person may be using the app while you work. Their edits and yours share
  one Undo history.
- Don't write the catalog, the schema or the flow rules; this API can't, on
  purpose.
- Don't unlock a locked budget, award a package or remove anything from a
  job unless the person asked for that.
- Use `project.patch` only when no other command does the job; the others
  log what changed in words a person can read.
- A new room's file goes where the person said. `room.new` and Save As
  refuse to write over a file that is already there.
- Check results: read back with `room.get`, `estimate.get` or `project.get`
  after a batch of changes.
