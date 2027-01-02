#!/usr/bin/env bash
# test_askpass.sh — stubbed tests for askpass.sh; no dialog is ever shown.
# Version: 1.1.0
# Usage: bash test_askpass.sh
set -u

here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin" "$tmp/nonotify"

cat > "$tmp/bin/uname" <<'S'
#!/bin/sh
echo "$FAKE_OS"
S
cat > "$tmp/bin/zenity" <<'S'
#!/bin/sh
printf '%s\n' "$@" > "$STUB_DIR/args"
printf '%s\n' "${LC_ALL-unset}" > "$STUB_DIR/lc_all"
[ -z "${Z_ERR-}" ] || echo "$Z_ERR" >&2
[ -z "${Z_OUT-}" ] || echo "$Z_OUT"
[ -z "${Z_SLEEP-}" ] || { echo $$ > "$STUB_DIR/pid"; exec sleep "$Z_SLEEP"; }
exit "${Z_RC:-0}"
S
cat > "$tmp/bin/locale" <<'S'
#!/bin/sh
echo "${FAKE_CHARMAP-UTF-8}"
S
cat > "$tmp/bin/osascript" <<'S'
#!/bin/sh
printf '%s\n' "$@" > "$STUB_DIR/args"
cat > "$STUB_DIR/script"
echo "${OSA_OUT-}"
exit "${OSA_RC:-0}"
S
cat > "$tmp/bin/notify-send" <<'S'
#!/bin/sh
printf '%s\n' "$@" > "$STUB_DIR/notify"
S
chmod +x "$tmp/bin/"*
# A PATH without notify-send, holding only what the helper itself calls.
cp "$tmp/bin/uname" "$tmp/bin/zenity" "$tmp/bin/locale" "$tmp/nonotify/"
for tool in ps mktemp grep rm sed; do ln -s "$(command -v "$tool")" "$tmp/nonotify/$tool"; done

fails=0
bash_bin=$(command -v bash)

# run <os> <prompt> [VAR=value...] — sets $rc, $out, $err; stub records land in $tmp.
run() {
  local os=$1 prompt=$2; shift 2
  rm -f "$tmp/args" "$tmp/script" "$tmp/notify" "$tmp/lc_all"
  out=$(env -u SSH_ASKPASS_PROMPT -u ASKPASS_TIMEOUT PATH="$tmp/bin:$PATH" STUB_DIR="$tmp" FAKE_OS="$os" "$@" \
    "$bash_bin" "$here/askpass.sh" "$prompt" 2>"$tmp/err")
  rc=$?
  err=$(cat "$tmp/err")
}

check() { # check <name> <command...>
  local name=$1; shift
  if "$@"; then echo "ok   $name"; else echo "FAIL $name (rc=$rc out=$out)"; fails=$((fails + 1)); fi
}
has() { grep -qxF -- "$1" "$tmp/args" 2>/dev/null; }
hasnt() { ! has "$1"; }

# Baseline behaviour
run Linux "pin:" Z_OUT=s3cret Z_ERR="Gtk-WARNING: noise"
check "linux: secret on stdout" test "$rc:$out" = "0:s3cret"
check "linux: zenity noise stays off stderr" test -z "$err"
run Linux "pin:" Z_RC=5
check "linux: timeout is 5" test "$rc" = 5
run Linux "pin:" Z_RC=1 Z_ERR="Gtk-WARNING: unrelated"
check "linux: cancel is 1" test "$rc" = 1
run Darwin "pin:" OSA_OUT=Ss3cret
check "mac: secret on stdout" test "$rc:$out" = "0:s3cret"

# Issue 3: a display that cannot be opened is not a Cancel
run Linux "pin:" Z_RC=1 Z_ERR="(zenity:9): Gtk-WARNING **: cannot open display: :9"
check "linux: GTK3 unreachable display is 2" test "$rc" = 2
check "linux: unreachable display says why" test -n "$err"
run Linux "pin:" Z_RC=1 Z_ERR="(zenity:9): Gtk-WARNING **: Failed to open display"
check "linux: GTK4 unreachable display is 2" test "$rc" = 2

# Issue 4: the entry label shows the prompt as written
run Linux 'git@my_host \n x:' Z_OUT=s
check "linux: entry escapes underscore and backslash" has '--text=git@my__host \\n x:'
check "linux: entry turns markup off" has --no-markup

# Issue 5: SSH_ASKPASS_PROMPT
run Linux "Allow use of key a_b?" SSH_ASKPASS_PROMPT=confirm
check "linux confirm: yes/no question" has --question
check "linux confirm: no password box" hasnt --entry
check "linux confirm: Cancel has focus" has --default-cancel
check "linux confirm: prompt unescaped, markup off" has "--text=Allow use of key a_b?"
check "linux confirm: markup off" has --no-markup
check "linux confirm: yes is 0 with no output" test "$rc:$out" = "0:"
run Linux "Allow?" SSH_ASKPASS_PROMPT=confirm Z_RC=1
check "linux confirm: no is 1" test "$rc" = 1
run Linux "Allow?" SSH_ASKPASS_PROMPT=confirm Z_RC=1 Z_ERR="cannot open display: :9"
check "linux confirm: unreachable display is 2" test "$rc" = 2

run Linux "Touch your key" SSH_ASKPASS_PROMPT=none
check "linux none: exit 0, no output" test "$rc:$out" = "0:"
check "linux none: no dialog" test ! -e "$tmp/args"
check "linux none: notification carries the prompt" grep -qF "Touch your key" "$tmp/notify"
run Linux "Touch your key" SSH_ASKPASS_PROMPT=none PATH="$tmp/nonotify"
check "linux none without notify-send: info box" has --info
check "linux none without notify-send: no password box" hasnt --entry

run Linux 'key\n\074b' SSH_ASKPASS_PROMPT=none
check "linux none: notification body escapes backslash" grep -qxF 'key\\n\\074b' "$tmp/notify"
run Linux "Touch" SSH_ASKPASS_PROMPT=none PATH="$tmp/nonotify" Z_RC=5
check "linux none box: closing or timing out is 0" test "$rc" = 0
run Linux "Touch" SSH_ASKPASS_PROMPT=none PATH="$tmp/nonotify" Z_RC=1 Z_ERR="cannot open display: :9"
check "linux none box: unreachable display is 2" test "$rc" = 2
run Darwin "Touch" SSH_ASKPASS_PROMPT=none OSA_RC=1
check "mac none: failed notification is 2" test "$rc" = 2

run Darwin "Allow?" SSH_ASKPASS_PROMPT=confirm OSA_OUT=Y
check "mac confirm: yes is 0 with no output" test "$rc:$out" = "0:"
check "mac confirm: no password box" test "$(grep -c 'hidden answer' "$tmp/script")" = 0
check "mac confirm: Cancel is the default button" grep -qF 'default button "Cancel"' "$tmp/script"
run Darwin "Allow?" SSH_ASKPASS_PROMPT=confirm OSA_OUT=C
check "mac confirm: no is 1" test "$rc" = 1
run Darwin "Allow?" SSH_ASKPASS_PROMPT=confirm OSA_OUT=T
check "mac confirm: timeout is 5" test "$rc" = 5
run Darwin "Touch your key" SSH_ASKPASS_PROMPT=none
check "mac none: exit 0, no output" test "$rc:$out" = "0:"
check "mac none: notification, no dialog" grep -q "display notification" "$tmp/script"
check "mac none: no dialog" test "$(grep -c 'display dialog' "$tmp/script")" = 0

run Linux "pin:" Z_RC=255
check "linux: any other zenity failure is 2" test "$rc" = 2
run Linux "Touch" SSH_ASKPASS_PROMPT=none PATH="$tmp/nonotify" Z_RC=255
check "linux none box: a failed box is not success" test "$rc" = 2

# A caller that gives up kills the helper; its dialog must not stay on the desktop.
for kind in "" confirm; do
  rm -f "$tmp/pid"
  env -u ASKPASS_TIMEOUT PATH="$tmp/bin:$PATH" STUB_DIR="$tmp" FAKE_OS=Linux Z_SLEEP=20 SSH_ASKPASS_PROMPT="$kind" \
    "$bash_bin" "$here/askpass.sh" "pin:" >/dev/null 2>&1 &
  helper=$!
  for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$tmp/pid" ] && break; sleep 0.2; done
  dialog=$(cat "$tmp/pid")
  check "linux ${kind:-entry}: the dialog was up before the kill" test -n "$dialog"
  kill "$helper"; wait "$helper" 2>/dev/null
  sleep 0.5
  check "linux ${kind:-entry}: killing the helper closes the dialog" test -z "$(ps -o pid= -p "$dialog")"
  kill "$dialog" 2>/dev/null
done

# zenity reads a leading zero as octal, so the timeout has to arrive in plain decimal.
for pair in 08:8 0120:120; do
  run Linux "pin:" ASKPASS_TIMEOUT="${pair%:*}"
  check "linux: ASKPASS_TIMEOUT=${pair%:*} reaches zenity as ${pair#*:}" has "--timeout=${pair#*:}"
done

# Under the C locale zenity rejects the title's dash and no dialog shows.
lc_all() { cat "$tmp/lc_all" 2>/dev/null; }
run Linux "pin:" FAKE_CHARMAP=ANSI_X3.4-1968 LC_ALL=C
check "linux: the C locale runs zenity under C.UTF-8" test "$(lc_all)" = C.UTF-8
run Linux "pin:" LC_ALL=zh_TW.UTF-8
check "linux: a UTF-8 locale is left alone" test "$(lc_all)" = zh_TW.UTF-8
# Only the C locale is overridden: another charset keeps the encoding its consumer expects.
run Linux "pin:" FAKE_CHARMAP=ISO-8859-1 LC_ALL=de_DE.ISO-8859-1
check "linux: a legacy charset is left alone" test "$(lc_all)" = de_DE.ISO-8859-1

# Without the stderr file an unreachable display would read as Cancel.
printf '#!/bin/sh\nexit 1\n' > "$tmp/bin/mktemp"; chmod +x "$tmp/bin/mktemp"
run Linux "pin:" Z_OUT=s3cret
check "linux: no temp file is 2, no dialog" test "$rc:$out" = "2:"
rm -f "$tmp/bin/mktemp"

echo "failures: $fails"
[ "$fails" = 0 ]
