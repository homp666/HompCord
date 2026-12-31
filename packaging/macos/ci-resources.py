"""Install the open asset set in a clean macOS build checkout."""
from pathlib import Path
import os
import re

root = Path(__file__).resolve().parents[2]
pack = root / "packaging/macos"
cargo = Path(os.getenv("CARGO_HOME", Path.home() / ".cargo"))
fonts = next((cargo / "registry/src").glob("*/epaint_default_fonts-0.29.1/fonts"))
icon = root / "media/hompcord.png"
for rel in re.findall(r"^- `(apps/hompcord/(?:assets|fonts)/[\w./-]+)`", (root / "RESOURCES.md").read_text(), re.M):
    path = root / rel
    if path.exists() or "/dns/" in rel or path.suffix in (".ico", ".json"):
        continue
    if path.name.startswith("discord-icons"):
        source = pack / "lucide-hompcord.ttf"
    elif path.suffix == ".ttf":
        source = fonts / ("Hack-Regular.ttf" if "mono" in rel else "Ubuntu-Light.ttf")
    elif path.name in ("hompcord-256.png", "icon-256.png"):
        source = icon
    elif path.name == "hompcord.svg":
        continue  # Only the PNG is used in the Mac app.
    else:
        source = pack / "art" / path.relative_to(root / "apps/hompcord/assets")
    path.parent.mkdir(exist_ok=True, parents=True)
    path.write_bytes(source.read_bytes())
