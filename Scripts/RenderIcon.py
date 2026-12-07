#!/usr/bin/env python3
"""Render MeloRoam's vector icon as an opaque PNG for builds without Icon Composer."""

import json
import shutil
import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path

root = Path(__file__).resolve().parent.parent
icon = root / "MeloRoamIcon.icon"
config = json.loads((icon / "icon.json").read_text())
ET.register_namespace("", "http://www.w3.org/2000/svg")
ns = "{http://www.w3.org/2000/svg}"
svg = ET.Element(ns + "svg", width="1024", height="1024", viewBox="0 0 1024 1024")
ET.SubElement(svg, ns + "title").text = "MeloRoam — supplied artwork"
defs = ET.SubElement(svg, ns + "defs")
gradient = ET.SubElement(defs, ns + "linearGradient", id="background", x1="0", y1="0", x2="1", y2="1")
default_fill = config.get("fill")
if default_fill is None:
    for entry in config.get("fill-specializations", []):
        if "appearance" not in entry or entry["appearance"] == "light":
            default_fill = entry["value"]
            break
colors = default_fill["linear-gradient"]
for index, color in enumerate(colors):
    components = [float(value) for value in color.removeprefix("srgb:").split(",")]
    rgb = "#" + "".join(f"{round(value * 255):02x}" for value in components[:3])
    ET.SubElement(gradient, ns + "stop", offset=str(index / (len(colors) - 1)), **{"stop-color": rgb})
ET.SubElement(svg, ns + "rect", width="1024", height="1024", fill="url(#background)")
for group in config["groups"]:
    for layer in group["layers"]:
        source = ET.parse(icon / "Assets" / layer["image-name"]).getroot()
        for element in source:
            if element.tag != ns + "title":
                svg.append(element)
source_path = root / "AppIcon.svg"
ET.indent(svg, space="  ")
ET.ElementTree(svg).write(source_path, encoding="unicode")
with source_path.open("a") as output:
    output.write("\n")
sips_output = root / "AppIcon.png"
artwork_source = icon / "Assets" / "MeloRoamArtwork.jpg"
subprocess.run(
    [
        "sips",
        "-s",
        "format",
        "png",
        "-s",
        "formatOptions",
        "100",
        str(artwork_source),
        "--out",
        str(sips_output),
    ],
    check=True,
    stdout=subprocess.DEVNULL,
)
shutil.copyfile(root / "AppIcon.png", root / "MeloRoam/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
print("Rendered opaque 1024 × 1024 MeloRoam icon from the configured artwork layers.")

