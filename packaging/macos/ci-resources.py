"""Prepare a clean, disposable CI checkout for smoke tests only.

The release artwork and icon typeface are intentionally not tracked.
Never overwrite local files or pass this build off as a release.
"""
import os
from pathlib import Path
import re

root = Path(__file__).resolve().parents[2]
cargo = Path(os.getenv("CARGO_HOME", Path.home() / ".cargo"))
fonts = next((cargo / "registry/src").glob("*/epaint_default_fonts-0.29.1/fonts"))
icon = (root / "media/hompcord.png").read_bytes()
for rel in re.findall(r"^- `(apps/hompcord/(?:assets|fonts)/[\w./-]+)`", (root / "RESOURCES.md").read_text(), re.M):
    path = root / rel
    if path.exists() or "/dns/" in rel:
        continue
    if path.name.startswith("discord-icons"):
        data = (root / "packaging/macos/lucide-hompcord.ttf").read_bytes()
    elif path.suffix == ".ttf":
        data = (fonts / ("Hack-Regular.ttf" if "mono" in rel else "Ubuntu-Light.ttf")).read_bytes()
    elif path.suffix == ".svg":
        data = b'<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24"><circle cx="12" cy="12" r="6" fill="#8890a8"/></svg>'
    elif path.suffix in (".png", ".webp", ".jpg"):
        data = icon
    else:
        continue
    path.parent.mkdir(exist_ok=True, parents=True)
    path.write_bytes(data)
