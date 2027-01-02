"""Render the Room Config Builder hard hat and gear at launcher resolution."""

import math
from pathlib import Path

from PIL import Image, ImageDraw


def build():
    scale = 4
    size = 1024 * scale
    art = Image.new("RGBA", (size, size))
    draw = ImageDraw.Draw(art)
    blue = "#125895"
    navy = "#092542"
    amber = "#FFAC22"
    clear = (0, 0, 0, 0)

    def box(coords):
        return tuple(round(n * scale) for n in coords)

    def rounded(coords, radius, color):
        draw.rounded_rectangle(box(coords), radius=radius * scale, fill=color)

    def shade(top, bottom, start, end):
        """Tint the current silhouette without filling transparent cutouts."""
        strip = Image.new("RGB", (1, (bottom - top) * scale))
        strip.putdata([
            tuple(round(a + (b - a) * y / (strip.height - 1))
                  for a, b in zip(start, end))
            for y in range(strip.height)
        ])
        bounds = box((0, top, 1024, bottom))
        alpha = art.crop(bounds).getchannel("A")
        art.paste(strip.resize(alpha.size), bounds, alpha)

    # Offset the teeth to keep the cut below the brim between teeth.
    def polar(angle, radius):
        a = math.radians(angle)
        return box((512 + radius * math.cos(a), 552 + radius * math.sin(a)))

    points = []
    for angle in range(15, 360, 30):
        for delta, radius in [(-15, 372), (-9, 372), (-6, 454),
                              (6, 454), (9, 372)]:
            points.append(polar(angle + delta, radius))
    draw.polygon(points, fill=blue)
    shade(490, 1024, (12, 67, 126), (31, 156, 222))

    # An opaque face keeps the signal path visible on dark taskbars.
    draw.ellipse(box((239, 281, 785, 827)), fill="white")
    draw.rectangle(box((0, 0, 1024, 498)), fill=clear)
    # Keep the eyes level and the smile thick enough for the 16px icon.
    draw.arc(box((333, 490, 691, 758)), 10, 170, fill=navy, width=54 * scale)
    for x in (360, 664):
        draw.ellipse(box((x - 51, 585, x + 51, 687)), fill=navy)

    draw.pieslice(box((118, 72, 906, 772)), 180, 360, fill=amber)
    for side in (-1, 1):
        channel = [(512 + side * x, y) for x, y in
                   [(93, 38), (184, 38), (130, 319), (96, 319)]]
        draw.polygon([box(p) for p in channel], fill=clear)
        x = 512 + side * 113
        rounded((x - 17, 302, x + 17, 336), 17, clear)
    rounded((419, 26, 605, 124), 42, amber)
    shade(24, 424, (255, 199, 65), (240, 124, 8))

    # The dark lip separates the brim from the face at small sizes.
    rounded((58, 420, 966, 531), 50, navy)
    rounded((44, 398, 980, 495), 48, amber)
    shade(398, 495, (255, 189, 46), (255, 154, 11))
    icon = art.resize((1024, 1024), Image.Resampling.LANCZOS)
    finish_icon(icon)
    return icon


def finish_icon(icon):
    """Apply the two-tone gear inlay, soft smile and engraved brim."""
    for bounds, color in [((236, 278, 788, 830), "#079C99"),
                          ((191, 232, 833, 876), "#27BCB3")]:
        mask = Image.new("L", icon.size)
        pen = ImageDraw.Draw(mask)
        pen.pieslice((-8, 34, 1032, 1074), 30, 60, 255)
        pen.ellipse(bounds, 0)
        layer = Image.new("RGBA", icon.size, color)
        layer.putalpha(icon.getchannel("A"))
        icon.paste(layer, (0, 0), mask)

    # Rasterize the smile separately to preserve the small rounded endpoints.
    face = Image.new("RGB", (1024, 640), "white")
    pen = ImageDraw.Draw(face)
    pen.arc((172, -52, 852, 412), 4, 176, fill="#355674", width=72)
    for x in (208, 816):
        pen.ellipse((x - 78, 112, x + 78, 268), fill="#355674")
    face = face.resize((512, 320), Image.Resampling.LANCZOS)
    for bounds in [(295, 563, 729, 706), (355, 700, 669, 777)]:
        lft, top, right, bottom = bounds
        icon.paste(face.crop((lft - 256, top - 540, right - 256, bottom - 540)), bounds)

    pen = ImageDraw.Draw(icon)
    for side in (-1, 1):
        points = [(512 + side * x, y) for x, y in [(105, 419), (138, 445), (105, 471)]]
        pen.line(points, "#924719", 17, joint="curve")
        for x, y in points:
            pen.ellipse((x-8, y-8, x+8, y+8), "#924719")
    for j in range(7):
        x = 443 + 23 * j
        height = 30 if j % 2 == 0 else 15
        pen.rectangle((x-5, 494-height, x+5, 494), "#C46B12")

    # Warm the shell from gold on the left to burnt orange on the right.
    pixels = icon.load()
    for y in range(495):
        for x in range(1024):
            r, g, b, a = pixels[x, y]
            if not a or g < 110 or r < 212:
                continue
            t = min(1, max(0, (x-130)/770))
            if y < 398:
                light = max(0, 1-((x-332)/410)**2-((y-98)/295)**2)
                pixels[x, y] = (min(255, int(r+14*light-13*t*t)),
                                int(g+9*light-40*t-5), max(0, int(b+21*light-6*t)), a)
            else:
                pixels[x, y] = (255, int(g-12-23*t), max(0, int(b-4*t)), a)


if __name__ == "__main__":
    build().save(Path("design/icon.png"))
