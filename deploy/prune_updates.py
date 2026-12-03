"""Keep the current update and two recent packages, within the release directory."""
import json
import re
from pathlib import Path

root = Path('/opt/funny-steps/releases').resolve(strict=True)
current = json.loads((root / 'manifest.json').read_text(encoding='utf-8'))['sha256']
packages = sorted(
    (p for p in root.iterdir() if re.fullmatch(r'[0-9a-f]{64}\.pck', p.name)
     and p.is_file() and not p.is_symlink()),
    key=lambda p: p.stat().st_mtime,
    reverse=True,
)
keep = {current + '.pck'}
for item in packages:
    if len(keep) >= 3:
        break
    keep.add(item.name)
for item in packages:
    if item.name not in keep:
        item.unlink()
