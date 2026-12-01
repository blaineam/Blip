#!/usr/bin/env python3
"""Frames raw store screenshots in a Pixel with Monkr, one headline each.

    python3 tools/frame-screenshots.py <raw-dir> <out-dir> [language]

Headlines come from play/shots/headlines.json. Output is 1440x2560 JPEG (9:16; Google Play
refuses screenshots more than twice as tall as they are wide). MONKR_DIR is the Monkr checkout.
"""
import base64
import json
import os
import pathlib
import subprocess
import sys
import tempfile

SCALE = float(os.environ.get("FRAME_SCALE", "1.9"))
root = pathlib.Path(__file__).resolve().parent.parent
raw, out = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
language = sys.argv[3] if len(sys.argv) > 3 else "en-US"
headlines = json.loads((root / "play/shots/headlines.json").read_text(encoding="utf-8"))[language]
monkr = pathlib.Path(os.environ.get("MONKR_DIR", pathlib.Path.home() / "Documents/scripts/monkr"))
out.mkdir(parents=True, exist_ok=True)

def text_blocks(headline):
    """Monkr ignores line breaks and wraps Japanese, Korean and Chinese inside words, so a
    headline with "\n" becomes one block per line, centred on the same spot."""
    lines = headline.split("\n")
    return [{
        "id": f"headline-{i}", "text": line, "fontSize": 92, "color": "#ffffff", "position": "custom",
        "fontWeight": 700, "fontFamily": "Inter, -apple-system, sans-serif", "textAlign": "center",
        "letterSpacing": -1, "lineHeight": 1.15, "x": 50, "y": 10 + (i - (len(lines) - 1) / 2) * 4.3,
        "tiltX": 0, "tiltY": 0, "rotation": 0,
        "shadow": {"enabled": False, "color": "rgba(0,0,0,0.4)", "blur": 10, "offsetX": 0, "offsetY": 4},
        "arcDegrees": 0, "pathType": "arc", "maxWidth": 92 if len(lines) > 1 else 86,
    } for i, line in enumerate(lines)]


for name, headline in headlines.items():
    shot = base64.b64encode((raw / f"{name}.png").read_bytes()).decode()
    project = {
        "version": 3,
        # The same "Deep Current" backdrop as Blip's other store screenshots.
        "background": {"type": "gradient", "solidColor": "#041326", "imageUrl": None, "gradientName": "Deep Current",
                       "gradientCss": "linear-gradient(135deg, #041326 0%, #06324a 55%, #0a6072 100%)"},
        "canvasSize": {"width": 1440, "height": 2560, "presetName": "Custom"},
        "padding": 60,
        "exportConfig": {"scale": 1, "format": "png"},
        "textOverlay": {},
        "textBlocks": text_blocks(headline),
        "sceneObjects": [{
            "id": "phone", "deviceId": "pixel-7-pro", "deviceColorId": "obsidian",
            "screenshotUrl": "data:image/png;base64," + shot, "screenshotFile": None, "extraScreenshots": [],
            "x": 50, "y": 57.5, "scale": SCALE, "rotation": 0, "tiltX": 0, "tiltY": 0,
            "shadow": {"enabled": True, "color": "rgba(0,0,0,0.45)", "blur": 70, "spread": 0, "offsetX": 0, "offsetY": 14},
            "frameStyle": "default", "borderRadius": 16,
            "glow": {"enabled": False, "color": "rgba(255,255,255,0.6)", "blur": 20, "spread": 2},
        }],
    }
    with tempfile.TemporaryDirectory() as tmp:
        path = pathlib.Path(tmp) / f"{name}.monkr"
        path.write_text(json.dumps(project))
        frames = pathlib.Path(tmp) / "out"
        subprocess.run(["node", str(monkr / "bin/monkr.mjs"), "render", str(path), "--out", str(frames)], check=True)
        rendered = sorted(frames.glob("*.png"))
        if len(rendered) != 1:
            sys.exit(f"{name}: expected one framed image, got {len(rendered)}")
        # JPEG keeps the repository small; sips ships with macOS.
        subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "92", str(rendered[0]),
                        "--out", str(out / f"{name}.jpg")], check=True, stdout=subprocess.DEVNULL)
        print("framed", name)
