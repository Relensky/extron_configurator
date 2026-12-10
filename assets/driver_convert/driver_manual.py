#!/usr/bin/env python3
"""driver_manual.py - what an Extron .pkp holds, as JSON, for the Room Config
Builder's driver conversion.

    python driver_manual.py DRIVER.pkp [-o OUT.json] [--pdf OUT.pdf]
                            [--module MODULE.py ...]

Reads the package with pkp_dump.py (from extron-driver-convert, shipped beside
this file): models, connection types, embedded scripts, and each command with
its parameters and their states or ranges. --pdf also writes the comm sheet
PDF the package carries, when it carries one ("commSheet" names it).
--module adds, under "modules", what a ControlScript module offers: its Set
and status commands with their values and qualifiers, and its connection
classes, for a command sheet laid out like Extron's.
Standard library only.
"""

import argparse
import ast
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import pkp_dump as pd  # noqa: E402

COMMAND = "Extron.Configuration.Drivers.DriverCommandAsset"
MODEL = "Extron.Configuration.Drivers.DriverModelAsset"
FILE = "Extron.Configuration.Drivers.DriverFileAsset"
ENUM_PARAM = "Extron.Configuration.Core.Assets.Automation.EnumParamAsset"
DECIMAL_PARAM = "Extron.Configuration.Core.Assets.Automation.DecimalParamAsset"
STRING_PARAM = "Extron.Configuration.Core.Assets.Automation.StringParamAsset"
ENUM_STATE = "Extron.Configuration.Core.Assets.Automation.EnumStateAsset"
RESOURCE = "Extron.Configuration.Core.Assets.Resource.StreamResourceAsset"
PROTOCOL_PREFIX = "Extron.Configuration.Core.Assets.Protocols."

# DriverAttributeEnum bits (extron_enums.py in extron-driver-convert).
RUNTIME_VISIBLE = 0x02
EMULATED_STATUS = 0x10
LIVE_STATUS = 0x20


class Graph(object):
    def __init__(self, path):
        parser = pd.PkpParser(pd.load_bytes(path))
        parser.parse()
        self.objects = parser.objects

    def get(self, ref):
        if isinstance(ref, dict) and "$ref" in ref:
            ref = self.objects.get(ref["$ref"])
        # A boxed primitive (a nullable Decimal's value, say).
        if isinstance(ref, dict) and ref.get("$type") == "MemberPrimitiveTyped":
            return ref.get("value")
        return ref

    @staticmethod
    def cls(v):
        if isinstance(v, dict) and v.get("class"):
            return v["class"].split(",")[0]
        return None

    def member(self, v, *names):
        """The first of [names] that v has, dereferenced."""
        members = v.get("members", {}) if isinstance(v, dict) else {}
        for n in names:
            if n in members:
                return self.get(members[n])
        return None

    def text(self, v, *names):
        s = self.member(v, *names)
        return s.strip() if isinstance(s, str) else ""

    def number(self, v, name):
        """A Decimal or numeric member as a string, or ''."""
        x = self.member(v, name)
        if isinstance(x, bool) or x is None or isinstance(x, dict):
            return ""
        if isinstance(x, float):
            return "%g" % x
        return str(x).strip()

    def flags(self, v, name):
        x = self.member(v, name)
        if isinstance(x, dict):
            x = self.member(x, "value__")
        return x if isinstance(x, int) else 0

    def version(self, v, name):
        x = self.member(v, name)
        if not isinstance(x, dict):
            return ""
        parts = [self.member(x, "_" + p) for p in ("Major", "Minor", "Build", "Revision")]
        return ".".join(str(p) for p in parts if isinstance(p, int) and p >= 0)

    def children(self, v):
        """The assets in v's child collection, in order."""
        for name in ("_internalChildCollection",
                     "CommandAssetBase+_internalChildCollection",
                     "ParamAssetBase+_internalChildCollection",
                     "AssetBase`1+_internalChildCollection",
                     "ParamAssetBase`1+_internalChildCollection",
                     "AssetBase+_internalChildCollection"):
            coll = self.member(v, name)
            if not isinstance(coll, dict):
                continue
            lst = self.member(coll, "Collection`1+items")
            if not isinstance(lst, dict):
                continue
            arr = self.member(lst, "_items")
            size = self.member(lst, "_size")
            if not isinstance(arr, dict) or not isinstance(size, int):
                continue
            return [self.get(x) for x in arr.get("items", [])[:size]
                    if isinstance(self.get(x), dict)]
        return []


def param_of(g, p):
    c = Graph.cls(p)
    out = {
        "name": g.text(p, "AssetBase+_name", "ParamAssetBase+_internalName"),
        "description": g.text(p, "ParamAssetBase+_description"),
    }
    if c == ENUM_PARAM:
        out["kind"] = "enum"
        out["states"] = [g.text(s, "AssetBase+_name")
                         for s in g.children(p) if Graph.cls(s) == ENUM_STATE]
    elif c == DECIMAL_PARAM:
        out["kind"] = "decimal"
        out["min"] = g.number(p, "_min")
        out["max"] = g.number(p, "_max")
        out["step"] = g.number(p, "_interval")
        out["suffix"] = g.text(p, "_suffix")
    elif c == STRING_PARAM:
        out["kind"] = "string"
    else:
        out["kind"] = (c or "").split(".")[-1]
    return out


def describe(path, pdf_out=None, modules=()):
    g = Graph(path)
    commands = {}
    models = []
    transports = set()
    scripts = []
    driver = {}
    comm_sheet = None
    ethernet = {}
    for v in g.objects.values():
        c = Graph.cls(v)
        if c == COMMAND:
            script = g.text(v, "CommandAssetBase+_scriptName")
            if not script or script in commands:
                continue
            attrs = g.flags(v, "CommandAssetBase+_attributes")
            commands[script] = {
                "name": g.text(v, "AssetBase+_name") or script,
                "script": script,
                "description": g.text(v, "CommandAssetBase+_description"),
                "group": g.text(v, "CommandAssetBase+_groupName"),
                "runtime": bool(attrs & RUNTIME_VISIBLE),
                "status": bool(attrs & (LIVE_STATUS | EMULATED_STATUS)),
                "params": [param_of(g, p) for p in g.children(v)],
            }
        elif c == MODEL:
            name = g.text(v, "AssetBase+_name")
            if name and name not in models:
                models.append(name)
        elif c and c.startswith(PROTOCOL_PREFIX):
            name = c[len(PROTOCOL_PREFIX):]
            transports.add(name.replace("ProtocolAsset", "").replace("Asset", ""))
            port = g.member(v, "_port")
            if (name == "EthernetProtocolAsset" and not ethernet
                    and isinstance(port, int) and not isinstance(port, bool)
                    and port > 0):
                ethernet = {"port": port, "protocol": ETHERNET_PROTOCOL.get(
                    g.flags(v, "_compatibility"), "")}
        elif c == FILE and not driver:
            driver = {
                "name": g.text(v, "AssetBase+_name"),
                "manufacturer": g.text(v, "DriverDescriptorAsset+_manufacturerName"),
                "deviceType": g.text(v, "DriverDescriptorAsset+_deviceTypeName"),
                "version": g.version(v, "DriverDescriptorAsset+_fileVersion"),
            }
        elif c == RESOURCE:
            key = g.text(v, "ResourceAssetBase+_key")
            content = g.member(v, "ResourceAssetBase+_content")
            if not isinstance(content, dict) or "items" not in content:
                continue
            if key.lower().endswith(".py"):
                scripts.append(key)
            elif key.lower().endswith(".pdf") and comm_sheet is None:
                data = bytes(content["items"])
                if data[:5] != b"%PDF-":
                    continue
                comm_sheet = key
                if pdf_out:
                    with open(pdf_out, "wb") as fh:
                        fh.write(data)
    out = {
        "file": os.path.basename(path),
        "driver": driver,
        "models": models,
        "transports": sorted(transports),
        "scripts": sorted(scripts),
        "commSheet": comm_sheet,
        "commands": sorted(commands.values(), key=lambda c: c["name"].lower()),
    }
    if modules:
        out["modules"] = [module_sheet(m, commands, models, ethernet)
                          for m in modules]
    return out


# ProtocolCompatibilityFlags (pkp2cs.py's ETHERNET_COMPATIBILITY_PROTOCOL).
ETHERNET_PROTOCOL = {16: "TCP", 32: "UDP", 64: "HTTP", 512: "SSH"}

SAMPLE_IP = "'192.168.254.254'"


def _strings(node):
    """A list or tuple of string constants, else None."""
    if isinstance(node, (ast.List, ast.Tuple)) and node.elts and all(
            isinstance(e, ast.Constant) and isinstance(e.value, str)
            for e in node.elts):
        return [e.value for e in node.elts]
    return None


def _number(node):
    """A numeric constant (signed) as text, else None."""
    sign = ""
    if isinstance(node, ast.UnaryOp) and isinstance(node.op, (ast.USub, ast.UAdd)):
        sign = "-" if isinstance(node.op, ast.USub) else ""
        node = node.operand
    if (isinstance(node, ast.Constant) and isinstance(node.value, (int, float))
            and not isinstance(node.value, bool)):
        return sign + ("%g" % node.value)
    return None


def _self_value(func, attr):
    """What the first `self.<attr> = ...` in func assigns."""
    for n in ast.walk(func):
        if isinstance(n, ast.Assign):
            for t in n.targets:
                if (isinstance(t, ast.Attribute) and t.attr == attr
                        and isinstance(t.value, ast.Name) and t.value.id == "self"):
                    return n.value
    return None


def _index(node):
    """The index of a subscript, on any Python 3."""
    s = node.slice
    return s.value if type(s).__name__ == "Index" else s


def _qualifier_key(node):
    """'Input' for qualifier['Input'], else None."""
    if (isinstance(node, ast.Subscript) and isinstance(node.value, ast.Name)
            and node.value.id == "qualifier"):
        key = _index(node)
        if isinstance(key, ast.Constant) and isinstance(key.value, str):
            return key.value
    return None


def _unwrap(node):
    """x for int(x), float(x) or str(x)."""
    while (isinstance(node, ast.Call) and isinstance(node.func, ast.Name)
           and node.func.id in ("int", "float", "str") and len(node.args) == 1):
        node = node.args[0]
    return node


def _whole(text):
    try:
        f = float(text)
    except (TypeError, ValueError):
        return None
    return int(f) if f == int(f) else None


def _from_method(func):
    """What a Set or Update method checks: its value states, its value range
    and each qualifier key's allowed values."""
    held = {}   # local name -> the qualifier key it holds
    tables = {}  # local name -> the string keys of the dict it holds
    for n in ast.walk(func):
        if not (isinstance(n, ast.Assign) and len(n.targets) == 1):
            continue
        t, v = n.targets[0], n.value
        if isinstance(t, ast.Name):
            pairs = [(t, v)]
        elif (isinstance(t, ast.Tuple) and isinstance(v, ast.Tuple)
              and len(t.elts) == len(v.elts)):
            pairs = list(zip(t.elts, v.elts))
        else:
            pairs = []
        for name, value in pairs:
            if not isinstance(name, ast.Name):
                continue
            key = _qualifier_key(_unwrap(value))
            if key:
                held[name.id] = key
            elif isinstance(value, ast.Dict):
                keys = [k.value for k in value.keys
                        if isinstance(k, ast.Constant) and isinstance(k.value, str)]
                if keys:
                    tables[name.id] = keys

    def subject(node):
        """'value', the qualifier key node stands for, or None."""
        node = _unwrap(node)
        if isinstance(node, ast.Name):
            return "value" if node.id == "value" else held.get(node.id)
        return _qualifier_key(node)

    found = {"states": [], "range": None, "keys": {}}

    def note(who, allowed):
        if who == "value":
            if not found["states"]:
                found["states"] = allowed
        elif who and who not in found["keys"]:
            found["keys"][who] = allowed

    # ast.walk goes outward in, so the first check found is the outermost.
    for n in ast.walk(func):
        if (isinstance(n, ast.Subscript) and isinstance(n.value, ast.Name)
                and n.value.id in tables):
            note(subject(_index(n)), tables[n.value.id])
        elif isinstance(n, ast.Compare) and len(n.ops) == 1                 and isinstance(n.ops[0], ast.In):
            right = n.comparators[0]
            allowed = _strings(right) or (
                tables.get(right.id) if isinstance(right, ast.Name) else None)
            if allowed:
                note(subject(n.left), allowed)
        elif isinstance(n, ast.Compare) and len(n.ops) == 2                 and all(isinstance(o, (ast.Lt, ast.LtE)) for o in n.ops):
            middle = n.comparators[0]
            who = subject(middle)
            low, high = _number(n.left), _number(n.comparators[1])
            if who is None or low is None or high is None:
                continue
            counted = who != "value" or _unwrap(middle) is not middle
            first, last = _whole(low), _whole(high)
            if counted and first is not None and last is not None:
                first += isinstance(n.ops[0], ast.Lt)
                last -= isinstance(n.ops[1], ast.Lt)
                if 0 <= last - first < 1000:
                    note(who, [str(i) for i in range(first, last + 1)])
            elif who == "value" and found["range"] is None:
                found["range"] = (low, high)
    return found["states"], found["range"], found["keys"]


def _param_named(cmd, name):
    for p in (cmd or {}).get("params", []):
        if p.get("name", "").lower() == name.lower():
            return p
    return None


def _example(cls_name, init, model, ethernet):
    """How Extron's sheets show making one: InterfaceName = ModuleName.X(...)."""
    args = init.args.args[1:]
    first_default = len(args) - len(init.args.defaults)
    port = ethernet.get("port")
    protocol = ethernet.get("protocol")
    parts = []
    for i, a in enumerate(args):
        name = a.arg
        if name == "Model":
            if model:
                parts.append("Model=%r" % model)
            continue
        if name == "Credentials":
            parts.append("Credentials=('Username', 'Password')")
            continue
        if i >= first_default:
            continue
        if name == "Host":
            parts.append("ProcessorName")
        elif name == "Port":
            parts.append("'COM1'")
        elif name in ("Hostname", "IPAddress", "Address"):
            parts.append(SAMPLE_IP)
        elif name == "IPPort":
            if "SerialOverEthernet" in cls_name:
                parts.append("2001")
            elif "SSH" in cls_name:
                parts.append(str(port if protocol == "SSH" else 22023))
            elif "HTTP" in cls_name:
                parts.append(str(port if protocol == "HTTP" else 80))
            else:
                parts.append(str(port if port and protocol != "SSH" else 23))
        else:
            parts.append(name)
    return "InterfaceName = ModuleName.%s(%s)" % (cls_name, ", ".join(parts))


def module_sheet(py_path, pkp_commands, pkp_models, ethernet):
    """A ControlScript module's commands, with values and qualifiers from
    the .pkp where it has them and from the module's own checks where not."""
    sheet = {"file": os.path.basename(py_path), "models": [], "classes": [],
             "commands": []}
    try:
        with open(py_path, encoding="utf-8", errors="replace") as fh:
            tree = ast.parse(fh.read())
    except (OSError, SyntaxError, ValueError) as e:
        sheet["error"] = str(e)
        return sheet
    device, init = None, None
    for node in tree.body:
        if isinstance(node, ast.ClassDef):
            for f in node.body:
                if (isinstance(f, ast.FunctionDef) and f.name == "__init__"
                        and _self_value(f, "Commands") is not None):
                    device, init = node, f
                    break
        if device:
            break
    if device is None:
        return sheet

    declared = {}  # command -> qualifier keys, in the module's order
    table = _self_value(init, "Commands")
    if isinstance(table, ast.Dict):
        for k, v in zip(table.keys, table.values):
            if not (isinstance(k, ast.Constant) and isinstance(k.value, str)):
                continue
            keys = []
            if isinstance(v, ast.Dict):
                for kk, vv in zip(v.keys, v.values):
                    if isinstance(kk, ast.Constant) and kk.value == "Parameters":
                        keys = _strings(vv) or []
            declared[k.value] = keys
    table = _self_value(init, "Models")
    if isinstance(table, ast.Dict):
        sheet["models"] = [k.value for k in table.keys
                           if isinstance(k, ast.Constant) and isinstance(k.value, str)]
    if not sheet["models"]:
        sheet["models"] = list(pkp_models)
    model = sheet["models"][0] if sheet["models"] else ""

    methods = {f.name: f for f in device.body if isinstance(f, ast.FunctionDef)}

    def named(prefix):
        return {n[len(prefix):] for n in methods
                if n.startswith(prefix) and len(n) > len(prefix)}

    sets, updates = named("Set"), named("Update")
    known = set(declared) | set(pkp_commands)
    names = set(declared) | {n for n in sets | updates if n in known}
    for name in sorted(names, key=str.lower):
        pkp = pkp_commands.get(name)
        keys = declared.get(name)
        if keys is None:
            keys = [p["name"] for p in (pkp or {}).get("params", [])
                    if p.get("name", "").lower() != "value"]
        states, low_high, allowed = [], None, {}
        for prefix in ("Set", "Update"):
            if prefix + name in methods:
                s, r, a = _from_method(methods[prefix + name])
                states = states or s
                low_high = low_high or r
                for k, v in a.items():
                    allowed.setdefault(k, v)
        value = _param_named(pkp, "Value")
        if value is None and states:
            value = {"name": "Value", "kind": "enum", "states": states}
        elif value is None and low_high:
            value = {"name": "Value", "kind": "decimal", "min": low_high[0],
                     "max": low_high[1]}
        elif value is None and name == "ConnectionStatus":
            value = {"name": "Value", "kind": "enum",
                     "states": ["Connected", "Disconnected"]}
        qualifiers = []
        for key in keys:
            p = _param_named(pkp, key)
            if p is not None:
                qualifiers.append(dict(p, name=key))
            elif key in allowed:
                qualifiers.append({"name": key, "kind": "enum", "states": allowed[key]})
            else:
                qualifiers.append({"name": key, "kind": "", "states": []})
        has_set = name in sets
        sheet["commands"].append({
            "name": name,
            "set": has_set,
            "update": name in updates,
            "status": name in updates or (name in declared and not has_set),
            "value": value,
            "qualifiers": qualifiers,
        })

    for node in tree.body:
        if not isinstance(node, ast.ClassDef) or node is device:
            continue
        bases = [b.id for b in node.bases if isinstance(b, ast.Name)]
        init_of = next((f for f in node.body if isinstance(f, ast.FunctionDef)
                        and f.name == "__init__"), None)
        if device.name in bases and init_of is not None:
            sheet["classes"].append({
                "name": node.name,
                "example": _example(node.name, init_of, model, ethernet),
            })
    return sheet


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("input", help="the .pkp to read")
    ap.add_argument("-o", "--output", help="write the JSON here (default stdout)")
    ap.add_argument("--pdf", help="write the embedded comm sheet PDF here")
    ap.add_argument("--module", action="append", default=[],
                    help="a ControlScript module to list the commands of")
    args = ap.parse_args()
    text = json.dumps(describe(args.input, args.pdf, args.module), indent=1,
                      ensure_ascii=False)
    if args.output:
        with open(args.output, "w", encoding="utf-8") as fh:
            fh.write(text)
    else:
        sys.stdout.write(text + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
