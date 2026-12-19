#!/usr/bin/env python3
"""List Claude Code sessions that were spawned from another session.

The link is recovered from the transcripts in ~/.claude/projects:

  * a "derived-from" entry names the origin outright (latest versions);
  * messages replayed into the new session keep the id of the session they were
    written in, while the surrounding entries carry the new one (recent versions);
  * they also keep their own message ids, so both transcripts open on the same
    sequence of ids (works on older transcripts too).

The first two are conclusive and used whenever they are there. The last only proves the
two are related: a session abandoned right after being spawned sits inside its
origin exactly like an origin sits inside a session that kept going. Links found
that way are reported as inferred.
"""

import argparse
import json
import os
import re
import sys
from datetime import datetime, timezone

from title import clean

PROJECTS = os.path.expanduser("~/.claude/projects")

# Message ids compared when falling back to the shared-opening heuristic, and how
# far into a candidate transcript to look for them.
OPENING = 40
SCAN_LIMIT = 2000


def transcripts_for(path):
    """Transcript directory holding the sessions of a working directory."""
    slug = re.sub(r"[^A-Za-z0-9]", "-", os.path.abspath(path))
    directory = os.path.join(PROJECTS, slug)
    return directory if os.path.isdir(directory) else None


def forked_from(entry):
    """Sessions a derived-from entry says this one was forked from, oldest first."""
    sources = entry.get("sessions")
    return [source["id"] for source in (sources if isinstance(sources, list) else [])
            if isinstance(source, dict) and source.get("via") == "fork"
            and isinstance(source.get("id"), str)]


def read(path):
    """Summarise one transcript."""
    session_id = os.path.basename(path)[:-len(".jsonl")]
    session = {
        "title": None,
        "named": False,
        "messages": 0,
        "mtime": os.path.getmtime(path),
        "branch": None,
        "cwd": None,
        "derived": [],
        "origins": [],
        "ids": [],
        "clipped": False,
    }

    with open(path, errors="replace") as handle:
        for line in handle:
            try:
                entry = json.loads(line)
            except ValueError:
                continue

            if entry.get("type") == "ai-title":
                if not session["named"]:
                    session["title"] = entry.get("aiTitle")
                continue

            # A chosen name, such as the one /spawn gives the copy, beats a generated one.
            if entry.get("type") == "custom-title" and entry.get("customTitle"):
                session["title"] = entry["customTitle"]
                session["named"] = True
                continue

            # Replayed entries may describe an ancestor, so only this session's count.
            if entry.get("type") == "derived-from":
                if entry.get("sessionId") == session_id:
                    session["derived"] = forked_from(entry) or session["derived"]
                continue

            written_in = entry.get("session_id")
            if written_in and (not session["origins"] or session["origins"][-1] != written_in):
                session["origins"].append(written_in)

            if entry.get("type") in ("user", "assistant"):
                session["messages"] += 1

            message_id = entry.get("uuid")
            if message_id:
                if len(session["ids"]) < SCAN_LIMIT:
                    session["ids"].append(message_id)
                else:
                    session["clipped"] = True

            session["branch"] = entry.get("gitBranch") or session["branch"]
            session["cwd"] = entry.get("cwd") or session["cwd"]

    return session


def recorded_origin(session_id, session, sessions):
    """Origin the transcript states, if this version recorded one."""
    # The last ancestor listed is the direct origin. When its transcript is gone, or
    # belongs to another directory, the nearest one still here stands in for it.
    for ancestor in reversed(session["derived"]):
        if ancestor in sessions and ancestor != session_id:
            return ancestor
    before = []
    for written_in in session["origins"]:
        if written_in == session_id:
            break
        before.append(written_in)
    # The last id seen before the session starts writing under its own is the
    # direct origin; earlier ones belong to sessions further up the chain.
    return before[-1] if before else None


def likely_origin(session_id, session, sessions):
    """Fallback: whoever shares this session's opening and is older."""
    opening = session["ids"][:OPENING]
    if not opening:
        return None

    best, best_shared = None, 0
    for candidate, other in sessions.items():
        if candidate == session_id or not other["ids"]:
            continue
        shared = sum(1 for message_id in opening if message_id in other["id_set"])
        if shared < max(3, len(opening) // 2) or shared <= best_shared:
            continue
        if other["mtime"] <= session["mtime"]:
            best, best_shared = candidate, shared
    return best


def descends_from(session_id, ancestor, origins):
    """True when session_id already hangs below ancestor. Also catches cycles."""
    seen = set()
    while session_id in origins and session_id not in seen:
        seen.add(session_id)
        session_id = origins[session_id]
        if session_id == ancestor:
            return True
    return False


def link(directory):
    """Map each session of a project to the session it was spawned from."""
    sessions = {}
    for name in sorted(os.listdir(directory)):
        if not name.endswith(".jsonl"):
            continue
        try:
            sessions[name[:-6]] = read(os.path.join(directory, name))
        except OSError:
            continue

    for session in sessions.values():
        session["id_set"] = set(session["ids"])

    # Everything the transcripts state outright is settled first, so the guesses
    # that follow cannot contradict a link that is actually known.
    origins, inferred = {}, set()
    for session_id, session in sessions.items():
        origin = recorded_origin(session_id, session, sessions)
        if origin and origin in sessions:
            origins[session_id] = origin

    for session_id, session in sessions.items():
        if session_id in origins:
            continue
        origin = likely_origin(session_id, session, sessions)
        if origin and origin in sessions and not descends_from(origin, session_id, origins):
            origins[session_id] = origin
            inferred.add(session_id)

    return sessions, origins, inferred


def moment(mtime):
    return datetime.fromtimestamp(mtime).strftime("%d %b %H:%M")


def describe(session_id, sessions, inferred):
    session = sessions[session_id]
    details = [f"{session['messages']} msg", f"last active {moment(session['mtime'])}"]
    if session["branch"]:
        details.append(f"on {clean(session['branch'])}")
    if session_id in inferred:
        details.append("origin inferred")
    return f"{session_id[:8]}  {clean(session['title'] or '') or '(untitled)'}", ", ".join(details)


def show(directory, sessions, origins, inferred, stream=sys.stdout):
    spawned = {}
    for session_id, origin in origins.items():
        spawned.setdefault(origin, []).append(session_id)

    roots = sorted((s for s in spawned if s not in origins), key=lambda s: sessions[s]["mtime"])
    if not roots:
        return False

    project = sessions[next(iter(sessions))]["cwd"] or os.path.basename(directory)
    print(f"\n{clean(project)}", file=stream)

    def walk(session_id, depth):
        indent = "  " + "   " * depth
        arrow = "" if depth == 0 else "└─ "
        headline, details = describe(session_id, sessions, inferred)
        print(f"{indent}{arrow}{headline}", file=stream)
        print(f"{indent}{' ' * len(arrow)}{details}", file=stream)
        for child in sorted(spawned.get(session_id, []), key=lambda s: sessions[s]["mtime"]):
            walk(child, depth + 1)

    for root in roots:
        walk(root, 0)
    return True


def as_json(directory, sessions, origins, inferred):
    return {
        "project": sessions[next(iter(sessions))]["cwd"] or os.path.basename(directory),
        "spawned": [
            {
                "session": session_id,
                "origin": origin,
                "title": sessions[session_id]["title"],
                "messages": sessions[session_id]["messages"],
                "branch": sessions[session_id]["branch"],
                "last_active": datetime.fromtimestamp(
                    sessions[session_id]["mtime"], timezone.utc).isoformat(),
                "link": "inferred" if session_id in inferred else "recorded",
            }
            for session_id, origin in sorted(origins.items(),
                                             key=lambda item: sessions[item[0]]["mtime"])
        ],
    }


def main():
    parser = argparse.ArgumentParser(description="List spawned Claude Code sessions.")
    parser.add_argument("path", nargs="?", default=os.getcwd(),
                        help="working directory to look at (default: current directory)")
    parser.add_argument("--all", action="store_true",
                        help="look at every project instead of this one")
    parser.add_argument("--json", action="store_true", dest="json_output",
                        help="machine-readable output")
    arguments = parser.parse_args()

    if arguments.all:
        directories = [os.path.join(PROJECTS, name) for name in sorted(os.listdir(PROJECTS))
                       if os.path.isdir(os.path.join(PROJECTS, name))]
    else:
        directory = transcripts_for(arguments.path)
        if directory is None:
            print(f"No Claude Code transcripts for {os.path.abspath(arguments.path)}.",
                  file=sys.stderr)
            return 1
        directories = [directory]

    payload, found = [], 0
    for directory in directories:
        sessions, origins, inferred = link(directory)
        if not origins:
            continue
        if arguments.json_output:
            payload.append(as_json(directory, sessions, origins, inferred))
            found += len(origins)
        elif show(directory, sessions, origins, inferred):
            found += len(origins)

    if arguments.json_output:
        json.dump(payload, sys.stdout, indent=2)
        print()
    elif found:
        print("\nPick one up with: claude --resume <session id>")
    else:
        where = "any project" if arguments.all else os.path.abspath(arguments.path)
        print(f"Nothing spawned in {where}.")

    return 0


if __name__ == "__main__":
    sys.exit(main())
