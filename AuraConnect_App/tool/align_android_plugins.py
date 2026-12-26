"""Align the Android Gradle Plugin version in this project's Flutter plugins.

Run after flutter pub get. This edits the resolved plugin copies in the
Flutter pub cache. Other projects using those copies can see the changes.
"""
import json
import re
from pathlib import Path

metadata = Path(".flutter-plugins-dependencies")
if not metadata.exists():
    raise SystemExit("Run flutter pub get first, from the project folder.")
plugins = json.loads(metadata.read_text(encoding="utf-8"))["plugins"]["android"]
for plugin in plugins:
    root = Path(plugin["path"]) / "android"
    for filename in ("build.gradle", "build.gradle.kts"):
        path = root / filename
        if path.is_file():
            old = path.read_text(encoding="utf-8")
            new = re.sub(r"(com\.android\.tools\.build:gradle:)[0-9.]+",
                         r"\g<1>9.3.1", old)
            if old != new:
                path.write_text(new, encoding="utf-8")
                print("Aligned", plugin["name"], filename)
