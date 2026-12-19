---
description: Branch this session into a second terminal, running alongside this one
allowed-tools:
  - Bash("${CLAUDE_PLUGIN_ROOT}/scripts/spawn.sh")
---

!`"${CLAUDE_PLUGIN_ROOT}/scripts/spawn.sh"`

The spawn has **already run**: the line above is what it printed, and it is the whole of
the work. Do not run the script again, and do not check whether the window is there. A
second run opens a second window.

Report what that line says. On success it names the terminal the copy is opening in, the
directory, and the session it was forked from:

- the two sessions start from the same history and diverge from now on, nothing said in
  one reaches the other;
- the new window replays this conversation **up to and including the `/spawn` that opened
  it**, so running it again over there forks the fork and the windows stop being tellable
  apart. Relay the session id as it is, it is what distinguishes them.

On failure, pass the message through unchanged. It names what is missing and how to fix
it, so there is nothing to add and no other way to open a terminal worth trying.
