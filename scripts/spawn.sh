#!/usr/bin/env bash
#
# spawn-mac: open a second, independent Claude Code session that starts with a
# copy of the current conversation.
#
# The new session needs a terminal to live in. On Linux this looks for one among the
# emulators installed on the machine; on macOS it asks Terminal.app or iTerm2 for a
# window over AppleScript. Under tmux, either way, it opens a tmux window.
#
# Environment:
#   CLAUDE_SPAWN_TERMINAL   terminal to use ("tmux", the name of a binary, or on
#                           macOS "Terminal" or "iTerm")
#   CLAUDE_SPAWN_DRY_RUN    print the command that would run, and stop
#   TERMINAL                consulted before the built-in list

set -euo pipefail

die() {
	printf 'spawn-mac: %s\n' "$*" >&2
	exit 1
}

# Single-quote a string for a POSIX shell. Also survives the GLib command line
# parser used by ptyxis, tilix and xfce4-terminal, which `printf %q` would not:
# its $'...' output is a bashism those parsers do not understand.
quote() {
	local text=${1//\'/\'\\\'\'}
	printf "'%s'" "$text"
}

platform=$(uname -s)
case "$platform" in
Linux | Darwin) ;;
*) die "this plugin only supports Linux and macOS." ;;
esac

command -v claude >/dev/null 2>&1 ||
	die "the 'claude' command is not in PATH."

# ---------------------------------------------------------------------------
# What the new terminal will run
# ---------------------------------------------------------------------------

# macOS users tend to set PATH in ~/.zshrc, which the `bash -lc` used further down
# never reads. The absolute path works whatever shell ends up running it.
claude_bin=claude
if [ "$platform" = "Darwin" ]; then
	claude_bin=$(quote "$(command -v claude)")
fi

# The title only labels the copy, so failing to read it never stops a spawn. On a Mac
# without the developer tools, python3 is a stub that pops up an installer: skip it.
session_title() {
	command -v python3 >/dev/null 2>&1 || return 0
	if [ "$platform" = "Darwin" ] && [ "$(command -v python3)" = "/usr/bin/python3" ]; then
		xcode-select -p >/dev/null 2>&1 || return 0
	fi
	python3 "$(dirname "${BASH_SOURCE[0]}")/title.py" "$1" 2>/dev/null || true
}

# Resuming by id pins the fork to this very conversation. Without the id we can
# only ask for the most recent one in this directory, which may well be another.
if [ -n "${CLAUDE_CODE_SESSION_ID:-}" ]; then
	resume="$claude_bin --resume $(quote "$CLAUDE_CODE_SESSION_ID") --fork-session"
	title=$(session_title "$CLAUDE_CODE_SESSION_ID")
	# Untitled sessions are named by short id, the way /spawns prints them.
	resume="$resume --name $(quote "[Spawn of] ${title:-${CLAUDE_CODE_SESSION_ID:0:8}}")"
else
	resume="$claude_bin --continue --fork-session"
fi

command_line="cd $(quote "$PWD") && exec $resume"

# A terminal spawned from here inherits this session's environment, and the new
# Claude Code would read it as proof that it is running as a child of the first.
# Terminals contacted over D-Bus start from the session bus environment and are
# unaffected either way.
sanitised=(
	env
	-u CLAUDECODE
	-u CLAUDE_CODE_SESSION_ID
	-u CLAUDE_CODE_CHILD_SESSION
	-u CLAUDE_CODE_ENTRYPOINT
	-u CLAUDE_CODE_EXECPATH
	-u CLAUDE_CODE_MESSAGING_SOCKET
	-u CLAUDE_CODE_MESSAGING_TOKEN
	-u CLAUDE_PID
	-u CLAUDE_PLUGIN_ROOT
)

# ---------------------------------------------------------------------------
# Running it
# ---------------------------------------------------------------------------

# Said on the way out of run(), the one success path all three callers share.
# "opening", not "opened": a detached terminal only proves it did not fail on the
# spot, never that a window reached the screen. Silence used to be the only sign
# of success, which reads exactly like nothing having happened, and invites a
# second run.
announce() {
	local where=${1##*/}
	local origin=${CLAUDE_CODE_SESSION_ID:-the most recent session in this directory}

	case "$where" in
	tmux) where="a tmux window" ;;
	*) where="a $where window" ;;
	esac

	printf 'spawn-mac: a copy of this session is opening in %s, in %s (forked from %s).\n' \
		"$where" "${PWD//[[:cntrl:]]/?}" "$origin"
}

# macOS ships no setsid. nohup is enough there: it only has to outlive this script.
if command -v setsid >/dev/null 2>&1; then
	detach=setsid
else
	detach=nohup
fi

# Terminals differ on whether they return immediately (ptyxis, gnome-terminal,
# which hand the request to a running instance) or stay in the foreground for as
# long as the window is open (kitty, alacritty, xterm). Detaching covers both.
# The brief wait that follows turns an immediate refusal, no display, D-Bus
# blocked by a sandbox, into a visible error instead of a window that never came.
run() {
	if [ -n "${CLAUDE_SPAWN_DRY_RUN:-}" ]; then
		printf '%q ' "$@"
		printf '\n'
		return 0
	fi

	local output status=0
	output=$(mktemp)

	"$detach" "${sanitised[@]}" "$@" >"$output" 2>&1 &
	local pid=$!

	for _ in 1 2 3 4 5; do
		kill -0 "$pid" 2>/dev/null || break
		sleep 0.1
	done

	if ! kill -0 "$pid" 2>/dev/null; then
		wait "$pid" || status=$?
		if [ "$status" -ne 0 ]; then
			printf 'spawn-mac: %s exited with status %d\n' "$1" "$status" >&2
			if [ -s "$output" ]; then
				cat "$output" >&2
			fi
			rm -f "$output"
			return 1
		fi
	fi

	rm -f "$output"
	announce "$1"
	return 0
}

run_in_tmux() {
	command -v tmux >/dev/null 2>&1 || die "tmux is not in PATH."
	run tmux new-window -c "$PWD" -- bash -lc "$command_line"
}

# macOS terminals are applications rather than binaries in PATH, so they are asked
# for a window over AppleScript. Both type what they are given into the user's login
# shell, where a control character in a directory name acts as a keypress, and where
# fish reads backslashes in single quotes differently from bash. So the command goes
# in a private script run by bash, and only its path, always plain characters, is
# typed. When the session ends, the window is left on a usable shell. osascript returns once the
# window exists, so unlike run() this can wait and report its real status.
run_in_app() {
	local app=$1 script output launcher

	case "$app" in
	Terminal)
		script='on run argv
	tell application "Terminal"
		do script (item 1 of argv)
		activate
	end tell
end run'
		;;
	iTerm)
		script='on run argv
	tell application "iTerm"
		set newWindow to (create window with default profile)
		tell current session of newWindow to write text (item 1 of argv)
		activate
	end tell
end run'
		;;
	esac

	if [ -n "${CLAUDE_SPAWN_DRY_RUN:-}" ]; then
		printf '%s: %s\n' "$app" "$command_line"
		return 0
	fi

	# /tmp rather than $TMPDIR, which could itself hold characters a shell acts on.
	launcher=$(mktemp /tmp/spawn-mac.XXXXXXXX) || die "could not create a temporary file."
	# shellcheck disable=SC2016 # $0 is for the launcher to expand.
	printf 'rm -f -- "$0"\n%s\n' "$command_line" >"$launcher"

	if ! output=$("${sanitised[@]}" osascript -e "$script" "/bin/bash $launcher" 2>&1); then
		rm -f "$launcher"
		die "$app refused to open a window: $output
If this mentions authorization, allow it under System Settings > Privacy & Security > Automation."
	fi
	announce "$app"
}

# Each terminal spells "start here, run this" its own way. ARGV is filled rather
# than returned, as a function can only hand back a string.
compose() {
	local binary=$1

	case "${binary##*/}" in
	ptyxis)
		ARGV=("$binary" --new-window -d "$PWD" -x "bash -lc $(quote "$command_line")")
		;;
	gnome-terminal | kgx | blackbox-terminal)
		ARGV=("$binary" --working-directory="$PWD" -- bash -lc "$command_line")
		;;
	konsole)
		ARGV=("$binary" --workdir "$PWD" -e bash -lc "$command_line")
		;;
	kitty)
		ARGV=("$binary" --directory "$PWD" bash -lc "$command_line")
		;;
	ghostty)
		ARGV=("$binary" --working-directory="$PWD" -e bash -lc "$command_line")
		;;
	alacritty)
		ARGV=("$binary" --working-directory "$PWD" -e bash -lc "$command_line")
		;;
	wezterm | wezterm-gui)
		ARGV=("$binary" start --cwd "$PWD" -- bash -lc "$command_line")
		;;
	foot)
		ARGV=("$binary" -D "$PWD" bash -lc "$command_line")
		;;
	xfce4-terminal)
		ARGV=("$binary" --working-directory="$PWD" --command="bash -lc $(quote "$command_line")")
		;;
	tilix)
		ARGV=("$binary" -w "$PWD" -e "bash -lc $(quote "$command_line")")
		;;
	terminator)
		ARGV=("$binary" --working-directory="$PWD" -x bash -lc "$command_line")
		;;
	*)
		# st, urxvt, x-terminal-emulator and the rest of the -e crowd. None of
		# them take a working directory, but the command starts with a cd.
		ARGV=("$binary" -e bash -lc "$command_line")
		;;
	esac
}

# Roughly ordered by how many desktops ship them as the default.
KNOWN_TERMINALS=(
	ptyxis
	gnome-terminal
	kgx
	konsole
	kitty
	ghostty
	alacritty
	wezterm
	foot
	xfce4-terminal
	tilix
	terminator
	blackbox-terminal
	x-terminal-emulator
	xterm
)

# 127 means "not installed, keep looking". Any other failure is worth showing:
# the terminal exists and refused, and trying the next one would hide that.
try_terminal() {
	local binary=$1
	command -v "$binary" >/dev/null 2>&1 || return 127
	compose "$binary"
	run "${ARGV[@]}"
}

# ---------------------------------------------------------------------------
# Choosing where to open
# ---------------------------------------------------------------------------

if [ -n "${CLAUDE_SPAWN_TERMINAL:-}" ]; then
	if [ "$CLAUDE_SPAWN_TERMINAL" = "tmux" ]; then
		run_in_tmux
		exit 0
	fi
	if [ "$platform" = "Darwin" ]; then
		case "$CLAUDE_SPAWN_TERMINAL" in
		Terminal | Terminal.app | Apple_Terminal)
			run_in_app Terminal
			exit 0
			;;
		iTerm | iTerm2 | iTerm.app)
			run_in_app iTerm
			exit 0
			;;
		esac
	fi
	command -v "$CLAUDE_SPAWN_TERMINAL" >/dev/null 2>&1 ||
		die "CLAUDE_SPAWN_TERMINAL names '$CLAUDE_SPAWN_TERMINAL', which is not in PATH."
	compose "$CLAUDE_SPAWN_TERMINAL"
	run "${ARGV[@]}"
	exit 0
fi

# Under tmux, a window costs nothing and works where no display exists at all,
# over SSH for instance.
if [ -n "${TMUX:-}" ]; then
	run_in_tmux
	exit 0
fi

# Every Mac has Terminal.app, so there is nothing to search for: use iTerm2 when the
# session is already in it, Terminal.app otherwise.
if [ "$platform" = "Darwin" ]; then
	case "${TERM_PROGRAM:-}" in
	iTerm.app) run_in_app iTerm ;;
	*) run_in_app Terminal ;;
	esac
	exit 0
fi

if [ -z "${WAYLAND_DISPLAY:-}" ] && [ -z "${DISPLAY:-}" ]; then
	die "no display to open a window on (WAYLAND_DISPLAY and DISPLAY are both empty).
Run Claude Code under tmux and the session will be spawned in a tmux window."
fi

for terminal in ${TERMINAL:+"$TERMINAL"} "${KNOWN_TERMINALS[@]}"; do
	status=0
	try_terminal "$terminal" || status=$?
	if [ "$status" -eq 0 ]; then
		exit 0
	elif [ "$status" -ne 127 ]; then
		exit "$status"
	fi
done

die "no terminal emulator found in PATH.
Tried: ${KNOWN_TERMINALS[*]}.
Point CLAUDE_SPAWN_TERMINAL at the one you use, or run under tmux."
