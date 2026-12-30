import json
import os
import plistlib
from datetime import datetime, timezone
from pathlib import Path

root = Path(__file__).resolve().parent.parent
app = root / "build/Build/Products/Release-iphoneos/SubwayGuide.app"
with (app / "Info.plist").open("rb") as stream:
    info = plistlib.load(stream)
tag = os.environ["TAG"]
repo = os.environ["REPOSITORY"]
version = info["CFBundleShortVersionString"]
if tag != "ios-v" + version:
    raise SystemExit("Tag must match the built app version: ios-v" + version)
base = f"https://github.com/{repo}/releases/download/{tag}"
ipa = root / "SubwayGuide-unsigned.ipa"
privacy = {key: value for key, value in info.items() if key.startswith("NS") and key.endswith("UsageDescription")}
source = {
    "name": "지하철 도우미",
    "identifier": "app.earbud.subwayguide.source",
    "apps": [{
        "name": "지하철 도우미",
        "bundleIdentifier": info["CFBundleIdentifier"],
        "developerName": "Subway Guide",
        "localizedDescription": "출발역과 목적지에 따른 환승·하차 안내 미리보기입니다. 실기기 검증이 필요합니다.",
        "iconURL": base + "/AppIcon.png",
        "versions": [{"version": version, "buildVersion": info["CFBundleVersion"],
                      "date": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                      "downloadURL": base + "/SubwayGuide-unsigned.ipa", "size": ipa.stat().st_size,
                      "minOSVersion": info["MinimumOSVersion"]}],
        "appPermissions": {"entitlements": [], "privacy": privacy},
    }],
    "news": [],
}
(root / "altstore.json").write_text(json.dumps(source, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
