# assets/driver_convert

The Convert driver button on the Devices tab (`lib/driver_convert.dart`) runs these with the machine's own Python 3.9 or later. Standard library only.

| file | from |
|---|---|
| `pkp_dump.py`, `pkp2cs.py`, `pkp_build.py`, `pkp_validate.py` | `tools/` in [extron-driver-convert](https://github.com/Relensky/extron-driver-convert), 0.1.0 (commit 4df48ba) |
| `nrbf_write.py` | `experiments/nrbf_writeback/` in the same repo |
| `LICENSE` | the same repo's Apache-2.0 license, which covers the five files above |
| `driver_manual.py` | this app: a .pkp's models, commands and embedded comm sheet PDF, and (with `--module`) a ControlScript module's commands, values and qualifiers for its command sheet, as JSON |

To update, copy the same files from a newer checkout. `pkp_build.py` finds `nrbf_write.py` beside it, so the folder stays flat. Add any new file to `kDriverConvertFiles` in `lib/driver_convert.dart`.
