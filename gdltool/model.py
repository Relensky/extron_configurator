"""High-level editing API for GUI Designer projects.

    from gdltool.model import Project
    p = Project.load("in.gdl")            # or a folder made by `gdl.py decode`
    page = p.page("Main")
    btn = p.control("Btn_Power", page)
    p.set_text(btn, "Power")
    new = p.clone_control(btn, page, name="Btn_Mute", user_id=8020, left=40, top=300)
    p.save("out.gdl")                      # or p.save_dir("folder")

Controls are plain dicts from the decoded NRBF graph (see nrbf.py). GUI Designer
stores geometry and the user ID several times per control (once per base
class); the helpers here keep every copy in sync.
"""
import copy
import json
import os

from . import nrbf
from .container import Container

PROJECT_ENTRY = "ProjectGCP"
GEOM = ("leftField", "topField", "widthField", "heightField")
GEOM_PREFIXES = ("", "PBControl+", "PBControlBase+", "PBDrawObject+", "PBPage+")
SHARED_CLASSES = ("Extron.GUICPro.PBProject", "Extron.GUICPro.PBPage", "Extron.GUICPro.PBPopupPage")
BLOB_EXT = {b"\x89PNG": ".png", b"\xff\xd8\xff": ".jpg", b"GIF8": ".gif", b"BM": ".bmp"}


def _blob_ext(raw):
    for sig, ext in BLOB_EXT.items():
        if raw.startswith(sig): return ext
    return ".bin"


def short(cls):
    return cls.rsplit(".", 1)[-1] if cls else cls


class Project:
    def __init__(self, doc, blobs, container=None, folder=None):
        self.doc = doc
        self.blobs = blobs          # "blobs/<id>.png" -> bytes (lazy for folders)
        self.container = container
        self.folder = folder
        self.dirty = False
        self.reindex()

    # -- loading / saving --------------------------------------------------
    @classmethod
    def load(cls, path):
        if os.path.isdir(path):
            return cls.load_dir(path)
        with open(path, "rb") as f:
            data = f.read()
        cont = Container.load(data)
        entry = cont.get(PROJECT_ENTRY)
        if entry is None: raise ValueError("no ProjectGCP entry in " + path)
        blobs = {}

        def sink(oid, raw):
            key = f"blobs/{oid}{_blob_ext(raw)}"; blobs[key] = raw; return key
        doc = nrbf.Reader(entry.data(), blob_sink=sink).read()
        return cls(doc, blobs, cont)

    @classmethod
    def load_dir(cls, folder):
        with open(os.path.join(folder, "project.json"), encoding="utf-8") as f:
            doc = json.load(f)
        with open(os.path.join(folder, "container.gdl"), "rb") as f:
            cont = Container.load(f.read())
        return cls(doc, {}, cont, folder)

    def blob(self, key):
        if key not in self.blobs:
            with open(os.path.join(self.folder, key), "rb") as f:
                self.blobs[key] = f.read()
        return self.blobs[key]

    def payload(self):
        return nrbf.Writer(self.doc, blob_source=self.blob).write()

    def to_gdl(self, keep_build=False):
        cont = copy.copy(self.container)
        cont.entries = [copy.copy(e) for e in self.container.entries]
        main = cont.get(PROJECT_ENTRY)
        data = self.payload()
        if data != main.data():
            main.set_data(data)
            if not keep_build:   # the compiled .tgz4 no longer matches; GUI Designer rebuilds it
                cont.entries = [e for e in cont.entries if e.name == PROJECT_ENTRY]
        return cont.save()

    def save(self, path, keep_build=False):
        with open(path, "wb") as f:
            f.write(self.to_gdl(keep_build))

    def save_dir(self, folder):
        os.makedirs(os.path.join(folder, "blobs"), exist_ok=True)
        for key in self._blob_keys():
            with open(os.path.join(folder, key), "wb") as f:
                f.write(self.blob(key))
        with open(os.path.join(folder, "project.json"), "w", encoding="utf-8") as f:
            json.dump(self.doc, f, ensure_ascii=False, indent=1)
        # the container shell (headers, compiled build) is kept as-is for re-encoding
        with open(os.path.join(folder, "container.gdl"), "wb") as f:
            f.write(self.container.save())

    def _blob_keys(self):
        keys = []
        for n in self.nodes.values():
            if isinstance(n, dict) and "$blob" in n: keys.append(n["$blob"])
        return keys

    # -- graph helpers -----------------------------------------------------
    def reindex(self):
        self.nodes = {}
        stack = [self.doc["records"]]
        while stack:
            v = stack.pop()
            if isinstance(v, dict):
                if "$id" in v: self.nodes[v["$id"]] = v
                stack.extend(v.values())
            elif isinstance(v, list):
                stack.extend(v)
        ids = list(self.nodes)
        self._next_pos = max([i for i in ids if i > 0] + [0]) + 1
        self._next_neg = min([i for i in ids if i < 0] + [0]) - 1

    def new_id(self, negative=False):
        if negative:
            i = self._next_neg; self._next_neg -= 1
        else:
            i = self._next_pos; self._next_pos += 1
        return i

    def get(self, v):
        """Follow a {"$ref": n}; return strings as text, everything else as-is."""
        if isinstance(v, dict) and "$ref" in v: v = self.nodes[v["$ref"]]
        if isinstance(v, dict) and "$str" in v: return v["$str"]
        return v

    def list_items(self, lst):
        """Items of a System.Collections.Generic.List (or plain array) node."""
        lst = self.get(lst)
        if lst is None: return []
        if "$array" in lst: return [self.get(x) for x in lst["items"]]
        arr = self.get(lst["_items"])
        return [self.get(x) for x in arr["items"][:lst["_size"]]]

    def _list_insert(self, lst, ref, index=None):
        lst = self.get(lst)
        arr = self.get(lst["_items"])
        items, size = arr["items"], lst["_size"]
        if size >= len(items):
            items.extend([None] * max(4, len(items)))
        if index is None: index = size
        items.insert(index, ref); items.pop(size + 1)
        lst["_size"] = size + 1
        lst["_version"] = lst.get("_version", 0) + 1

    def _list_remove(self, lst, node):
        lst = self.get(lst)
        arr = self.get(lst["_items"])
        items, size = arr["items"], lst["_size"]
        for i in range(size):
            if self.get(items[i]) is node:
                del items[i]; items.insert(size - 1, None)
                lst["_size"] = size - 1
                lst["_version"] = lst.get("_version", 0) + 1
                return True
        return False

    # -- project structure ---------------------------------------------------
    @property
    def root(self):
        return self.doc["records"][0]

    def pages(self):
        return self.list_items(self.root["pagesField"])

    def popups(self):
        return self.list_items(self.root["popupPagesField"])

    def all_pages(self):
        return self.pages() + self.popups()

    def name(self, obj):
        return self.get(obj.get("PBControlBase+nameField"))

    def page(self, name):
        for pg in self.all_pages():
            if self.name(pg) == name: return pg
        raise KeyError(f"no page or popup named {name!r}; have {[self.name(p) for p in self.all_pages()]}")

    def controls(self, page):
        return self.list_items(page.get("controlsField") or page.get("PBPage+controlsField"))

    def control(self, name_or_id, page=None):
        pages = [page] if page is not None else self.all_pages()
        for pg in pages:
            for c in self.controls(pg):
                if self.name(c) == name_or_id or self.user_id(c) == name_or_id:
                    return c
        raise KeyError(f"no control {name_or_id!r}")

    def page_of(self, ctrl):
        for pg in self.all_pages():
            if any(c is ctrl for c in self.controls(pg)): return pg
        return None

    def states(self, ctrl):
        st = self.get(ctrl.get("PBControlBase+statesField"))
        return self.list_items(st["mItems"]) if st else []

    def user_id(self, ctrl):
        return ctrl.get("PBControlBase+userIdField", ctrl.get("userIdField"))

    def geometry(self, ctrl):
        return tuple(ctrl.get(f) for f in GEOM)

    def texts(self, ctrl):
        out = [self.get(s.get("textField")) for s in self.states(ctrl)]
        t = self.get(ctrl.get("PBControl+textField"))
        return out or ([t] if t else [])

    # -- edits ---------------------------------------------------------------
    def _set_all(self, obj, field, value):
        hit = False
        for pre in GEOM_PREFIXES:
            if pre + field in obj:
                obj[pre + field] = value; hit = True
        if not hit: raise KeyError(f"{field} not on {short(obj.get('$class'))}")

    def set_geometry(self, ctrl, left=None, top=None, width=None, height=None):
        for f, v in zip(GEOM, (left, top, width, height)):
            if v is not None: self._set_all(ctrl, f, int(v))

    def move(self, ctrl, dx=0, dy=0):
        l, t, _, _ = self.geometry(ctrl)
        self.set_geometry(ctrl, left=l + dx, top=t + dy)

    def set_user_id(self, ctrl, user_id):
        self._set_all(ctrl, "userIdField", int(user_id))

    def set_name(self, obj, name):
        obj["PBControlBase+nameField"] = {"$id": self.new_id(), "$str": name}

    def set_text(self, ctrl, text, state=None):
        """Set caption text. state=None sets every state; else a state name or index."""
        sts = self.states(ctrl)
        if not sts:
            ctrl["PBControl+textField"] = {"$id": self.new_id(), "$str": text}; return
        for i, s in enumerate(sts):
            if state is None or state == i or self.get(s.get("nameField")) == state:
                s["textField"] = {"$id": self.new_id(), "$str": text}

    def set_comment(self, ctrl, text):
        ctrl["PBControlBase+commentsField"] = {"$id": self.new_id(), "$str": text}

    def next_internal_id(self):
        ids = [n.get("PBControlBase+idField") for n in self.nodes.values()
               if isinstance(n, dict) and isinstance(n.get("PBControlBase+idField"), int)]
        return max(ids + [0]) + 1

    def used_user_ids(self):
        return {self.user_id(c) for pg in self.all_pages() for c in self.controls(pg)}

    def clone_control(self, ctrl, page=None, name=None, user_id=None, left=None, top=None,
                      width=None, height=None):
        """Deep-copy a control (states, colors, fonts) onto `page` (default: its own page)."""
        memo = {}

        def cp(v):
            if isinstance(v, list): return [cp(x) for x in v]
            if not isinstance(v, dict): return v
            if "$ref" in v:
                tgt = self.nodes[v["$ref"]]
                if "$str" in tgt or tgt.get("$class") in SHARED_CLASSES or \
                        "Resource" in (tgt.get("$class") or "") and "Reference" not in tgt.get("$class"):
                    return {"$ref": v["$ref"]}   # immutable strings / shared resources stay shared
                if v["$ref"] not in memo:
                    clone = cp(tgt)
                    self.doc["records"].append(clone)
                return {"$ref": memo[v["$ref"]]}
            out = {}
            if "$id" in v:
                nid = self.new_id(negative=v["$id"] < 0)
                memo[v["$id"]] = nid
                out["$id"] = nid
            for k, x in v.items():
                if k != "$id": out[k] = cp(x)
            return out

        page = page or self.page_of(ctrl)
        new = cp(ctrl)
        self.doc["records"].append(new)
        self.reindex()
        new["PBControlBase+idField"] = self.next_internal_id()
        if name is not None: self.set_name(new, name)
        if user_id is not None:
            if user_id in self.used_user_ids(): raise ValueError(f"user ID {user_id} already in use")
            self.set_user_id(new, user_id)
        self.set_geometry(new, left, top, width, height)
        if "PBControl+zOrderField" in new:
            new["PBControl+zOrderField"] = max([c.get("PBControl+zOrderField", 0)
                                                for c in self.controls(page)] + [0]) + 1
        self._list_insert(page.get("controlsField") or page["PBPage+controlsField"], {"$ref": new["$id"]})
        self.reindex()
        return new

    def delete_control(self, ctrl):
        for pg in self.all_pages():
            if self._list_remove(pg.get("controlsField") or pg["PBPage+controlsField"], ctrl):
                return True
        return False   # orphaned objects are harmless; they just stay in the stream

    def bring_to_front(self, ctrl):
        page = self.page_of(ctrl)
        lst = page.get("controlsField") or page["PBPage+controlsField"]
        self._list_remove(lst, ctrl)
        self._list_insert(lst, {"$ref": ctrl["$id"]})

    # -- colors --------------------------------------------------------------
    def color(self, pbcolor):
        """PBColor -> '#AARRGGBB' or 'transparent'/None."""
        c = self.get(pbcolor)
        if not c: return None
        v = self.get(c["valueField"])
        if v.get("state") == 2: return "#%08X" % (v["value"] & 0xFFFFFFFF)
        if v.get("knownColor") == 27: return "transparent"
        return f"known:{v.get('knownColor')}"

    def set_color(self, owner, field, argb):
        """Set an existing PBColor field, e.g. set_color(state, 'backgroundFillColorField', '#FF0060A0')."""
        c = self.get(owner[field])
        v = self.get(c["valueField"])
        v.update({"name": None, "value": int(argb.lstrip("#"), 16), "knownColor": 0, "state": 2})
        c["paletteIndexField"] = -1

    # -- images ----------------------------------------------------------------
    def resources(self):
        rs = self.get(self.root["resourceSetField"])
        return self.list_items(rs["resourcesField"])

    def image_resource(self, name):
        for r in self.resources():
            if short(r["$class"]) == "PBImageResource" and self.get(r["PBResource+nameField"]) == name:
                return r
        return None

    def image_bytes(self, name):
        r = self.image_resource(name)
        if not r: return None
        bmp = self.get(r["PBResource+dataField"])
        arr = self.get(bmp["Data"])
        return self.blob(arr["$blob"]) if "$blob" in arr else None

    def replace_image(self, name, png_bytes, width, height):
        """Swap the pixels of an existing image resource (keeps every reference to it)."""
        r = self.image_resource(name)
        arr = self.get(self.get(r["PBResource+dataField"])["Data"])
        key = arr.get("$blob") or f"blobs/{arr['$id']}.png"
        arr.pop("base64", None); arr["$blob"] = key
        self.blobs[key] = png_bytes
        r["widthField"], r["heightField"] = width, height
        r["PBResource+sizeField"] = len(png_bytes)

    def set_state_image(self, ctrl, image_name, state=None, kind="buttonImageField"):
        for i, s in enumerate(self.states(ctrl)):
            if state is None or state == i or self.get(s.get("nameField")) == state:
                ref = self.get(s[kind])
                ref["PBResourceReference+resourceNameField"] = {"$id": self.new_id(), "$str": image_name}

    # -- summaries -------------------------------------------------------------
    def describe(self, ctrl):
        l, t, w, h = self.geometry(ctrl)
        d = {"type": short(ctrl["$class"]), "name": self.name(ctrl), "id": self.user_id(ctrl),
             "x": l, "y": t, "w": w, "h": h}
        texts = [x for x in self.texts(ctrl) if x]
        if texts: d["text"] = texts if len(set(texts)) > 1 else texts[0]
        pid = self.get(ctrl.get("popupPageIDField"))
        if isinstance(pid, dict):
            byid = {pp.get("PBControlBase+idField"): self.name(pp) for pp in self.popups()}
            d["popup"] = byid.get(pid.get("popupIDField"), pid.get("popupIDField"))
        sts = self.states(ctrl)
        if len(sts) > 1: d["states"] = [self.get(s.get("nameField")) for s in sts]
        return d

    def summary(self):
        r = self.root
        out = {"project": self.get(r["nameField"]),
               "screen": [self.get(r["screenSizeField"])["width"], self.get(r["screenSizeField"])["height"]],
               "pages": [], "popups": []}
        for kind, pages in (("pages", self.pages()), ("popups", self.popups())):
            for pg in pages:
                l, t, w, h = self.geometry(pg)
                out[kind].append({"name": self.name(pg), "w": w, "h": h,
                                  "controls": [self.describe(c) for c in self.controls(pg)]})
        return out
