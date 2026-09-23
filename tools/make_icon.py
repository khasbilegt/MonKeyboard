#!/usr/bin/env python3
"""Generate the app icon: an Icon Composer bundle, App/Resources/AppIcon.icon.

The mark is a Russian-cursive м (the "double peak" form: two pointed peaks
like two joined л), written as one stroke that starts thin and thickens to
the end, like a swipe trail catching up with the finger. It is one Liquid
Glass layer, royal blue, on a bright red background. iOS renders the glass
itself (edge highlights, refraction, dark / clear / tinted modes) from this
bundle, so the layer is a plain filled outline and every look is set in
icon.json.

Run: python3 tools/make_icon.py   (needs shapely: pip3 install --user shapely)
Open App/Resources/AppIcon.icon in Icon Composer to preview or tweak.
"""
import json
import math
import re
import subprocess
from pathlib import Path

from shapely import affinity
from shapely.geometry import MultiPolygon, Point
from shapely.ops import unary_union

# The stroke, drawn upright in a 1024 box; slanted below like school cursive.
STROKE = (
    "M 196 668 C 214 704 262 700 284 648 C 310 588 330 470 352 396 "
    "C 360 368 372 352 384 352 C 400 352 410 380 418 430 L 452 676 "
    "L 520 400 C 528 368 540 352 552 352 C 568 352 578 380 586 430 "
    "L 620 626 C 630 684 664 704 704 696 C 744 688 774 660 806 616"
)
WIDTH_START, WIDTH_END = 22, 112  # stroke width at the start and at the end
WIDTH_CURVE = 1.35                # >1 keeps it thin longer, then swells
SLANT_DEGREES = 12

RED_TOP = "#EE3B4C"
RED_BOTTOM = "#CC2437"
ROYAL_BLUE = "#1F45C8"  # the glass on red. Close in lightness to the red (2.0:1 at
                        # the top, 1.4:1 at the bottom), so the glass's rim light
                        # and shadow carry the edge; chosen for a truly dark blue.
SKY_BLUE = "#5BA2FF"    # the glass in dark mode: royal blue would vanish on the
                        # system dark background

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "App/Resources/AppIcon.icon"
# The same icon as a picture, for the welcome screen and the setup card.
BRAND_IMAGE = ROOT / "App/Resources/Assets.xcassets/BrandIcon.imageset/brand-icon.png"
ICTOOL = Path("/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool")


def cubic(p0, p1, p2, p3, t):
    u = 1 - t
    return tuple(u**3 * a + 3 * u * u * t * b + 3 * u * t * t * c + t**3 * d
                 for a, b, c, d in zip(p0, p1, p2, p3))


def sample(path, step=0.5):
    """Points along an SVG path of M/L/C commands, about `step` apart."""
    tokens = re.findall(r"[MLC]|-?\d+(?:\.\d+)?", path)
    points, i, current = [], 0, None
    while i < len(tokens):
        command = tokens[i]
        args = [float(v) for v in tokens[i + 1:i + 1 + {"M": 2, "L": 2, "C": 6}[command]]]
        i += 1 + len(args)
        if command == "M":
            current = tuple(args)
            points.append(current)
            continue
        if command == "L":
            end = tuple(args)
            segment = lambda t, a=current, b=end: (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
        else:
            c1, c2, end = tuple(args[0:2]), tuple(args[2:4]), tuple(args[4:6])
            segment = lambda t, a=current, b=c1, c=c2, d=end: cubic(a, b, c, d, t)
        # Oversample, then keep points `step` apart so spacing is even.
        for k in range(1, 401):
            p = segment(k / 400)
            if math.dist(p, points[-1]) >= step:
                points.append(p)
        current = end
    return points


def outline():
    points = sample(STROKE)
    lengths = [0.0]
    for a, b in zip(points, points[1:]):
        lengths.append(lengths[-1] + math.dist(a, b))
    total = lengths[-1]
    # A stroke whose width changes along its length is the union of circles.
    discs = [
        Point(p).buffer((WIDTH_START + (WIDTH_END - WIDTH_START) * (s / total) ** WIDTH_CURVE) / 2, 24)
        for p, s in zip(points, lengths)
    ]
    shape = unary_union(discs)
    shape = affinity.skew(shape, xs=-SLANT_DEGREES, origin=(512, 512))
    # Centre the mark on the canvas; Icon Composer centres the layer image.
    minx, miny, maxx, maxy = shape.bounds
    shape = affinity.translate(shape, 512 - (minx + maxx) / 2, 512 - (miny + maxy) / 2)
    return shape.simplify(0.25)


def svg_path(shape):
    polygons = shape.geoms if isinstance(shape, MultiPolygon) else [shape]
    rings = []
    for polygon in polygons:
        for ring in [polygon.exterior, *polygon.interiors]:
            xy = list(ring.coords)
            rings.append("M" + " L".join(f"{x:.1f} {y:.1f}" for x, y in xy[:-1]) + " Z")
    return " ".join(rings)


def srgb(hex_colour):
    r, g, b = (int(hex_colour[i:i + 2], 16) / 255 for i in (1, 3, 5))
    return f"srgb:{r:.5f},{g:.5f},{b:.5f},1.00000"


def main():
    shape = outline()
    (OUT / "Assets").mkdir(parents=True, exist_ok=True)
    (OUT / "Assets/m.svg").write_text(
        '<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">\n'
        f'  <path fill="#000" fill-rule="evenodd" d="{svg_path(shape)}"/>\n</svg>\n')
    icon = {
        "fill-specializations": [
            {"value": {"linear-gradient": [srgb(RED_TOP), srgb(RED_BOTTOM)]}},
            {"appearance": "dark", "value": "system-dark"},
        ],
        "groups": [{
            "layers": [{
                "name": "m",
                "image-name": "m.svg",
                "fill-specializations": [
                    {"value": {"solid": srgb(ROYAL_BLUE)}},
                    {"appearance": "dark", "value": {"solid": srgb(SKY_BLUE)}},
                    # Clear and tinted icons are built from the layer's colour;
                    # royal blue comes out as a faint glyph, so give them white.
                    {"appearance": "tinted", "value": {"solid": srgb("#FFFFFF")}},
                ],
            }],
            "shadow": {"kind": "neutral", "opacity": 0.5},
            # Off: translucency lets the red through and washes the blue out.
            "translucency": {"enabled": False, "value": 0.2},
        }],
        "supported-platforms": {"squares": "shared"},
    }
    (OUT / "icon.json").write_text(json.dumps(icon, indent=2) + "\n")
    minx, miny, maxx, maxy = shape.bounds
    print(f"wrote {OUT.relative_to(ROOT)} "
          f"(mark {maxx - minx:.0f}×{maxy - miny:.0f} of 1024, {len(svg_path(shape))} path chars)")
    # Rendered by Icon Composer's own renderer, so the in-app picture is the
    # real glass icon, not an approximation.
    subprocess.run([str(ICTOOL), str(OUT), "--export-image", "--output-file", str(BRAND_IMAGE),
                    "--platform", "iOS", "--rendition", "Default",
                    "--width", "348", "--height", "348", "--scale", "1"],
                   check=True, capture_output=True)
    print(f"wrote {BRAND_IMAGE.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
