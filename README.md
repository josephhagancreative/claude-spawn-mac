# claude-spawn-mac

Open the Claude Code session you are in a second time, in another terminal. The new
session starts with a copy of the conversation so far, then goes its own way: neither
side sees what the other does next.

This is a macOS port of [claude-spawn](https://github.com/nd-/claude-spawn) by Dataetic,
which is Linux only. It adds Terminal.app and iTerm2, and titles each copy after the
session it came from. The Linux code is still here, but this version is only tested on
macOS: on Linux, prefer the original.

Useful when a session is about to take a turn you are not sure about. Spawn it, try the
risky path in the new window, keep the original intact.

Claude Code already knows how to split a conversation: `/branch` moves you into the copy,
`/fork` runs the copy as a background session in its own git worktree. Both leave you
with one terminal in front of you. `/spawn` makes the same split, but the copy opens in a
terminal of its own and you can type in either.

|            | Where the copy runs                | Where you are left           |
|------------|------------------------------------|------------------------------|
| `/branch`  | in place of the original           | in the copy                  |
| `/fork`    | background session, own worktree   | in the original              |
| `/spawn`   | a second terminal window           | in the original, copy beside |

One consequence to keep in mind: `/spawn` sets up no worktree. Both sessions work in the
same directory, so keeping two Claude Codes off the same files is up to you.

## Requirements

- macOS, with Terminal.app, iTerm2 or tmux; or Linux, with a terminal emulator or tmux
- A recent [Claude Code](https://code.claude.com/docs), tested on 2.1.353. If `/spawn` is missing,
  run `claude update`
- `python3`, for `/spawns` and for reading the title `/spawn` gives the copy

## Installation

```
/plugin marketplace add https://github.com/josephhagancreative/claude-spawn-mac.git
/plugin install spawn-mac@spawn-mac
```

Then run `/reload-plugins` or start a new session.

From a local clone, with an absolute path or one starting with `./`:

```
/plugin marketplace add ~/claude-spawn-mac
/plugin install spawn-mac@spawn-mac
```

## Commands

### `/spawn`

Opens the second session. Where it lands depends on the machine, checked in this order:

1. `$CLAUDE_SPAWN_TERMINAL`, when you have set it
2. a tmux window, when the session runs under tmux, which is also what makes this work
   over SSH
3. on macOS, iTerm2 when the session runs in it, Terminal.app otherwise
4. on Linux, `$TERMINAL`, then the first terminal emulator found in `PATH`

The window opens in the current working directory, detached, and with this session's
`CLAUDE_*` variables cleared so the new Claude Code does not mistake itself for a child
process. It prints one line naming the terminal it used and the session the copy was
forked from, so a window that never came is not mistaken for a quiet success.

The copy is titled `[Spawn of]` followed by the title of the original session.

The copy replays the conversation up to and including the `/spawn` that opened it, which
puts a fresh-looking invitation to run it again in front of you. Doing so forks the fork,
and a handful of windows later nothing tells them apart. `/spawns` prints the tree if you
need to untangle one after the fact.

Terminals it knows how to drive: ptyxis, gnome-terminal, kgx, konsole, kitty, ghostty,
alacritty, wezterm, foot, xfce4-terminal, tilix, terminator, blackbox-terminal,
x-terminal-emulator, xterm. Anything else is tried with the usual `-e` convention, so
naming an unlisted one usually works:

```bash
export CLAUDE_SPAWN_TERMINAL=st
```

On macOS, `Terminal` and `iTerm` are accepted too. Set it to `tmux` to always open a tmux
window instead of a new one.

### `/spawns`

Lists what came out of what:

```
/home/you/code/project
  8f3c1a2b  refactor-payment-flow
  142 msg, last active 03 Mar 18:04, on main
     └─ b91d77e0  try-stripe-webhooks
        58 msg, last active 03 Mar 21:37, on webhooks
```

`--all` covers every project instead of the current one, `--json` prints the same data
for a script to read.

Recent versions of Claude Code note in the transcript which session a copy came from, and
`/spawns` reads that from `~/.claude/projects`. For older sessions it rebuilds the link: messages copied into the new
session keep the id of the session they were originally written in. Transcripts older
than that field are matched on their shared opening messages instead, which shows that
two sessions are related without saying which came first. Those appear as
`origin inferred`.

A session shows up only once it has received a first message. A window you opened and
never typed into was never recorded.

## Troubleshooting

Print the command instead of running it:

```bash
CLAUDE_SPAWN_DRY_RUN=1 ./scripts/spawn.sh
```

On macOS, if the terminal refuses to open a window, allow it under System Settings >
Privacy & Security > Automation. iTerm2 support has not been tested yet: reports are
welcome.

On Linux, no display and no tmux means nowhere to open a window: start Claude Code under tmux and
`/spawn` will use a tmux window.

**Two windows instead of one, on Ptyxis.** Not the spawn: Ptyxis restores the windows of
its previous session when it starts from cold, and `/spawn` is what wakes it up. The extra
window holds a plain login shell, in whatever directory that earlier session was in. It
never happens while a Ptyxis window is already open, which is what makes it look random.

```bash
gsettings get org.gnome.Ptyxis restore-session   # true means it will
gsettings set org.gnome.Ptyxis restore-session false
```

Other terminals with a session-restore setting behave the same way.

## Contributing

Bug reports, ideas and pull requests are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md).

## Credits

Based on [claude-spawn](https://github.com/nd-/claude-spawn) by Dataetic, whose commit
history is kept in this repository. The original was itself inspired by
[claude-branch](https://github.com/danielj86/claude-branch).

This is an independent community project, not affiliated with or endorsed by Anthropic.

## License

[MIT](LICENSE), same as the original. The original copyright notice is kept in the license
file.
