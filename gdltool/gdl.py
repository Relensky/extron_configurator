"""GUI Designer (.gdl) command-line tool.

  python -m gdltool.gdl decode  in.gdl  folder/     # -> project.json + blobs/*.png
  python -m gdltool.gdl encode  folder/ out.gdl     # folder -> .gdl
  python -m gdltool.gdl summary in.gdl|folder [--json]
  python -m gdltool.gdl preview in.gdl|folder out.html
  python -m gdltool.gdl verify  in.gdl              # byte-exact decode/encode check
"""
import argparse
import base64
import html
import json
import os
import sys

from .model import Project, short
from . import nrbf


def css_color(argb):
    if not argb or not argb.startswith("#"): return None
    v = int(argb[1:], 16)
    a, r, g, b = v >> 24 & 255, v >> 16 & 255, v >> 8 & 255, v & 255
    return f"rgba({r},{g},{b},{a / 255:.3f})"


def cmd_decode(a):
    p = Project.load(a.src)
    p.save_dir(a.dst)
    print(f"decoded {a.src} -> {a.dst}  ({len(p.doc['records'])} records, {len(p.blobs)} blobs)")


def cmd_encode(a):
    p = Project.load(a.src)
    p.save(a.dst, keep_build=a.keep_build)
    Project.load(a.dst)   # re-read to make sure it parses
    print(f"wrote {a.dst}")


def cmd_verify(a):
    p = Project.load(a.src)
    main = p.container.get("ProjectGCP").data()
    out = p.payload()
    ok = out == main
    print(("OK: byte-identical round trip" if ok else "MISMATCH") + f" ({len(main)} bytes)")
    sys.exit(0 if ok else 1)


def cmd_summary(a):
    s = Project.load(a.src).summary()
    if a.json:
        print(json.dumps(s, indent=1, ensure_ascii=False)); return
    print(f"{s['project']}  screen {s['screen'][0]}x{s['screen'][1]}")
    for kind in ("pages", "popups"):
        for pg in s[kind]:
            print(f"\n[{kind[:-1]}] {pg['name']}  {pg['w']}x{pg['h']}")
            for c in pg["controls"]:
                txt = f"  text={c['text']!r}" if "text" in c else ""
                if "popup" in c: txt = f"  -> {c['popup']}"
                print(f"  {c['type']:<16} id={c['id']:<5} {c['name']:<28} "
                      f"@{c['x']},{c['y']} {c['w']}x{c['h']}{txt}")


def render(p, out_html):
    imgdir = os.path.splitext(out_html)[0] + "_files"
    os.makedirs(imgdir, exist_ok=True)
    cache = {}

    def img_url(name):
        if not name: return None
        if name not in cache:
            data = p.image_bytes(name)
            if data is None: cache[name] = None
            else:
                fn = "".join(ch if ch.isalnum() or ch in "-_." else "_" for ch in name) + ".png"
                with open(os.path.join(imgdir, fn), "wb") as f: f.write(data)
                cache[name] = os.path.basename(imgdir) + "/" + fn
        return cache[name]

    def state_style(s):
        st = []
        bg = css_color(p.color(s.get("backgroundFillColorField")))
        if bg: st.append(f"background-color:{bg}")
        for fld in ("backgroundImageField", "buttonImageField"):
            ref = p.get(s.get(fld))
            u = img_url(p.get(ref.get("PBResourceReference+resourceNameField"))) if ref else None
            if u: st.append(f"background-image:url('{u}');background-size:100% 100%")
        fc = css_color(p.color(s.get("textColorField")))
        if fc: st.append(f"color:{fc}")
        font = p.get(s.get("fontField"))
        if font:
            st.append(f"font-family:'{p.get(font['nameField'])}',sans-serif;font-size:{font['pointSizeField'] * 96 / 72:.1f}px")
            sty = p.get(font.get("styleField"))
            if sty and sty.get("boldField"): st.append("font-weight:bold")
        border = p.get(s.get("borderField"))
        bname = p.get(border.get("PBResourceReference+resourceNameField")) if border else ""
        if bname and "Round" in bname: st.append("border-radius:10px")
        if bname:
            bc = css_color(p.color(s.get("borderFillColorField")))
            if bc and not bg: st.append(f"background-color:{bc}")
        return ";".join(st)

    parts = ["<!DOCTYPE html><meta charset=utf-8><title>%s preview</title><style>"
             "body{font-family:sans-serif;background:#222;color:#ddd;margin:20px}"
             ".pg{position:relative;overflow:hidden;background:#000;margin:8px 0 28px;outline:1px solid #555}"
             ".c{position:absolute;box-sizing:border-box;display:flex;align-items:center;justify-content:center;"
             "text-align:center;white-space:pre-wrap;overflow:hidden}"
             ".c:hover{outline:2px solid #f0f}.c[data-t=PBPopupPageReference]{outline:1px dashed #0ff}"
             "h2{font-size:15px;margin:0}</style>" % html.escape(p.get(p.root["nameField"]))]
    for kind, pages in (("Page", p.pages()), ("Popup", p.popups())):
        for pg in pages:
            l, t, w, h = p.geometry(pg)
            pst = p.states(pg)
            parts.append(f"<h2>{kind}: {html.escape(p.name(pg))} ({w}x{h})</h2>"
                         f"<div class=pg style='width:{w}px;height:{h}px;{state_style(pst[0]) if pst else ''}'>")
            for c in p.controls(pg):
                cl, ct, cw, ch = p.geometry(c)
                sts = p.states(c)
                style = state_style(sts[0]) if sts else ""
                txt = (p.texts(c) or [""])[0] or ""
                if short(c["$class"]) == "PBPopupPageReference":
                    txt = "popup ref"
                tip = f"{short(c['$class'])} {p.name(c)} id={p.user_id(c)}"
                parts.append(f"<div class=c data-t={short(c['$class'])} title='{html.escape(tip, True)}' "
                             f"style='left:{cl}px;top:{ct}px;width:{cw}px;height:{ch}px;{style}'>"
                             f"{html.escape(txt)}</div>")
            parts.append("</div>")
    with open(out_html, "w", encoding="utf-8") as f:
        f.write("\n".join(parts))


def cmd_preview(a):
    render(Project.load(a.src), a.dst)
    print(f"wrote {a.dst}")


def main(argv=None):
    try: sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except Exception: pass
    ap = argparse.ArgumentParser(prog="gdl", description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sp = ap.add_subparsers(dest="cmd", required=True)
    for name, fn, args in (("decode", cmd_decode, ["src", "dst"]), ("encode", cmd_encode, ["src", "dst"]),
                           ("verify", cmd_verify, ["src"]), ("summary", cmd_summary, ["src"]),
                           ("preview", cmd_preview, ["src", "dst"])):
        s = sp.add_parser(name)
        for x in args: s.add_argument(x)
        s.set_defaults(fn=fn)
        if name == "encode":
            s.add_argument("--keep-build", action="store_true",
                           help="keep the stale compiled .tgz4 entry (default: drop it; rebuild in GUI Designer)")
        if name == "summary":
            s.add_argument("--json", action="store_true")
    a = ap.parse_args(argv)
    a.fn(a)


if __name__ == "__main__":
    main()
