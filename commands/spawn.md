---
description: Branch this session into a second terminal, running alongside this one
allowed-tools:
  - Bash
---

Open a second Claude Code session in another terminal, starting from a copy of this
conversation. This is what `/branch` and `/fork` do, except the copy gets a terminal of
its own and both sessions stay usable.

Run:

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/spawn.sh"
```

On success, tell the user where the session opened (a new window, or a tmux window when
running under tmux). Make clear that the two sessions start from the same history and
diverge from now on: nothing said in one reaches the other.

The new window replays this conversation **up to and including the `/spawn` command that
opened it**. Say so: running it again there opens a further window, forked from the fork,
and the windows stop being tellable apart. Relay the script's line as it is, the session
id in it is what distinguishes them.

On failure, pass the script's message through unchanged. It names what is missing and
how to fix it, so there is nothing to add and no other way to open a terminal worth
trying.
