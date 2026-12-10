"""A new Global Configurator driver made from an existing one, which is only
read: take out its script to edit, then build a copy that carries the edited
script under its own unused file number, with its models renamed and set to
version 1.0, so it never replaces a driver already installed.

    pkp_newdriver.py extract DONOR [--key KEY] -o OUT.py
    pkp_newdriver.py build DONOR --script PY [--key KEY] [--tag TAG]
                     [--manufacturer NAME] --out-dir DIR [--avoid DIR ...]

The script must be Global Configurator's kind (a BaseDriver class for each
model), not a ControlScript module. Written for the Room Configurator, on
pkp_build.py.
"""
import argparse
import hashlib
import os
import re
import sys

import pkp_build as pb

MODEL_CLASS = "Extron.Configuration.Drivers.DriverModelAsset"
FIRST_NUMBER = 90001  # well above Extron's own driver numbers
NAME = re.compile(r"^([A-Za-z]+)_(\d+)_(\d+)_v\d+(?:_\d+)*$")
TAKEN = re.compile(r"^[A-Za-z]+_\d+_(\d+)_v", re.I)


def models(b):
    """(name id, name, default-name id, version id, script class) per model."""
    for _, v in sorted(b.objects.items()):
        if isinstance(v, dict) and str(v.get("class", "")).endswith(MODEL_CLASS):
            m = v["members"]
            yield (pb.ref_id(m["AssetBase+_name"]),
                   pb.deref(b.objects, m["AssetBase+_name"]),
                   pb.ref_id(m["AssetBase+_defaultName"]),
                   pb.ref_id(m["_ver"]),
                   pb.deref(b.objects, m.get("_scriptClassName")))


def pick_script(b, key):
    keys = [s.key for s in b.scripts()]
    if key:
        if key not in keys:
            raise SystemExit("The driver has no script %s (it has: %s)."
                             % (key, ", ".join(keys) or "none"))
        return key
    if len(keys) != 1:
        raise SystemExit("The driver has %d scripts (%s): say which with --key."
                         % (len(keys), ", ".join(keys) or "none"))
    return keys[0]


def script_problem(source, classes):
    """Why [source] cannot be the driver's script, or None."""
    try:
        compile(source, "script", "exec")
    except SyntaxError as e:
        return "The script does not compile: line %s: %s" % (e.lineno, e.msg)
    if not re.search(r"^\s*from\s+Extron2\.BaseDriver\s+import\s+BaseDriver\b",
                     source, re.M):
        return ("This is not a Global Configurator driver script (it does not "
                "import Extron2.BaseDriver). A ControlScript module cannot go "
                "into a .pkp: start from the original driver's own script.")
    missing = [c for c in classes
               if not re.search(r"^class\s+%s\b" % re.escape(c), source, re.M)]
    if missing:
        return ("The script has no class for: %s. Each model of the driver "
                "runs the class of its name." % ", ".join(missing))
    return None


def taken_numbers(dirs):
    found = set()
    for d in dirs:
        try:
            names = os.listdir(d)
        except OSError:
            continue
        for n in names:
            m = TAKEN.match(n)
            if m:
                found.add(int(m.group(1)))
    return found


def new_name(donor, dirs):
    """prefix_family_number_v1_0_0.pkp, its number unused in [dirs]."""
    m = NAME.match(os.path.splitext(os.path.basename(donor))[0])
    prefix, family = (m.group(1), m.group(2)) if m else ("extr", "31")
    taken = taken_numbers(dirs)
    n = FIRST_NUMBER
    while n in taken:
        n += 1
    return "%s_%s_%d_v1_0_0.pkp" % (prefix.lower(), family, n)


def set_version(b, ver_id, major, minor):
    """System.Version: a class record, then Int32 Major, Minor, Build, Revision."""
    hits = [i for i, ev in enumerate(b.trace)
            if ev.get("object_id") == ver_id
            and ev.get("kind") in ("ClassWithId", "ClassWithMembers",
                                   "ClassWithMembersAndTypes")]
    if len(hits) != 1:
        raise SystemExit("Model version %d: %d records." % (ver_id, len(hits)))
    run = b.trace[hits[0] + 1:hits[0] + 5]
    if any(ev.get("kind") != "Primitive" or ev.get("pt") != 8 for ev in run):
        raise SystemExit("Model version %d is not four numbers." % ver_id)
    run[0]["value"], run[1]["value"] = major, minor
    b._edits.append("version %d: %d.%d" % (ver_id, major, minor))


FILE_CLASS = "Extron.Configuration.Drivers.DriverFileAsset"
MAKER = "DriverDescriptorAsset+_manufacturerName"


def set_manufacturer(b, name):
    """The driver's manufacturer (vendor), as Global Configurator lists it."""
    files = [v for v in b.objects.values()
             if isinstance(v, dict) and v.get("class") == FILE_CLASS]
    if len(files) != 1:
        raise SystemExit("The driver has %d descriptors, not one." % len(files))
    ref = (files[0].get("members") or {}).get(MAKER)
    oid = pb.ref_id(ref)
    if oid is None or oid not in b.strings():
        raise SystemExit("The driver's manufacturer cannot be changed here.")
    return b.replace_string(oid, name)


def sha(p):
    with open(p, "rb") as fh:
        return hashlib.sha256(fh.read()).hexdigest()


def extract(args):
    b = pb.PackageBuilder(args.donor)
    key = pick_script(b, args.key)
    source = next(s.source for s in b.scripts() if s.key == key)
    with open(args.output, "w", encoding="utf-8", newline="") as fh:
        fh.write(source)
    classes = sorted({c for *_, c in models(b) if c})
    print("wrote %s: %s from %s" % (os.path.basename(args.output), key,
                                    os.path.basename(args.donor)))
    if classes:
        print("its classes: %s" % ", ".join(classes))


def build(args):
    tag = (args.tag or "").strip()
    if not tag:
        raise SystemExit("Give the models a tag, so they do not share names "
                         "with the original's.")
    before = sha(args.donor)
    b = pb.PackageBuilder(args.donor)
    key = pick_script(b, args.key)
    old = next(s.source for s in b.scripts() if s.key == key)
    try:
        with open(args.script, encoding="utf-8-sig", newline="") as fh:
            source = fh.read()
    except (OSError, UnicodeDecodeError) as e:
        raise SystemExit("The script could not be read: %s" % e)
    # Line ends as the original's script has them.
    source = source.replace("\r\n", "\n")
    if "\r\n" in old:
        source = source.replace("\n", "\r\n")
    found = list(models(b))
    if not found:
        raise SystemExit("The driver has no models.")
    problem = script_problem(source, sorted({c for *_, c in found if c}))
    if problem:
        raise SystemExit(problem)

    name = new_name(args.donor, [args.out_dir] + (args.avoid or []))
    out = os.path.join(args.out_dir, name)
    if os.path.exists(out):
        raise SystemExit("%s already exists." % name)
    renamed = {}
    for name_id, text, default_id, ver_id, _ in found:
        if name_id not in renamed:
            renamed[name_id] = "%s %s" % (text, tag)
            b.replace_string(name_id, renamed[name_id])
        if default_id != name_id and default_id not in renamed:
            dtext = b.strings().get(default_id)
            if isinstance(dtext, str):
                renamed[default_id] = "%s %s" % (dtext, tag)
                b.replace_string(default_id, renamed[default_id])
        set_version(b, ver_id, 1, 0)
    maker = (args.manufacturer or "").strip()
    if maker:
        set_manufacturer(b, maker)
    b.replace_script(key, source)
    b.write(out)
    print("wrote %s" % name)

    back = pb.PackageBuilder(out)
    if maker:
        f = next(v for v in back.objects.values()
                 if isinstance(v, dict) and v.get("class") == FILE_CLASS)
        got = pb.deref(back.objects, f["members"][MAKER])
        if got != maker:
            raise SystemExit("The manufacturer read back is %r, not %r."
                             % (got, maker))
        print("manufacturer %s" % got)
    for _, text, _, ver_id, _ in models(back):
        v = back.objects[ver_id]["members"]
        print("model %s, version %d.%d" % (text, v["_Major"], v["_Minor"]))
    slot = next(s for s in back.scripts() if s.key == key)
    if slot.source != source:
        raise SystemExit("The script read back is not the one written.")
    digest = back.resource_hashes().get(key)
    if digest is not None and digest[1] != hashlib.sha256(
            source.encode("utf-8")).digest():
        raise SystemExit("The script's stored hash does not match it.")
    print("script %s: %d bytes, hash refreshed" % (key, len(source.encode("utf-8"))))
    if sha(args.donor) != before:
        raise SystemExit("The original driver changed.")


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    ex = sub.add_parser("extract", help="save the driver's script to edit")
    ex.add_argument("donor")
    ex.add_argument("--key", help="which script, when it has more than one")
    ex.add_argument("-o", "--output", required=True)
    bd = sub.add_parser("build", help="a new driver with an edited script")
    bd.add_argument("donor")
    bd.add_argument("--script", required=True, help="the edited script (.py)")
    bd.add_argument("--key", help="which script it replaces")
    bd.add_argument("--tag", default="Custom", help="added to each model name")
    bd.add_argument("--manufacturer",
                    help="the vendor it is listed under (default: the donor's)")
    bd.add_argument("--out-dir", required=True)
    bd.add_argument("--avoid", action="append",
                    help="a folder whose driver numbers are taken")
    args = ap.parse_args()
    try:
        extract(args) if args.cmd == "extract" else build(args)
    except (pb.RoundTripError, pb.TransplantError) as e:
        raise SystemExit(str(e))
    return 0


if __name__ == "__main__":
    sys.exit(main())
