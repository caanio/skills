#!/usr/bin/env bash
# askpass.sh — askpass helper: ask the desktop user for a secret in a GUI dialog.
# Version: 1.1.1
# Usage: askpass.sh [prompt]   (sudo -A, ssh and git pass their prompt as argv[1])
# Backend: osascript on macOS, zenity on Linux (X11, or Wayland through XWayland).
# Output: the secret on stdout and nowhere else — it never enters the calling agent's transcript.
# SSH_ASKPASS_PROMPT (set by OpenSSH): confirm = OK/Cancel box, exit status is the answer, no output;
#                                      none = notice only, exit 0.
# Exit: 0 = secret entered or confirmed; 1 = cancelled; 5 = timed out;
#       2 = no dialog could be shown, or ASKPASS_TIMEOUT is not 1-86400.
# Env (all optional): ASKPASS_TITLE (default "Claude Code"), ASKPASS_TIMEOUT (seconds, default 120),
#                     ASKPASS_DISPLAY (Linux only, default :1).
set -u

prompt="${1:-Password:}"
kind="${SSH_ASKPASS_PROMPT:-}"
# The caller writes the prompt and may set the title, so the requesting program is appended here,
# where the user can check it against the command they were told about.
requester=$(ps -o comm= -p "$PPID" 2>/dev/null)
title="${ASKPASS_TITLE:-Claude Code} — requested by ${requester##*/}"
timeout="${ASKPASS_TIMEOUT:-120}"
# A malformed value would fail inside the dialog tool and read as a Cancel.
case "$timeout" in
  ''|*[!0-9]*) timeout=0 ;;
esac
# Past a day the value only risks overflowing the dialog tool's integer.
if [ "${#timeout}" -gt 5 ] || [ "$((10#$timeout))" -le 0 ] || [ "$((10#$timeout))" -gt 86400 ]; then
  echo "askpass: ASKPASS_TIMEOUT must be an integer from 1 to 86400 seconds" >&2; exit 2
fi
# zenity parses its options as C integers, where a leading zero means octal.
timeout=$((10#$timeout))

# Runs zenity and exits. zenity exits 5 on timeout, and 1 both on Cancel and when it cannot open the display;
# only its stderr tells them apart. That stderr goes to a file: GTK warnings must not reach the consumer.
# zenity writes the secret straight to the helper's stdout; the file never sees it.
run_zenity() {
  local errfile pid rc
  errfile=$(mktemp 2>/dev/null) || { echo "askpass: cannot create a temp file" >&2; exit 2; }
  zenity "$@" 2>"$errfile" &
  pid=$!
  # A caller that gives up (ssh, sudo, a tool timeout) kills the helper; take the dialog down with it.
  trap 'kill "$pid" 2>/dev/null; rm -f "$errfile"; exit 2' HUP INT TERM
  wait "$pid"; rc=$?
  if [ "$rc" != 0 ] && grep -qE 'cannot open display|Failed to open display' "$errfile"; then
    echo "askpass: zenity could not open display $DISPLAY (set ASKPASS_DISPLAY, check XAUTHORITY)" >&2
    rc=2
  fi
  case "$rc" in
    0|1|2|5) ;;
    *) echo "askpass: zenity failed with exit $rc" >&2; rc=2 ;;
  esac
  # A notice asks nothing, so closing it or letting it time out is no failure.
  [ "$kind" = none ] && [ "$rc" != 2 ] && rc=0
  rm -f "$errfile"
  exit "$rc"
}

case "$(uname -s)" in
  Darwin)
    command -v osascript >/dev/null 2>&1 || { echo "askpass: osascript not found" >&2; exit 2; }
    # Dialog noise on stderr must never reach the consumer; stdout carries the secret alone.
    exec 2>/dev/null
    if [ "$kind" = none ]; then
      # A notice asks nothing, and ssh is waiting on the user elsewhere (a FIDO touch).
      osascript - "$prompt" "$title" <<'APPLESCRIPT' || exit 2
on run argv
  display notification (item 1 of argv) with title (item 2 of argv)
end run
APPLESCRIPT
      exit 0
    fi
    if [ "$kind" = confirm ]; then
      # Cancel is the default so a keystroke already in flight approves nothing.
      out=$(osascript - "$prompt" "$title" "$timeout" <<'APPLESCRIPT'
on run argv
  set {thePrompt, theTitle, theTimeout} to {item 1 of argv, item 2 of argv, (item 3 of argv) as integer}
  activate
  try
    set r to display dialog thePrompt with title theTitle buttons {"Cancel", "OK"} default button "Cancel" cancel button "Cancel" giving up after theTimeout
  on error number -128
    return "C"
  end try
  if gave up of r then return "T"
  return "Y"
end run
APPLESCRIPT
      ) || exit 2
      case "$out" in
        Y) exit 0 ;;
        C) exit 1 ;;
        T) exit 5 ;;
        *) exit 2 ;;
      esac
    fi
    # The prompt travels as argv, never spliced into the script source: an ssh prompt carries a
    # host name the remote side controls. Every result is prefixed so no outcome can pass for a secret.
    out=$(osascript - "$prompt" "$title" "$timeout" <<'APPLESCRIPT'
on run argv
  set {thePrompt, theTitle, theTimeout} to {item 1 of argv, item 2 of argv, (item 3 of argv) as integer}
  activate
  try
    set r to display dialog thePrompt with title theTitle default answer "" with hidden answer giving up after theTimeout
  on error number -128
    return "C"
  end try
  if gave up of r then return "T"
  return "S" & text returned of r
end run
APPLESCRIPT
    ) || exit 2   # Cancel is caught above, so a failure here means no dialog could be shown
    case "$out" in
      S*) printf '%s\n' "${out#S}"; exit 0 ;;
      C)  exit 1 ;;
      T)  exit 5 ;;
      *)  exit 2 ;;
    esac
    ;;
  *)
    command -v zenity >/dev/null 2>&1 || { echo "askpass: zenity not found" >&2; exit 2; }
    # The agent's shell usually has no DISPLAY; fall back to the X11 session.
    export DISPLAY="${ASKPASS_DISPLAY:-${DISPLAY:-:1}}"
    export XAUTHORITY="${XAUTHORITY:-$HOME/.Xauthority}"
    # Under the C or POSIX locale zenity fails on the title's non-ASCII dash, and no dialog shows.
    # Other charsets are left alone, so one that works (ISO-8859-1) keeps its password encoding.
    [ "$(locale charmap 2>/dev/null)" != ANSI_X3.4-1968 ] || export LC_ALL=C.UTF-8
    if [ "$kind" = none ]; then
      # notify-send reads backslash escapes in the body, and notification servers may read it as markup.
      body=$(printf '%s' "$prompt" | sed 's/\\/\\\\/g; s/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g')
      command -v notify-send >/dev/null 2>&1 && notify-send -- "$title" "$body" >/dev/null 2>&1 && exit 0
      # No way to notify: a box. ssh closes it by killing this process.
      run_zenity --info --no-markup --title="$title" --text="$prompt" --timeout="$timeout" >/dev/null
    fi
    if [ "$kind" = confirm ]; then
      run_zenity --question --no-markup --default-cancel --title="$title" --text="$prompt" --timeout="$timeout"
    fi
    # The entry label ignores markup but reads backslash escapes and eats "_" as a mnemonic,
    # so a host name in the prompt would show differently from the one being asked about.
    label=${prompt//\\/\\\\}
    label=${label//_/__}
    run_zenity --entry --hide-text --no-markup --title="$title" --text="$label" --timeout="$timeout"
    ;;
esac
