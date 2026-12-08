"""Read/write the GUI Designer .gdl container.

A .gdl is a ZIP archive whose record signatures start with "KP" instead of "PK".
Entry "ProjectGCP" holds the raw-deflated NRBF project; a built project also
carries a compiled "<name>.tgz4" entry.
"""
import struct
import zlib

LOCAL, CENTRAL, END = b"KP\x03\x04", b"KP\x01\x02", b"KP\x05\x06"


class Entry:
    def __init__(self, name, local_hdr, central_hdr, raw, method, crc, usize):
        self.name = name
        self.local_hdr = local_hdr      # bytes incl. name + extra
        self.central_hdr = central_hdr  # bytes incl. name + extra + comment
        self.raw = raw                  # compressed bytes as stored
        self.method = method
        self.crc = crc
        self.usize = usize

    def data(self):
        if self.method == 0: return self.raw
        if self.method == 8: return zlib.decompress(self.raw, -15)
        raise ValueError(f"unsupported compression method {self.method}")

    def set_data(self, data, level=6):
        c = zlib.compressobj(level, zlib.DEFLATED, -15)
        self.raw = c.compress(data) + c.flush()
        self.method = 8
        self.crc = zlib.crc32(data) & 0xFFFFFFFF
        self.usize = len(data)


class Container:
    def __init__(self, entries, end_tail):
        self.entries = entries
        self.end_tail = end_tail   # EOCD bytes after the fixed fields (comment)

    @classmethod
    def load(cls, data):
        e = data.rfind(END)
        if e < 0: raise ValueError("not a GUI Designer .gdl file (no KP end record)")
        n, cdsize, cdoff, clen = struct.unpack_from("<HIIH", data, e + 10)
        entries, p = [], cdoff
        for _ in range(n):
            if data[p:p + 4] != CENTRAL: raise ValueError("bad central directory")
            method, crc, csize, usize = struct.unpack_from("<HxxxxIII", data, p + 10)
            nl, xl, cl = struct.unpack_from("<HHH", data, p + 28)
            lho, = struct.unpack_from("<I", data, p + 42)
            central = data[p:p + 46 + nl + xl + cl]
            name = data[p + 46:p + 46 + nl].decode("utf-8", "replace")
            lnl, lxl = struct.unpack_from("<HH", data, lho + 26)
            local = data[lho:lho + 30 + lnl + lxl]
            start = lho + 30 + lnl + lxl
            entries.append(Entry(name, local, central, data[start:start + csize], method, crc, usize))
            p += 46 + nl + xl + cl
        return cls(entries, data[e + 20:])   # comment length + comment

    def get(self, name):
        for en in self.entries:
            if en.name == name: return en
        return None

    def save(self):
        out, central = bytearray(), bytearray()
        for en in self.entries:
            off = len(out)
            lh = bytearray(en.local_hdr)
            struct.pack_into("<H", lh, 8, en.method)
            struct.pack_into("<III", lh, 14, en.crc, len(en.raw), en.usize)
            out += lh + en.raw
            ch = bytearray(en.central_hdr)
            struct.pack_into("<H", ch, 10, en.method)
            struct.pack_into("<III", ch, 16, en.crc, len(en.raw), en.usize)
            struct.pack_into("<I", ch, 42, off)
            central += ch
        cdoff = len(out)
        out += central
        n = len(self.entries)
        out += END + struct.pack("<HHHHII", 0, 0, n, n, len(central), cdoff) + self.end_tail
        return bytes(out)
