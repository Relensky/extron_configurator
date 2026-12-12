# Room Config Builder: agent API

This guide is for an AI agent or a script that fills in rooms, estimates and
projects through the running Room Config Builder. Every call goes through the
same code a person's typing goes through, so:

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
- A **project** is a building job: a file that lists room config files, plus
  job details, budget, vendors and notes.

Only one room and one project are open at a time, the same as on screen.

## 4. A typical session

1. `status` - see what is open, and whether there is unsaved work.
2. `room.open` with the config's path (or `project.open`, then
   `project.openRoom`).
3. `room.families`, then `room.setDeviceCount` for each family the room
   needs.
4. For each device section: `room.models`, then `room.applyModel`, then
   `room.set` for site values such as `ip_address`, `btn_name`.
5. `room.set` on `SYSTEM_SETUP` for the room's own settings.
6. `estimate.get` to see what the drawing already counts; `catalog.search`
   and `estimate.addLine` for parts that aren't drawn; `estimate.setPrice`
   where a quoted price differs; `estimate.setText` for the scope of work.
7. `room.save`. Then `status` to check nothing is left unsaved.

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
| `room.save` | `path?` | Saves in place (backup first), or Save As to `path`. |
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

### Estimate (bill of materials)

| Command | Arguments | Does |
| --- | --- | --- |
| `estimate.get` | | Every priced line (`equipment`, `hardware`, `cabling`, `other`), totals, and the typed `lines` you can edit. |
| `estimate.addLine` | `list?`, `model?`, `description?`, `manufacturer?`, `partNumber?`, `category?`, `qty?`, `unitPrice?`, `taxable?` | Adds a part that isn't drawn. `list` is `equipment` (default), `hardware`, `cable` or `other`. A catalog `model` is priced from the catalog; without one, give `description` and `unitPrice`. |
| `estimate.updateLine` | `id`, any of the fields above, `spare?` | Changes a typed line. |
| `estimate.removeLine` | `id` | Removes a typed line. |
| `estimate.setPrice` | `key`, `price` | This room's price for any line, by its `key` from `estimate.get`. `null` goes back to the catalog price. |
| `estimate.setText` | `scopeOfWork?`, `notes?`, `title?`, `subtitle?` | The estimate's words. |

Devices drawn on the AV Flow can't be removed from the estimate here; take
them off the drawing in the app.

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
| `project.set` | `name?`, `building?`, `projectNumber?`, `stakeholder?`, `notes?`, `currency?` | Job details. |
| `project.addRoom` | `path`, `label?` | Adds a room config to the job. |
| `project.updateRoom` | `id`, `label?`, `notes?`, `included?` | Changes a room on the job. |
| `project.removeRoom` | `id` | Takes a room off the job. Its file is kept. |
| `project.openRoom` | `id`, `discardUnsaved?` | Opens one of the job's rooms into the editor. |
| `project.undo` / `project.redo` | | The project's Undo and Redo. |

## 6. Rules for agents

- **Never pass `discardUnsaved: true` unless the person told you to throw
  their work away.** Save first, or ask.
- **Save only when the person asked for the work to be saved.** Unsaved
  changes are on screen and on Undo; the person can review them first.
- A person may be using the app while you work. Their edits and yours share
  one Undo history.
- Don't write the catalog, the schema or the flow rules; this API can't, on
  purpose.
- Check results: read back with `room.get`, `estimate.get` or `project.get`
  after a batch of changes.
