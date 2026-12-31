"""Where the feedback and eval records of a plugin folder live (T20261230-172672)."""
import os
from pathlib import Path


def records_dir(root):
    """<root>/dev/quality. An update replaces the folder of an installed plugin, so its records go to the
    profile: CLAUDE_CONFIG_DIR, else what stands before the last plugins/cache/ (_session/profile-dir.sh)."""
    root = Path(os.path.abspath(root))   # as called: a linked plugins folder is still the profile's
    parts = root.parts
    for i in range(len(parts) - 2, 0, -1):
        if parts[i:i + 2] == ("plugins", "cache"):
            return Path(os.environ.get("CLAUDE_CONFIG_DIR") or Path(*parts[:i])) / "ccxp-skill-quality"
    return root / "dev" / "quality"
