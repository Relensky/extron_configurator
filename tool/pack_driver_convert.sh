#!/bin/bash
# Packs assets/driver_convert/*.py into assets/driver_convert/packed/*.py.gz,
# the only copies the app bundles (lib/driver_convert.dart unpacks them).
# App Store Connect rejects an iOS upload carrying plain Python text, whatever
# its name ("Code object is not signed at all"). Run after changing a script;
# test/driver_convert_test.dart fails while the packed copies are stale.
set -euo pipefail
cd "$(dirname "$0")/../assets/driver_convert"
rm -f packed/*.gz
for f in *.py; do gzip -9 -n -c "$f" > "packed/$f.gz"; done
ls packed
