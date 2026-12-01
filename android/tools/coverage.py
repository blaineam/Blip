#!/usr/bin/env python3
"""Line coverage of the Android app's unit tests, with a floor.

    ./gradlew :app:createDebugUnitTestCoverageReport
    python3 tools/coverage.py [report.xml]

Exits 1 below FLOOR. The floor only ever goes up.
"""
import sys
import xml.etree.ElementTree as ET

FLOOR = 80.0

report = sys.argv[1] if len(sys.argv) > 1 else "app/build/reports/coverage/test/debug/report.xml"
files = []
for package in ET.parse(report).getroot().findall("package"):
    for source in package.findall("sourcefile"):
        for counter in source.findall("counter"):
            if counter.get("type") == "LINE":
                missed, covered = int(counter.get("missed")), int(counter.get("covered"))
                name = package.get("name").split("blip", 1)[-1] + "/" + source.get("name")
                files.append((name.lstrip("/"), covered, covered + missed))
if not files:
    sys.exit(f"coverage: no line counters in {report}")
for name, covered, total in sorted(files, key=lambda f: f[1] / max(f[2], 1)):
    print(f"{100 * covered / max(total, 1):5.1f}%  {covered:5}/{total:<5} {name}")
covered, total = sum(f[1] for f in files), sum(f[2] for f in files)
percent = 100 * covered / total
print(f"\nAndroid line coverage: {percent:.1f}% ({covered}/{total}), floor {FLOOR}%")
if percent < FLOOR:
    sys.exit(f"coverage: {percent:.1f}% is below the {FLOOR}% floor")
