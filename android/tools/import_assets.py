#!/usr/bin/env python3
"""Copies the pictures both apps share from the iOS asset catalog into the Android app.

    python3 tools/import_assets.py

Photos go as they are; the achievement badges (plain SVGs) become vector drawables. Run it again
after a picture changes on iOS.
"""
import re
import shutil
import xml.etree.ElementTree as ET
from pathlib import Path

ANDROID = Path(__file__).resolve().parent.parent
IOS = ANDROID.parent / "photo-cleaner"
CATALOG = IOS / "Assets.xcassets"
RES = ANDROID / "app/src/main/res"


def number(value: float) -> str:
    return f"{value:.3f}".rstrip("0").rstrip(".")


def rounded_rect(x, y, width, height, radius):
    r = min(radius, width / 2, height / 2)
    if r == 0:
        return f"M{number(x)} {number(y)}h{number(width)}v{number(height)}h{number(-width)}z"
    arc = f"a{number(r)} {number(r)} 0 0 1 "
    w, h = width - 2 * r, height - 2 * r
    return (f"M{number(x + r)} {number(y)}h{number(w)}{arc}{number(r)} {number(r)}v{number(h)}{arc}{number(-r)} {number(r)}"
            f"h{number(-w)}{arc}{number(-r)} {number(-r)}v{number(-h)}{arc}{number(r)} {number(-r)}z")


def ellipse(cx, cy, rx, ry):
    arc = f"a{number(rx)} {number(ry)} 0 1 1 "
    return f"M{number(cx - rx)} {number(cy)}{arc}{number(2 * rx)} 0{arc}{number(-2 * rx)} 0z"


def path_data(node):
    get = lambda name: float(node.get(name, 0))
    tag = node.tag.split("}")[-1]
    if tag == "path":
        # The platform's parser needs a digit before the point.
        return re.sub(r"(?<!\d)\.(\d)", r"0.\1", node.get("d"))
    if tag == "rect":
        return rounded_rect(get("x"), get("y"), get("width"), get("height"), get("rx"))
    if tag == "circle":
        return ellipse(get("cx"), get("cy"), get("r"), get("r"))
    if tag == "ellipse":
        return ellipse(get("cx"), get("cy"), get("rx"), get("ry"))
    raise ValueError(f"No rule for <{tag}>")


def emit(node, inherited, out, depth):
    tag = node.tag.split("}")[-1]
    look = {**inherited, **{k: v for k, v in node.attrib.items() if k.startswith(("fill", "stroke"))}}
    pad = "    " * depth
    groups = 0
    for name, arguments in re.findall(r"(\w+)\(([^)]*)\)", node.get("transform", "")):
        values = [float(v) for v in re.split(r"[ ,]+", arguments.strip())]
        if name == "translate":
            attributes = {"translateX": values[0], "translateY": values[1] if len(values) > 1 else 0}
        elif name == "scale":
            attributes = {"scaleX": values[0], "scaleY": values[-1]}
        elif name == "rotate":
            attributes = {"rotation": values[0], "pivotX": values[1], "pivotY": values[2]}
        else:
            raise ValueError(f"No rule for {name}()")
        out.append(pad + "<group " + " ".join(f'android:{k}="{number(v)}"' for k, v in attributes.items()) + ">")
        groups += 1
    if tag in ("svg", "g"):
        for child in node:
            emit(child, look, out, depth + 1)
    else:
        attributes = {"pathData": path_data(node)}
        if look.get("fill", "#000000") != "none":
            attributes["fillColor"] = look.get("fill", "#000000")
        if look.get("stroke", "none") != "none":
            attributes["strokeColor"] = look["stroke"]
            attributes["strokeWidth"] = look.get("stroke-width", "1")
            attributes["strokeLineCap"] = look.get("stroke-linecap", "butt")
            attributes["strokeLineJoin"] = look.get("stroke-linejoin", "miter")
        out.append(pad + "<path " + " ".join(f'android:{k}="{v}"' for k, v in attributes.items()) + " />")
    out.extend([pad + "</group>"] * groups)


def vector(source: Path) -> str:
    root = ET.parse(source).getroot()
    left, top, width, height = root.get("viewBox").split()
    assert left == top == "0", source
    out = [
        '<vector xmlns:android="http://schemas.android.com/apk/res/android"',
        f'    android:width="{width}dp" android:height="{height}dp" android:viewportWidth="{width}" android:viewportHeight="{height}">',
    ]
    emit(root, {}, out, 0)
    return "\n".join(out + ["</vector>", ""])


def main():
    photos, badges = RES / "drawable-nodpi", RES / "drawable"
    raw = RES / "raw"
    for folder in (photos, badges, raw):
        folder.mkdir(parents=True, exist_ok=True)
    count = 0
    for group in ("Onboarding", "Intro"):
        for image in sorted((CATALOG / group).glob("*.imageset/*.jpg")):
            shutil.copyfile(image, photos / (image.stem.replace("-", "_") + ".jpg"))
            count += 1
    shutil.copyfile(CATALOG / "BrandMark.imageset/brandmark.png", photos / "brand_mark.png")
    shutil.copyfile(IOS / "Features/Onboarding/Stories/story-waterfall.mp4", raw / "story_waterfall.mp4")
    svgs = sorted((CATALOG / "Achievements").glob("*.imageset/*.svg"))
    for svg in svgs:
        (badges / f"achievement_{svg.stem}.xml").write_text(vector(svg))
    print(f"{count} photos, {len(svgs)} badges")


if __name__ == "__main__":
    main()
