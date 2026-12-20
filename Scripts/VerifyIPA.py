#!/usr/bin/env python3
"""Verify the unsigned native build before uploading it."""

import hashlib
import plistlib
import sys
import zipfile
from pathlib import Path

ipa = Path(sys.argv[1])
assert ipa.name == "MeloRoam.ipa", "Unexpected IPA filename"
expected = plistlib.loads(Path("MeloRoam/Info.plist").read_bytes())
with zipfile.ZipFile(ipa) as archive:
    assert archive.testzip() is None, "Damaged IPA"
    names = set(archive.namelist())
    app = "Payload/MeloRoam.app/"
    info = plistlib.loads(archive.read(app + "Info.plist"))
    assert info["CFBundleIdentifier"] == "app.hojun.meloroam"
    for key in ("CFBundleDisplayName", "CFBundleShortVersionString", "CFBundleVersion"):
        assert info[key] == expected[key], f"Unexpected {key}"
    assert info["CFBundleSupportedPlatforms"] == ["iPhoneOS"], "Not a device build"
    icon = info["CFBundleIcons"]["CFBundlePrimaryIcon"]
    if icon.get("CFBundleIconName") == "MeloRoamIcon":
        assert app + "Assets.car" in names, "Compiled icon catalog missing"
        icon_kind = "native icon"
    elif icon.get("CFBundleIconName") == "AppIcon":
        assert app + "Assets.car" in names, "Compiled icon catalog missing"
        assert "AppIcon60x60" in icon.get("CFBundleIconFiles", []), "Missing primary iPhone icon"
        png = archive.read(app + "AppIcon60x60@2x.png")
        assert png[:8] == b"\x89PNG\r\n\x1a\n", "Invalid compiled PNG icon"
        # Xcode may insert a CgBI chunk ahead of the PNG header.
        header = 8
        if png[12:16] == b"CgBI":
            header += 12 + int.from_bytes(png[8:12], "big")
        assert png[header + 4:header + 8] == b"IHDR", "Missing PNG header"
        assert png[header + 8:header + 16] == (120).to_bytes(4, "big") * 2, "Expected a 120px icon"
        icon_kind = "compiled AppIcon"
    else:
        assert icon.get("CFBundleIconFiles") == ["AppIcon"], "Unexpected PNG icon selection"
        assert archive.read(app + "AppIcon.png") == Path("AppIcon.png").read_bytes(), "Unexpected PNG icon"
        icon_kind = "PNG icon"
    assert info["MinimumOSVersion"] == "26.0", "Unexpected minimum iOS version"
    assert info.get("UIBackgroundModes") == ["audio"], "Background playback missing"
    assert info.get("UIFileSharingEnabled") is True, "Files access missing"
    assert info.get("LSSupportsOpeningDocumentsInPlace") is True, "Document access missing"
    assert any("public.audio" in document.get("LSItemContentTypes", [])
               for document in info.get("CFBundleDocumentTypes", [])), "Audio file association missing"
    widget = app + "PlugIns/MeloRoamWidget.appex/"
    widget_info = plistlib.loads(archive.read(widget + "Info.plist"))
    assert widget_info["CFBundleIdentifier"] == info["CFBundleIdentifier"] + ".Widget"
    assert widget_info["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension"
    assert widget + widget_info["CFBundleExecutable"] in names, "Widget executable missing"
    assert any("meloroam" in item.get("CFBundleURLSchemes", []) for item in info.get("CFBundleURLTypes", []))
    assert app + "PrivacyInfo.xcprivacy" in names, "Privacy manifest missing"
    assert "NSAppTransportSecurity" not in info, "Unexpected network transport exception"
    assert not any("/_CodeSignature/" in name or name.endswith("embedded.mobileprovision") for name in names), "IPA must be unsigned"
    executable = archive.read(app + info["CFBundleExecutable"])
    assert executable[:4] == b"\xcf\xfa\xed\xfe", "Expected a 64-bit Mach-O executable"
    assert int.from_bytes(executable[4:8], "little") == 0x0100000C, "Expected arm64"
print(f"Verified {ipa.name}: version {info['CFBundleShortVersionString']} ({info['CFBundleVersion']}), {icon_kind}, arm64, unsigned")
print(f"SHA256 {hashlib.sha256(ipa.read_bytes()).hexdigest()}")
