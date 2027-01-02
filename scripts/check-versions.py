"""Check CLI versions and release readiness as in CI."""

import re
import subprocess
import sys
import tomllib
from pathlib import Path

version = tomllib.loads(Path("tektite.toml").read_text(encoding="utf-8"))["package"][
    "version"
]
for path in sorted(Path("bins").glob("*.tek")):
    match = re.search(
        r'cli_new\("[^"]+",\s*"([^"]+)"', path.read_text(encoding="utf-8")
    )
    actual = match[1] if match else "<missing>"
    if actual != version:
        sys.exit(f"{path}: cli_new version {actual!r} != tektite.toml {version!r}")

tag = subprocess.run(
    ["git", "rev-parse", "-q", "--verify", f"refs/tags/v{version}"],
    stdout=subprocess.DEVNULL,
)
if tag.returncode:
    changelog = Path("CHANGELOG.md").read_text(encoding="utf-8")
    section = re.search(
        rf"^## \[{re.escape(version)}\][^\n]*\n(.*?)(?=^## \[|\Z)",
        changelog,
        re.M | re.S,
    )
    if not section or not section[1].strip():
        sys.exit(f"CHANGELOG.md needs a non-empty section for {version}")
