#!/usr/bin/env bash
#
# claude-spawn: open a second, independent Claude Code session that starts with a
# copy of the current conversation.
#
# Linux only: the new session needs a terminal to live in, and this looks for one
# among the emulators installed on the machine, or opens a tmux window when the
# session already runs under tmux.
#
# Environment:
#   CLAUDE_SPAWN_TERMINAL   terminal to use ("tmux", or the name of a binary)
#   CLAUDE_SPAWN_DRY_RUN    print the command that would run, and stop
#   TERMINAL                consulted before the built-in list

set -euo pipefail

die() {
	printf 'claude-spawn: %s\n' "$*" >&2
	exit 1
}

# Single-quote a string for a POSIX shell. Also survives the GLib command line
# parser used by ptyxis, tilix and xfce4-terminal, which `printf %q` would not:
# its $'...' output is a bashism those parsers do not understand.
quote() {
	local text=${1//\'/\'\\\'\'}
	printf "'%s'" "$text"
}

[ "$(uname -s)" = "Linux" ] ||
	die "this plugin only supports Linux."

command -v claude >/dev/null 2>&1 ||
	die "the 'claude' command is not in PATH."

# ---------------------------------------------------------------------------
# What the new terminal will run
# ---------------------------------------------------------------------------

# Resuming by id pins the fork to this very conversation. Without the id we can
# only ask for the most recent one in this directory, which may well be another.
if [ -n "${CLAUDE_CODE_SESSION_ID:-}" ]; then
	resume="claude --resume $(quote "$CLAUDE_CODE_SESSION_ID") --fork-session"
else
	resume="claude --continue --fork-session"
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

	printf 'claude-spawn: a copy of this session is opening in %s, in %s (forked from %s).\n' \
		"$where" "$PWD" "$origin"
}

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

	setsid "${sanitised[@]}" "$@" >"$output" 2>&1 &
	local pid=$!

	for _ in 1 2 3 4 5; do
		kill -0 "$pid" 2>/dev/null || break
		sleep 0.1
	done

	if ! kill -0 "$pid" 2>/dev/null; then
		wait "$pid" || status=$?
		if [ "$status" -ne 0 ]; then
			printf 'claude-spawn: %s exited with status %d\n' "$1" "$status" >&2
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
