#!/usr/bin/env python3
"""Render MeloRoam's AppIcon.png and asset catalog icon from MeloRoamArtwork.jpg."""

import shutil
import subprocess
from pathlib import Path

root = Path(__file__).resolve().parent.parent
artwork_source = root / "MeloRoamIcon.icon" / "Assets" / "MeloRoamArtwork.jpg"
sips_output = root / "AppIcon.png"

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
shutil.copyfile(sips_output, root / "MeloRoam/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
print("Rendered opaque 1024 × 1024 MeloRoam icon from MeloRoamArtwork.jpg.")
