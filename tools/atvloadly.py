#!/usr/bin/env python3
"""Writes apps.json, the source that Atvloadly can add for this app.

tools/atvloadly.py <PinchyPlayTV.ipa> <folder> <when it came out, like 2026-12-31T12:00:00Z>

The Publish button does this by itself and puts the file into this repository. The iPhone
app has a list of its own in its own repository.

It is the format of AltStore. What Atvloadly makes of it (seen in its code, 0.7):
- It knows a version by its number, date and address together. So the date is the one of the
  release and not of today: the same version would be offered again.
- It takes "tvOS" in the name or the line below it as a sign that the app is for an Apple TV.
"""
import json
import plistlib
import sys
import zipfile
from pathlib import Path

HOME = "https://github.com/TrapNewz/PinchyPlay-TV"

ipa, out, date = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
with zipfile.ZipFile(ipa) as archive:
    name = next(n for n in archive.namelist() if n.count("/") == 2 and n.endswith(".app/Info.plist"))
    about = plistlib.loads(archive.read(name))
number = about["CFBundleShortVersionString"]

parts = (Path(__file__).parent.parent / "NEWS.md").read_text(encoding="utf-8").split("\n## ")
part = next(p for p in parts if p.split("\n", 1)[0].strip() == number)
lines = [line for line in part.splitlines() if line.startswith("- ")]

source = {
    "name": "PinchyPlay TV",
    "identifier": "com.trapnewz.rusttube.tv.source",
    "subtitle": "Test versions of PinchyPlay for Apple TV",
    "iconURL": "https://raw.githubusercontent.com/TrapNewz/PinchyPlay-TV/main/docs/crab.png",
    "website": HOME,
    "tintColor": "#e5482d",
    "apps": [
        {
            "name": "PinchyPlay TV",
            "bundleIdentifier": about["CFBundleIdentifier"],
            "developerName": "TrapNewz",
            "subtitle": "A fast video app for Apple TV (tvOS), open source",
            "localizedDescription": (
                "Watches YouTube videos without ads, made for the remote. "
                "Free and open source. A test version, not connected to YouTube or Google."
            ),
            "iconURL": "https://raw.githubusercontent.com/TrapNewz/PinchyPlay-TV/main/docs/crab.png",
            "tintColor": "#e5482d",
            "category": "entertainment",
            "versions": [
                {
                    "version": number,
                    "buildVersion": about["CFBundleVersion"],
                    "date": date,
                    "localizedDescription": "\n".join(lines[:8] + (["- And more"] if len(lines) > 8 else [])),
                    # Each version has a release of its own, so this file never changes.
                    "downloadURL": f"{HOME}/releases/download/v{number}/PinchyPlayTV.ipa",
                    "size": ipa.stat().st_size,
                    "minOSVersion": about["MinimumOSVersion"],
                }
            ],
            "appPermissions": {"entitlements": [], "privacy": {}},
        }
    ],
    "news": [],
}
(out / "apps.json").write_text(json.dumps(source, indent=2) + "\n", encoding="utf-8")
print(number, ipa.stat().st_size, "->", out / "apps.json")
