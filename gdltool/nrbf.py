"""Lossless reader/writer for .NET Remoting Binary Format (MS-NRBF) streams.

Written from the public MS-NRBF specification. The decoded form is plain JSON:

  {"header": {...}, "classes": {...}, "libraries": {...}, "records": [...]}

Objects:   {"$id": 5, "$class": "Ns.Type", "field": value, ...}
Strings:   {"$id": 7, "$str": "text"}   (or a bare JSON string for a new string)
Refs:      {"$ref": 7}
Arrays:    {"$id": 9, "$array": "object"|"string"|"primitive"|"binary", "items": [...], ...}
Byte arrays can be stored outside the JSON as {"$id": 9, "$array": "primitive",
"type": "Byte", "$blob": "blobs/9.png"}.
Boxed primitives in object-typed slots: {"$prim": "Int32", "value": 3}.

The writer rebuilds class metadata and library records itself (first use writes
the full definition, later uses refer to it), which is what BinaryFormatter does,
so new objects only need "$class" and their fields.
"""
import base64
import struct

PRIM = {1: "Boolean", 2: "Byte", 3: "Char", 5: "Decimal", 6: "Double", 7: "Int16",
        8: "Int32", 9: "Int64", 10: "SByte", 11: "Single", 12: "TimeSpan",
        13: "DateTime", 14: "UInt16", 15: "UInt32", 16: "UInt64", 17: "Null", 18: "String"}
PRIM_CODE = {v: k for k, v in PRIM.items()}
FMT = {"Boolean": "?", "Byte": "B", "Double": "d", "Int16": "h", "Int32": "i", "Int64": "q",
       "SByte": "b", "Single": "f", "TimeSpan": "q", "DateTime": "Q", "UInt16": "H",
       "UInt32": "I", "UInt64": "Q"}
BTYPE = {0: "Primitive", 1: "String", 2: "Object", 3: "SystemClass", 4: "Class",
         5: "ObjectArray", 6: "StringArray", 7: "PrimitiveArray"}
BTYPE_CODE = {v: k for k, v in BTYPE.items()}
KIND = {2: "SystemClassWithMembers", 3: "ClassWithMembers",
        4: "SystemClassWithMembersAndTypes", 5: "ClassWithMembersAndTypes"}
KIND_CODE = {v: k for k, v in KIND.items()}


class Reader:
    def __init__(self, data, blob_sink=None, blob_min=256):
        self.b = memoryview(data)
        self.p = 0
        self.meta = {}        # objectId -> class key
        self.classes = {}     # class key -> schema
        self.libraries = {}   # libId -> name
        self.blob_sink = blob_sink
        self.blob_min = blob_min

    # -- primitives --------------------------------------------------------
    def u8(self):
        v = self.b[self.p]; self.p += 1; return v

    def unpack(self, fmt):
        v = struct.unpack_from("<" + fmt, self.b, self.p)
        self.p += struct.calcsize("<" + fmt)
        return v[0] if len(v) == 1 else v

    def lps(self):
        n, shift = 0, 0
        while True:
            c = self.u8(); n |= (c & 0x7F) << shift; shift += 7
            if not c & 0x80: break
        s = bytes(self.b[self.p:self.p + n]).decode("utf-8"); self.p += n
        return s

    def prim(self, t):
        if t in FMT:
            return self.unpack(FMT[t])
        if t in ("String", "Decimal"):
            return self.lps()
        if t == "Char":
            c = self.b[self.p]
            n = 1 if c < 0x80 else 2 if c < 0xE0 else 3 if c < 0xF0 else 4
            s = bytes(self.b[self.p:self.p + n]).decode("utf-8"); self.p += n
            return s
        if t == "Null":
            return None
        raise ValueError("unknown primitive " + t)

    # -- records -----------------------------------------------------------
    def class_info(self):
        oid = self.unpack("i"); name = self.lps(); n = self.unpack("i")
        return oid, name, [self.lps() for _ in range(n)]

    def member_types(self, n):
        bts = [BTYPE[self.u8()] for _ in range(n)]
        out = []
        for bt in bts:
            if bt in ("Primitive", "PrimitiveArray"):
                out.append([bt, PRIM[self.u8()]])
            elif bt == "SystemClass":
                out.append([bt, self.lps()])
            elif bt == "Class":
                out.append([bt, [self.lps(), self.unpack("i")]])
            else:
                out.append([bt, None])
        return out

    def define(self, kind, oid, name, members, types, lib):
        key = name if lib is None else f"{name}"
        if key in self.classes and self.classes[key]["lib"] != lib:
            key = f"{name}@{lib}"
        sch = {"kind": kind, "lib": lib, "members": [[m] + (t or []) for m, t in
                                                      zip(members, types or [None] * len(members))]}
        if key in self.classes and self.classes[key] != sch:
            key = f"{name}#{oid}"
        self.classes.setdefault(key, sch)
        self.meta[oid] = key
        return key

    def record(self):
        """Read one record; BinaryLibrary records are absorbed. Returns
        (value, null_count). null_count>0 for null records."""
        while True:
            rt = self.u8()
            if rt == 12:
                lid = self.unpack("i"); self.libraries[lid] = self.lps(); continue
            break
        if rt == 10: return None, 1
        if rt == 13: return None, self.u8()
        if rt == 14: return None, self.unpack("i")
        if rt == 9: return {"$ref": self.unpack("i")}, 0
        if rt == 6:
            oid = self.unpack("i"); return {"$id": oid, "$str": self.lps()}, 0
        if rt == 8:
            t = PRIM[self.u8()]; return {"$prim": t, "value": self.prim(t)}, 0
        if rt in (2, 3, 4, 5):
            oid, name, members = self.class_info()
            types = self.member_types(len(members)) if rt in (4, 5) else None
            lib = self.unpack("i") if rt in (3, 5) else None
            key = self.define(KIND[rt], oid, name, members, types, lib)
            return self.object_body(oid, key), 0
        if rt == 1:
            oid, mid = self.unpack("ii")
            return self.object_body(oid, self.meta[mid]), 0
        if rt == 15:
            oid, n = self.unpack("ii"); t = PRIM[self.u8()]
            return self.prim_array(oid, n, t), 0
        if rt in (16, 17):
            oid, n = self.unpack("ii")
            return {"$id": oid, "$array": "object" if rt == 16 else "string",
                    "items": self.items(n)}, 0
        if rt == 7:
            oid = self.unpack("i"); at = self.u8(); rank = self.unpack("i")
            lengths = [self.unpack("i") for _ in range(rank)]
            lower = [self.unpack("i") for _ in range(rank)] if at in (3, 4, 5) else None
            [[bt, info]] = self.member_types(1)
            total = 1
            for l in lengths: total *= l
            d = {"$id": oid, "$array": "binary", "arrayType": at, "lengths": lengths,
                 "elemType": bt, "elemInfo": info}
            if lower is not None: d["lowerBounds"] = lower
            d["items"] = ([self.prim(info) for _ in range(total)] if bt == "Primitive"
                          else self.items(total))
            return d, 0
        raise ValueError(f"unsupported record type {rt} at {self.p - 1}")

    def items(self, n):
        out = []
        while len(out) < n:
            v, nulls = self.record()
            out.extend([None] * nulls if nulls else [v])
        return out

    def prim_array(self, oid, n, t):
        d = {"$id": oid, "$array": "primitive", "type": t}
        if t == "Byte":
            raw = bytes(self.b[self.p:self.p + n]); self.p += n
            if self.blob_sink and n >= self.blob_min:
                d["$blob"] = self.blob_sink(oid, raw)
            else:
                d["base64"] = base64.b64encode(raw).decode()
        elif t in FMT:
            f = "<%d%s" % (n, FMT[t]); d["items"] = list(struct.unpack_from(f, self.b, self.p))
            self.p += struct.calcsize(f)
        else:
            d["items"] = [self.prim(t) for _ in range(n)]
        return d

    def object_body(self, oid, key):
        sch = self.classes[key]
        obj = {"$id": oid, "$class": key}
        for m in sch["members"]:
            name = m[0]
            if name in obj: raise ValueError(f"duplicate member {name} in {key}")
            if len(m) > 1 and m[1] == "Primitive":
                obj[name] = self.prim(m[2])
            else:
                v, nulls = self.record()
                if nulls > 1: raise ValueError("multi-null in member slot")
                obj[name] = v
        return obj

    def read(self):
        if self.u8() != 0: raise ValueError("not an NRBF stream")
        root, hid, major, minor = self.unpack("iiii")
        records = []
        while True:
            save = self.p
            while self.b[self.p] == 12:  # library before MessageEnd
                self.u8(); lid = self.unpack("i"); self.libraries[lid] = self.lps()
            if self.b[self.p] == 11:
                self.p += 1; break
            self.p = save
            v, nulls = self.record()
            if nulls: raise ValueError("null at top level")
            records.append(v)
        return {"header": {"rootId": root, "headerId": hid, "major": major, "minor": minor},
                "libraries": {str(k): v for k, v in self.libraries.items()},
                "classes": self.classes, "records": records, "trailing": len(self.b) - self.p}


class Writer:
    def __init__(self, doc, blob_source=None):
        self.doc = doc
        self.out = bytearray()
        self.classes = doc["classes"]
        self.libraries = {int(k): v for k, v in doc["libraries"].items()}
        self.lib_written = set()
        self.class_written = {}   # key -> objectId holding metadata
        self.blob_source = blob_source
        ids = []
        self._collect_ids(doc["records"], ids)
        self.next_id = max([i for i in ids if isinstance(i, int)] + [0]) + 1

    def _collect_ids(self, v, acc):
        if isinstance(v, dict):
            if "$id" in v: acc.append(v["$id"])
            for x in v.values(): self._collect_ids(x, acc)
        elif isinstance(v, list):
            for x in v: self._collect_ids(x, acc)

    def new_id(self):
        i = self.next_id; self.next_id += 1; return i

    def w(self, fmt, *v): self.out += struct.pack("<" + fmt, *v)

    def lps(self, s):
        b = s.encode("utf-8"); n = len(b)
        while True:
            c = n & 0x7F; n >>= 7
            self.out.append(c | 0x80 if n else c)
            if not n: break
        self.out += b

    def prim(self, t, v):
        if t in FMT: self.w(FMT[t], v)
        elif t in ("String", "Decimal"): self.lps(v)
        elif t == "Char": self.out += v.encode("utf-8")
        elif t == "Null": pass
        else: raise ValueError(t)

    def ensure_lib(self, lid):
        if lid is not None and lid not in self.lib_written:
            self.lib_written.add(lid)
            self.out.append(12); self.w("i", lid); self.lps(self.libraries[lid])

    def member_types(self, types):
        for t in types: self.out.append(BTYPE_CODE[t[0]])
        for t in types:
            bt = t[0]
            if bt in ("Primitive", "PrimitiveArray"): self.out.append(PRIM_CODE[t[1]])
            elif bt == "SystemClass": self.lps(t[1])
            elif bt == "Class":
                self.lps(t[1][0]); self.w("i", t[1][1])

    def record(self, v, typ=None):
        if v is None:
            self.out.append(10); return
        if isinstance(v, str):
            v = {"$id": self.new_id(), "$str": v}
        if not isinstance(v, dict):
            raise ValueError(f"cannot write {v!r} in a non-primitive slot")
        if "$ref" in v:
            self.out.append(9); self.w("i", v["$ref"]); return
        if "$str" in v:
            self.out.append(6); self.w("i", v["$id"]); self.lps(v["$str"]); return
        if "$prim" in v:
            self.out.append(8); self.out.append(PRIM_CODE[v["$prim"]]); self.prim(v["$prim"], v["value"]); return
        if "$class" in v:
            return self.obj(v)
        if "$array" in v:
            return self.array(v)
        raise ValueError(f"unknown value {list(v)[:4]}")

    def obj(self, v):
        key = v["$class"]; sch = self.classes[key]
        oid = v.get("$id")
        if oid is None: oid = v["$id"] = self.new_id()
        name = key.split("@")[0].split("#")[0]
        members = sch["members"]
        if key in self.class_written:
            self.out.append(1); self.w("ii", oid, self.class_written[key])
        else:
            kind = KIND_CODE[sch["kind"]]
            self.ensure_lib(sch["lib"])
            for m in members:
                if len(m) > 1 and m[1] == "Class": self.ensure_lib(m[2][1])
            self.out.append(kind); self.w("i", oid); self.lps(name); self.w("i", len(members))
            for m in members: self.lps(m[0])
            if kind in (4, 5): self.member_types([m[1:] for m in members])
            if kind in (3, 5): self.w("i", sch["lib"])
            self.class_written[key] = oid
        for m in members:
            val = v.get(m[0])
            if len(m) > 1 and m[1] == "Primitive":
                self.prim(m[2], val)
            else:
                self.record(val)

    def items(self, items):
        i, n = 0, len(items)
        while i < n:
            if items[i] is None:
                j = i
                while j < n and items[j] is None: j += 1
                c = j - i
                if c == 1: self.out.append(10)
                elif c < 256: self.out.append(13); self.out.append(c)
                else: self.out.append(14); self.w("i", c)
                i = j
            else:
                self.record(items[i]); i += 1

    def array(self, v):
        oid = v.get("$id")
        if oid is None: oid = v["$id"] = self.new_id()
        kind = v["$array"]
        if kind == "primitive":
            t = v["type"]
            if t == "Byte":
                raw = (self.blob_source(v["$blob"]) if "$blob" in v
                       else base64.b64decode(v.get("base64", "")))
                self.out.append(15); self.w("ii", oid, len(raw)); self.out.append(2); self.out += raw
            else:
                it = v["items"]
                self.out.append(15); self.w("ii", oid, len(it)); self.out.append(PRIM_CODE[t])
                for x in it: self.prim(t, x)
        elif kind in ("object", "string"):
            self.out.append(16 if kind == "object" else 17); self.w("ii", oid, len(v["items"]))
            self.items(v["items"])
        elif kind == "binary":
            if v["elemType"] == "Class": self.ensure_lib(v["elemInfo"][1])
            self.out.append(7); self.w("i", oid); self.out.append(v["arrayType"])
            self.w("i", len(v["lengths"]))
            for l in v["lengths"]: self.w("i", l)
            for l in v.get("lowerBounds") or []: self.w("i", l)
            bt, info = v["elemType"], v["elemInfo"]
            self.member_types([[bt, info]])
            if bt == "Primitive":
                for x in v["items"]: self.prim(info, x)
            else:
                self.items(v["items"])
        else:
            raise ValueError(kind)

    def write(self):
        h = self.doc["header"]
        self.out.append(0); self.w("iiii", h["rootId"], h["headerId"], h["major"], h["minor"])
        for r in self.doc["records"]:
            self.record(r)
        self.out.append(11)
        return bytes(self.out)
