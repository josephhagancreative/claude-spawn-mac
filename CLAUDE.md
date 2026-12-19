# CLAUDE.md

Guidance for Claude Code when working in this repository. `README.md` is the user-facing
documentation and the reference for behaviour and options: do not duplicate it here.

## What this is

A Claude Code plugin, for Linux and macOS, that opens the current session a second time in another
terminal. The copy starts from a fork of the conversation and both sessions stay usable. Two
commands, three scripts, no build step and no dependencies beyond `bash` and `python3`.

| Path                              | Role                                                                |
|-----------------------------------|---------------------------------------------------------------------|
| `hooks/register.ts`               | registers `/spawn` and `/spawns`, runs the scripts                  |
| `hooks/register.test.ts`          | its tests, run with `claude plugin test .`                          |
| `scripts/spawn.sh`                | opens the terminal and starts `claude --resume <id> --fork-session` |
| `scripts/title.py`                | prints the title of a session, for `spawn.sh` to name the copy      |
| `scripts/spawns.py`               | rebuilds the tree of which session came out of which                |
| `.claude-plugin/plugin.json`      | plugin name and version                                             |
| `.claude-plugin/marketplace.json` | this repo doubles as its own marketplace                            |

Derived from [claude-spawn](https://github.com/nd-/claude-spawn), MIT. Keep the original
copyright line in `LICENSE` and the credit in `README.md`.

## The commands

`hooks/register.ts` registers both commands and runs the scripts itself, with no model turn. Files
in `commands/` would work too, but Claude Code lists those as `/spawn-mac:spawn`; do not bring them
back, or each command shows up twice. Arguments reach the scripts as a list, never through a shell,
and `/spawns` only accepts the options it knows.

## spawn.sh

Structure worth knowing before editing:

- `die()` writes to **stderr** and exits 1; `announce()` writes one line to **stdout** on
  success. It is shown to the user as it is, so keep that line single, factual and stable
  in shape.
- `run_in_app()` is the macOS path: it asks Terminal.app or iTerm2 for a window over
  AppleScript, waits for the real status, and calls `announce` itself. The text is typed into an unknown
  shell, so only the path of a temporary launcher is ever sent: never put a title, a directory
  or anything else variable in it.
- It all has to run on bash 3.2, the version macOS ships.
- `run()` is the one success path of the three other callers (`run_in_tmux`, the
  `CLAUDE_SPAWN_TERMINAL` branch, the `try_terminal` loop), which is why `announce` is called
  there rather than in each. It detaches with `setsid` (`nohup` on macOS, which has none), then waits 0.5s so an immediate refusal
  (no display, D-Bus blocked) surfaces as an error instead of a window that never came. It
  cannot confirm more than that, hence "opening" rather than "opened".
- `try_terminal()` returns **127 for "not installed, keep looking"**. Any other non-zero status
  stops the loop: the terminal exists and refused, and hiding that behind the next candidate
  would be worse than failing.
- `compose()` holds one line per terminal because each spells "start here, run this"
  differently. Unknown binaries fall through to the `-e` convention.
- `quote()` exists because `printf %q` emits `$'…'`, which the GLib command line parser used by
  ptyxis, tilix and xfce4-terminal does not understand.
- The `sanitised` array clears the `CLAUDE_*` variables so the new session does not read itself
  as a child of this one. Terminals reached over D-Bus start from the session bus environment
  and are unaffected either way.
- `CLAUDE_CODE_SESSION_ID` pins the fork to this exact conversation. Without it the script
  falls back to `claude --continue`, which is the most recent session in the directory and
  usually but not always the same one.

## spawns.py

The link is read from the transcripts in `~/.claude/projects`, best evidence first:

1. a `derived-from` entry carrying the session's own id names the origin. It is undocumented, so
   keep the fallbacks;
2. replayed messages keep the `session_id` of the session they were written in, which is
   conclusive too;
3. otherwise, two transcripts opening on the same message ids are related, but the direction is
   a guess. Those links print as `origin inferred`.

Recorded links are resolved for every session before any inference runs, so a guess can never
contradict something the transcripts state.

## Testing changes

Exercise the paths without opening windows. Opening real ones repeatedly is how this repository
ended up with six terminals on screen in fifteen minutes.

```bash
CLAUDE_SPAWN_DRY_RUN=1 ./scripts/spawn.sh                    # prints the command, no announce
CLAUDE_SPAWN_TERMINAL=tmux CLAUDE_SPAWN_DRY_RUN=1 ./scripts/spawn.sh
CLAUDE_SPAWN_TERMINAL=true ./scripts/spawn.sh                # real run(), fake terminal, real announce
CLAUDE_SPAWN_TERMINAL=nexistepas ./scripts/spawn.sh          # die(), exit 1, no announce
bash -n ./scripts/spawn.sh && shellcheck ./scripts/spawn.sh
```

`CLAUDE_SPAWN_TERMINAL=true` is the useful one: `/usr/bin/true` exits 0 immediately, so
`run()` takes its success path and prints the real line, with nothing on screen.

`claude plugin validate .` and `claude plugin test .` cover the hooks module. A change to it takes
effect after `/reload-plugins` or in a new session.

## Releasing

`/plugin update` compares version numbers, not commits. A fix that is pushed without a version
bump will not reach anyone.

1. bump `version` in **both** `.claude-plugin/plugin.json` and
   `.claude-plugin/marketplace.json`, they are separate strings;
2. `chore: release X.Y.Z`;
3. annotated tag `vX.Y.Z`, pushed with `git push --follow-tags`.

The installed copy lives in `~/.claude/plugins/cache/spawn-mac/spawn-mac/<version>/`
and the directory name carries the version, so hard-coded paths to it break on every release.
Editing that copy is fine for a quick local test and is overwritten by the next update.

## Conventions

- Commit messages in **English**, conventional prefixes (`feat:`, `fix:`, `docs:`,
  `refactor:`, `chore:`), title only unless the body says something the diff cannot. Never
  `Co-Authored-By`.
- Prose in the scripts and the README explains **why**, not what the next line does. Match that
  when adding to either.
- Never commit or push without being asked.

## Things already established, do not re-investigate

- **An extra bare terminal window on Ptyxis is not this plugin.** Ptyxis restores its previous
  session on a cold start (`gsettings get org.gnome.Ptyxis restore-session`), and
  `/spawn` is merely what wakes it up. Documented under Troubleshooting in the README.
- **`--new-window` together with `-x` opens one window, not two**, tested warm and with
  `-s`. It is redundant but harmless.
- **The JetBrains MCP terminal cannot host a spawned session.** `execute_terminal_command`
  runs without a TTY on stdin or stdout, so Claude Code starts non-interactive and exits with
  "No deferred tool marker found in the resumed session". There is no tab-in-the-IDE variant of
  `/spawn` to build, and no CLI on the JetBrains side to build it with.
