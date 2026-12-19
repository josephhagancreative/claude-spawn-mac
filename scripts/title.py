#!/usr/bin/env python3
"""Print the title of a Claude Code session, or nothing when it has none.

A name the user chose wins over the generated one, as it does in Claude Code.
"""

import glob
import json
import os
import sys

# The command is typed into the new terminal, whose input line has a finite length.
MAX_LENGTH = 100


def clean(text):
    """Make text safe to print: one line, no control or escape characters."""
    return " ".join("".join(c if c.isprintable() else " " for c in text).split())


def title_of(session_id):
    config = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.expanduser("~/.claude")
    pattern = os.path.join(glob.escape(config), "projects", "*",
                           glob.escape(session_id) + ".jsonl")
    custom = generated = None
    for path in glob.glob(pattern):
        with open(path, encoding="utf-8", errors="replace") as handle:
            for line in handle:
                # Cheap filter: transcripts are large and titles are rare.
                if "-title" not in line:
                    continue
                try:
                    entry = json.loads(line)
                except ValueError:
                    continue
                if entry.get("type") == "custom-title":
                    custom = entry.get("customTitle")
                elif entry.get("type") == "ai-title":
                    generated = entry.get("aiTitle")
    title = custom or generated or ""
    return clean(title)[:MAX_LENGTH]


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    print(title_of(sys.argv[1]))
