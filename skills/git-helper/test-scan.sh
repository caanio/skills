#!/bin/bash
# test-scan.sh 1.2.0 — tests for scan.sh and for the commit commands SKILL.md and WORKTREE.md spell;
# needs bash, git, grep and the POSIX tools scan.sh itself uses.
# Usage: bash test-scan.sh    (exit 0 = every case passed)
# Every sample that should hit is assembled at run time from pieces, so this file scanned by
# scan.sh holds no line that reads as a credential.

HERE=$(cd "$(dirname "$0")" && pwd) || exit 2
S="$HERE/scan.sh"
[ -f "$S" ] || { echo "FAIL: scan.sh not found next to test-scan.sh"; exit 2; }
W=$(mktemp -d "${TMPDIR:-/tmp}/test-scan.XXXXXX") || exit 2
trap 'rm -rf "$W"' EXIT

npass=0
nfail=0
ok() { npass=$((npass + 1)); echo "[OK] $1"; }
bad() { nfail=$((nfail + 1)); echo "[FAIL] $1"; }
rep() { REP=''; _k=$2; while [ "$_k" -gt 0 ]; do REP="$REP$1"; _k=$((_k - 1)); done; }

# one_line <tier A|C|B|none> <reason> <label> <line>: scan the line with --text and check tier and reason
one_line() {
  printf '%s\n' "$4" > "$W/one"
  out=$(bash "$S" --text --file "$W/one")
  rc=$?
  last=$(printf '%s\n' "$out" | tail -1)
  first=$(printf '%s\n' "$out" | head -1)
  case $1 in
    A) want=20 ;;
    C) want=10 ;;
    *) want=0 ;;
  esac
  if [ "$rc" -ne "$want" ]; then bad "$3: exit $rc, want $want ($first)"; return; fi
  case $1 in
    A|C)
      case $first in
        "$1	$2	"*) ok "$3" ;;
        *) bad "$3: got '$first', want $1/$2" ;;
      esac ;;
    B)
      if [ "$last" = "summary: A=0 C=0 B=1" ]; then ok "$3"; else bad "$3: got '$last', want B=1"; fi ;;
    none)
      if [ "$last" = "summary: A=0 C=0 B=0" ]; then ok "$3"; else bad "$3: got '$last', want no candidate"; fi ;;
  esac
}

# ---- A: always ask ----
rep a 24
g1='gh'
one_line A token "GitHub classic token" "x = ${g1}p_${REP}"
rep 7 8
a1='AK'
one_line A token "AWS key id" "id ${a1}IA${REP}QRSTUVWX"
h1='Authorization: Ba'
h2='sic dXNlcjpwYXNz'
one_line A token "HTTP basic header, capital B" "${h1}${h2}MTIz"
b1='bas'
one_line A token "basic value ending in =" "${b1}ic abcdefgh="
one_line A token "basic value with digits" "${b1}ic ab12cd34"
one_line B cleared "basic, then a capitalised word" "Basic Authentication is enabled"
rep b 12
e1='ey'
one_line A token "JWT after a bearer word" "Bearer ${e1}J${REP}.x"
rep c 24
g2='GH'
one_line A token "token prefix in capitals" "${g2}P_${REP}"
u1='https:'
one_line A urlcred "credentials in a URL" "${u1}//user:pw@host/x"
rep A 20
k1='ssh-'
one_line A keymat "SSH public key" "${k1}rsa ${REP}"
m1='MD'
one_line A keymat "MD5 host key, capital hex" "${m1}5:AB:CD:EF:01:23:45:67:89:AB:CD:EF:01:23:45:67:89"
o1='was'
one_line A origin "origin note, English" "the value ${o1} real"
o2='真'
one_line A origin "origin note, Chinese" "${o2}實座標已替換"
o3='Real'
one_line A origin "origin note, capital R" "${o3} value replaced"
pm='-----BEG'
one_line A keymat "PEM private key header" "${pm}IN OPENSSH PRIVATE KEY-----"
rep 7 16
a2='AS'
one_line A token "AWS temporary key id" "id ${a2}IA${REP}"
rep q 20
gl='glp'
one_line A token "GitLab token" "${gl}at-${REP}"
lv='_live_'
one_line A token "live payment key" "STRIPE_KEY=sk${lv}${REP}"
rep x 420
rep2=$REP
rep 7 16
one_line A token "credential past column 400" "${rep2} ${a1}IA${REP}"

# ---- A closes: a closing keyword before an issue reference, in a message ----
n1='#12'
c1='fix'
for c in "fix: $n1 crash" "docs: Fix $n1 review findings" "Fixes: $n1" "CLOSES $n1" "Resolved $n1." \
  "fixes owner/repo$n1" "(closes $n1)" "Fixes [$n1]" "Closing issue $n1" "Implements $n1" "$c1 https://host/o/r/issues/12"; do
  one_line A closes "closes: $c" "$c"
done
for c in "Refs $n1" "fix: Handle $n1 crash" "docs: Reword step 4 for $n1" "prefix $n1" "fix 12 typos" "fix C$n1 warnings"; do
  one_line none cleared "closes nothing: $c" "$c"
done
s1='password'
printf '%s\n' "$c1 $n1: set $s1 = Zq81mmxx" > "$W/both"
out=$(bash "$S" --text --file "$W/both")
case $out in
  *"A	closes	"*"C	kw-value	"*"summary: A=1 C=1 B=0") ok "a closing keyword does not hide a secret on its line" ;;
  *) bad "closing keyword and secret on one line: $out" ;;
esac
printf 'caf\351%ses %s\n' "$c1" "$n1" > "$W/bad8"
out=$(bash "$S" --text --file "$W/bad8" | tail -1)
if [ "$out" = "summary: A=1 C=0 B=0" ]; then ok "a closing keyword after an invalid UTF-8 byte is flagged"; else bad "closing keyword after an invalid byte: $out"; fi
{
  echo "diff --git a/x.md b/x.md"
  echo "--- a/x.md"
  echo "+++ b/x.md"
  echo "@@ -0,0 +1 @@"
  echo "+Fixes $n1"
} > "$W/dc"
out=$(bash "$S" --file "$W/dc")
if [ "$out" = "summary: A=0 C=0 B=0" ]; then ok "a diff line with a closing keyword is not flagged"; else bad "closing keyword in a diff: $out"; fi

# ---- C: judge ----
pw='db_password'
one_line C kw-value "keyword and value past column 400" "{\"a\":\"${rep2}\",\"${pw}\":\"Zq81mm\"}"
# The judge rules on the printed row alone, so a hit past column 400 must reach it.
case $first in
  *Zq81mm*) ok "C row past column 400 prints the value" ;;
  *) bad "C row past column 400 prints the value: row cut before the hit" ;;
esac
skp='s''k-'
one_line B cleared "unanchored old-filter token form is a candidate" "x = a${skp}abcdefghijklmnopqrstu"
hw='real wo'
one_line C pii-word "home word past column 400" "{\"a\":\"${rep2}\",\"n\":\"${hw}rk address\"}"
one_line C pii-word "workplace wording" "the ${hw}rk address is here"
one_line B cleared "real work in prose" "the ${hw}rk is in the parser"
sp='PASSWORD'
one_line C kw-value "SQL password call" "SET ${sp} FOR 'u'@'%' = ${sp}('Zq81mm&x');"
one_line C kw-value "SQL identified by" "CREATE USER 'u'@'%' IDENTIFIED BY 'dummyPw1';"
one_line C kw-value "SQL identified with plugin by" "ALTER USER 'u' IDENTIFIED WITH mysql_native_password BY 'dummyPw1';"
p1='pass'
one_line C passassign "pass assignment" "${p1}=hunter2"
d1='25.'
d2='121.'
one_line C decimal "coordinate pair" "${d1}033120, ${d2}564400"
w1='住'
one_line C pii-word "home word" "${w1}家地址"
w2='real'
one_line C pii-word "real plus home" "${w2} home here"
v1='api_key'
one_line C kw-value "keyword = literal" "${v1} = \"zq81\""
v2='PASS'
one_line C kw-value "env array assignment" "\$_ENV['DB_${v2}WORD'] = 'x9y8'"
one_line C kw-value "define with a literal" "define('DB_${v2}WORD', 'x9y8')"
v3='password'
one_line C kw-value "yaml colon value" "${v3}: x9y8"
v4='api_key'
one_line C kw-value "python literal" "${v4} = \"x9y8\""
v5='token'
one_line C kw-value "keyword, space, mixed value" "${v5} ab12cd34ef"
v6='--to'
one_line C kw-value "command-line flag" "run ${v6}ken=abc"
v7='Bearer'
one_line C kw-value "bearer with a mixed value" "${v7} abcdefgh1"
rep b 23
v8='token'
one_line C kw-opaque "keyword and an opaque run" "${v8} is set in the ${REP}9"
rep b 22
one_line B cleared "opaque run one short of 24" "${v8} is set in the ${REP}9"
rep b 30
one_line B cleared "long run of letters only" "${v8} is set in the ${REP}"
v9='password'
one_line C kw-value "quoted value opening with \$" "${v9} = \"\$Up3rS3cret!\""
one_line C kw-value "value opening with {" "${v9}: {noop}Hunter2xyz"
one_line C kw-value "full-width colon" "${v9}：Hunter2xyz9"
one_line C kw-value "keyword, two words, value" "the ${v9} is Tr0ub4dor&3"

# ---- B: cleared by rule ----
one_line B cleared "token in prose" "rotate the token weekly"
one_line B cleared "secret in prose" "keep the secret out of logs"
t3='$tok'
one_line B cleared "variable assignment" "${t3}en = \$this->get();"
t4='pass'
one_line B cleared "placeholder literal" "${t4}word = \"<redacted>\""
one_line B cleared "Chinese real-sample prose" "用真實樣本量測"
one_line B cleared "real worktree" "a real worktree run"
one_line B cleared "auth scheme then a plain word" "use basic authentication here"
one_line B cleared "bearer then plain words" "Bearer tokens are passed along"
one_line none cleared "no candidate at all" "hello world"

# ---- a value beside a token count or a dated folder reaches the judge or the user ----
tk='token'
n5='53,559'
v10='Zq81mmxx'
one_line C kw-value "count, then a mixed value" "$n5 $tk = 10$v10"
one_line C kw-value "count, then a sum opening a mixed value" "$n5 $tk = 12+$v10/Qw"
one_line C kw-value "count, then a hyphenated value" "$n5 $tk = 12-$v10"
one_line C kw-value "count, then a bare 8-digit value" "$n5 $tk = 48291377"
one_line C kw-value "count, then a bare PIN" "$n5 $tk = 4829"
one_line C kw-value "count, then a quoted value" "$n5 $tk: \"$v10\""
one_line C kw-value "count and a real value on one line" "$n5 $tk = 10 個,$tk = $v10"
one_line C kw-value "count and a real value of another keyword" "$n5 $tk = 10 個, password = $v10"
one_line C kw-value "count phrase repeated as a value prefix" "1,000 $tk = 5 個 1,000 $tk = 5$v10"
rep x 420
one_line C kw-value "count first, value past column 400" "$n5 $tk = 10 個 ${REP} $tk = $v10"
one_line C kw-value "an identifier before the assignment" "$n5 api_$tk = 10 個"
one_line C kw-value "no count before the keyword" "$tk = 482913"
one_line C kw-value "no count before the keyword, short value" "the $tk: 4829 works"
rep 4 9
one_line C kw-value "version number is no count" "v2.5 $tk = ${REP}"
rep 0123456789abcdef 2
one_line C kw-opaque "path keyword, then a hex segment" "see /srv/app/$tk/${REP}"
one_line C kw-opaque "path keyword beside another opaque run" "see ~/tasks/20260101-$tk-001/ then Zq81mmxxZq81mmxxZq81mmxx9"
one_line C kw-opaque "keyword outside a base64 run with a slash" "the $tk for that one box is Ab3dEf/Gh1jKl/Mn0pQr/St2uVw"
rep 7 30
one_line C kw-opaque "path keyword, long digit segment" "see srv/app/20260101-$tk-note/${REP}a1/x"
one_line C kw-opaque "path keyword, all-digit secret segment" "see /srv/app/logs/$tk/${REP}/a1"

# Shapes that slipped through a regex exemption once tried in scan.sh: each must still stop.
otp='482 913'
pwk='password'
kk='key'
one_line C kw-value "validity time, then a grouped PIN" "OTP valid 5m $tk: $otp"
one_line C kw-value "spaced unit, then a grouped PIN" "expires in 10 m $tk = $otp"
one_line C kw-value "count, then a grouped PIN" "quota 5k $tk: $otp"
one_line C kw-value "count, small number, then a mixed value" "quota 5k $tk: 1 $v10"
one_line C kw-value "count, number, then words" "5k $tk: 123 correct horse battery"
one_line C kw-value "count, second separator" "1,000 $tk = 5 = $v10"
one_line C kw-value "another keyword assigned a count phrase" "${pwk}=5k $tk: 5 x"
one_line C kw-opaque "reset link with a numeric code" "https://example.com/${pwk}/reset/48291377/aaaaaaaaaa"
one_line C kw-opaque "link with the keyword as its own segment" "curl https://example.com/reset/$tk/48291377/confirm"
one_line C kw-opaque "key id after a keyword segment" "srv/api-${kk}/4829-1377-5521-9043"
one_line C kw-opaque "word passphrase after a keyword segment" "see vault/$tk/correct-horse-battery-staple-7/x"
one_line C kw-opaque "dated folder, then a long number" "see srv/tasks/20260101-$tk-001/48291377"
one_line C kw-opaque "dated folder behind a double slash" "see https://example.com/tasks/20260101-$tk-001/482-913/"

one_line C kw-value "counter, then a mixed value" "quota 5k $tk: 5 個 $v10"
one_line C kw-value "counter, then a grouped PIN" "額度 5k ${tk}：1 次 $otp"
one_line C kw-value "counter, then a quoted value" "5k $tk = 5 個 = \"$v10\""
one_line C kw-value "count plus a mixed value" "quota 5k $tk: 1 + $v10"
one_line C kw-value "count plus a number" "quota 5k $tk: 482 + 913"
one_line C kw-value "the same phrase twice, a PIN after the first" "quota 5k $tk: $otp / 5k $tk: 482"
one_line C kw-value "the same phrase twice, a value after the first" "quota 5k $tk: 5 $v10, total 5k $tk: 5"
one_line C kw-opaque "keyword split by a slash" "vault/access/${kk}/482-913-552-190-377"
one_line C kw-opaque "split keyword beside a dated folder" "srv/api/key/20260101-$tk-note/482-913"
one_line C kw-opaque "link into a dated folder" "https://example.com/reset/20260101-$tk-482/x-aaaaaaaaaa"
one_line C kw-opaque "eight digits that are no date" "srv/app/20481377-${pwk}/aaaaaaaaaaaa/x"

one_line C kw-value "counter, then a PIN in pairs" "rules weigh 12k ${tk}s: 100 個 pin 12 34 56"

one_line C kw-value "counter, then a value split by hyphens" "quota 5k ${tk}: 5 個 Zq81-mmxx-Qw77"
one_line C kw-value "counter, then an upper-case key split by hyphens" "quota 5k $tk = 5 個 AB12-CD34-EF56"
one_line C kw-value "counter, then a PIN split by a tab" "額度 5k ${tk}：1 次 482"$'\t'"913"

# Shapes a judge-policy exception answered safe: the scanner must keep handing them to the judge.
hb='hunterbattery'
sw='secret'
one_line C kw-value "count, then a plain word" "$n5 $tk = 10 個 $hb"
one_line C kw-value "thousands-separated number after the keyword" "$tk: 482,913"
one_line C kw-opaque "plain word inside a dated folder name" "srv/backup/20260101-$sw-$hb/config"

# ---- modes and options ----
rep a 24
t1='gh'
{
  echo "diff --git a/x.txt b/x.txt"
  echo "--- a/x.txt"
  echo "+++ b/x.txt"
  echo "@@ -1,2 +1,2 @@"
  echo "-old ${t1}p_${REP}"
  echo "+new ${t1}o_${REP}"
  echo " context ${t1}u_${REP}"
} > "$W/d1"
out=$(bash "$S" --file "$W/d1")
rc=$?
case $out in
  "A	token	x.txt	new "*"summary: A=1 C=0 B=0") [ "$rc" -eq 20 ] && ok "diff mode: added line only, file name kept" || bad "diff mode exit $rc" ;;
  *) bad "diff mode: got '$out'" ;;
esac

out=$(bash "$S" < "$W/d1")
rc=$?
[ "$rc" -eq 20 ] && ok "diff mode from stdin" || bad "diff mode from stdin: exit $rc"

{
  echo "diff --git \"a/x y.txt\" \"b/x y.txt\""
  echo "+++ \"b/x y.txt\""
  echo "@@ -0,0 +1 @@"
  echo "+new ${t1}o_${REP}"
} > "$W/d2"
out=$(bash "$S" --file "$W/d2")
case $out in
  "A	token	x y.txt	new "*) ok "diff mode: quoted file name unquoted" ;;
  *) bad "quoted file name: got '$out'" ;;
esac

printf 'plain line one\nplain line two\n' > "$W/plain"
bash "$S" --file "$W/plain" > /dev/null 2>&1
rc=$?
[ "$rc" -eq 2 ] && ok "diff mode on non-diff input fails" || bad "diff mode on non-diff input: exit $rc"

bash "$S" < /dev/null > /dev/null 2>&1
rc=$?
[ "$rc" -eq 2 ] && ok "diff mode on empty input fails" || bad "diff mode on empty input: exit $rc"

{
  echo "diff --git a/x.txt b/x.txt"
  printf '\033[1m+++ b/x.txt\033[m\n'
  printf '\033[36m@@ -0,0 +1 @@\033[m\n'
  printf '\033[32m+%sp_%s\033[m\n' "$t1" "$REP"
} > "$W/color"
bash "$S" --file "$W/color" > /dev/null 2>&1
rc=$?
[ "$rc" -eq 2 ] && ok "coloured diff fails" || bad "coloured diff: exit $rc"

cp "$W/d1" "$W/same"
bash "$S" --file "$W/same" --cleared-out "$W/same" > /dev/null 2>&1
rc=$?
[ "$rc" -eq 2 ] && ok "--cleared-out naming the input fails" || bad "--cleared-out naming the input: exit $rc"

rep a 24
printf 'caf\351 %sp_%s\n' "$t1" "$REP" > "$W/latin1"
bash "$S" --text --file "$W/latin1" > /dev/null 2>&1
rc=$?
[ "$rc" -eq 20 ] && ok "invalid UTF-8 before a credential" || bad "invalid UTF-8 before a credential: exit $rc"

printf '%s = "zq81abc"\n' "$v1" > "$W/mix0"
GREP_OPTIONS=--color=always GREP_COLOR='1;32' bash "$S" --text --file "$W/mix0" > "$W/gopt" 2>&1
rc=$?
case $(tail -1 "$W/gopt") in
  "summary: A=0 C=1 B=0") ok "GREP_OPTIONS from the caller is ignored" ;;
  *) bad "GREP_OPTIONS: exit $rc, $(tail -1 "$W/gopt")" ;;
esac

rep a 24
printf 'first\nlast %sp_%s' "$t1" "$REP" > "$W/nonl"
bash "$S" --text --file "$W/nonl" > /dev/null
rc=$?
[ "$rc" -eq 20 ] && ok "last line without newline is scanned" || bad "last line without newline: exit $rc"

printf 'rotate the token weekly\n' > "$W/b1"
bash "$S" --text --file "$W/b1" --cleared-out "$W/cleared" > /dev/null
rc=$?
if [ "$rc" -eq 0 ] && [ "$(cat "$W/cleared")" = "-	rotate the token weekly" ]; then ok "--cleared-out writes B lines"; else bad "--cleared-out: exit $rc, file '$(cat "$W/cleared" 2>/dev/null)'"; fi

out=$(bash "$S" --text < /dev/null)
rc=$?
[ "$rc" -eq 0 ] && [ "$out" = "summary: A=0 C=0 B=0" ] && ok "empty input" || bad "empty input: exit $rc '$out'"

bash "$S" --text --file "$W/does-not-exist" > /dev/null 2>&1
rc=$?
[ "$rc" -eq 2 ] && ok "missing --file fails" || bad "missing --file: exit $rc"

bash "$S" --bogus > /dev/null 2>&1
rc=$?
[ "$rc" -eq 2 ] && ok "unknown argument fails" || bad "unknown argument: exit $rc"

# ---- fail closed: a broken grep or locale never reads as clean ----
REALGREP=$(command -v grep)
mkdir -p "$W/bin"
cat > "$W/bin/grep" <<'EOF_FAKE'
#!/bin/bash
c=$(cat "$FAKE_CNT" 2>/dev/null)
c=$((${c:-0} + 1))
echo "$c" > "$FAKE_CNT"
if [ -n "$FAKE_FAILAT" ] && [ "$c" -ge "$FAKE_FAILAT" ]; then exit 2; fi
exec "$FAKE_REAL" "$@"
EOF_FAKE
chmod +x "$W/bin/grep"
export FAKE_REAL="$REALGREP"
export FAKE_CNT="$W/cnt"

rep a 24
{
  echo "${t1}p_${REP}"
  echo "${p1}=hunter2"
  echo "rotate the token weekly"
  echo "hello"
} > "$W/mix"
rm -f "$FAKE_CNT"
PATH="$W/bin:$PATH" FAKE_FAILAT='' bash "$S" --text --file "$W/mix" > /dev/null 2>&1
total=$(cat "$FAKE_CNT")
allfail=1
k=1
while [ "$k" -le "$total" ]; do
  rm -f "$FAKE_CNT"
  PATH="$W/bin:$PATH" FAKE_FAILAT="$k" bash "$S" --text --file "$W/mix" > /dev/null 2>&1
  rc=$?
  if [ "$rc" -ne 2 ]; then allfail=0; bad "grep failing from call $k: exit $rc"; fi
  k=$((k + 1))
done
if [ "${total:-0}" -le 10 ]; then
  bad "grep fault injection did not run (total=${total:-none})"
elif [ "$allfail" -eq 1 ]; then
  ok "grep failing at any of its $total calls exits 2"
fi

mkdir -p "$W/bin2"
printf '#!/bin/bash\necho POSIX\n' > "$W/bin2/locale"
chmod +x "$W/bin2/locale"
PATH="$W/bin2:$PATH" bash "$S" --text < /dev/null > /dev/null 2>&1
rc=$?
[ "$rc" -eq 2 ] && ok "no UTF-8 locale fails" || bad "no UTF-8 locale: exit $rc"

# ---- the documented commit commands carry any message through bash and zsh unrun ----
# The commands are read out of the two documents, so a change back to an inline message fails here.
cat > "$W/msg" <<'EOF_MSG'
fix: keep the message whole

1) x "
`touch "$CANARY.backtick"` and $(touch "$CANARY.subst")
EOF
touch "$CANARY.after-eof"
)"
EOF_MSG

# commit_script <doc> <out>: the doc's message-file removal and heredoc, then its first `git commit` command
commit_script() {
  awk -v msg="$W/msg" '
    function body() { while ((getline l < msg) > 0) print l; close(msg) }
    !wrote && /^ *rm -f .*message/ { sub(/^ */, ""); print; next }
    !wrote && /^ *cat > .*message.*<<.GIT_HELPER_END.$/ { sub(/^ */, ""); print; inw = 1; next }
    inw { if ($1 == "GIT_HELPER_END") { body(); print "GIT_HELPER_END"; inw = 0; wrote = 1 } next }
    !seen && /^git .*commit / {
      seen = 1; print
      if ($0 ~ /<<.EOF.$/) { body(); print "EOF"; print ")\""; }
      exit
    }
  ' "$1" > "$2"
  grep -q '^cat > ' "$2" && grep -q '^git .*commit ' "$2"
}

for doc in SKILL.md WORKTREE.md; do
  for sh in /bin/bash /bin/zsh; do
    if [ ! -x "$sh" ]; then echo "[SKIP] $doc: no $sh"; continue; fi
    R="$W/repo-$doc-${sh##*/}"
    git init -q "$R" && git -C "$R" config user.name t && git -C "$R" config user.email t@example.com &&
      git -C "$R" config commit.gpgsign false && git -C "$R" config core.hooksPath /dev/null &&
      echo x > "$R/f" && git -C "$R" add f || { bad "$doc $sh: repo setup"; continue; }
    mkdir -p "$R.tmp"
    if ! commit_script "$HERE/$doc" "$R.sh"; then bad "$doc: no message heredoc or commit command found"; continue; fi
    # noclobber and a message left by an earlier run: a write that fails must not get that one committed
    { echo 'set -C'; sed -e "s|<tmp>|$R.tmp|g" -e "s|<top>|$R|g" "$R.sh"; } > "$R.run"
    echo stale > "$R/.git/git-helper-message"
    echo stale > "$R.tmp/message"
    rm -f "$W"/canary.*
    (cd "$R" && CANARY="$W/canary" "$sh" "$R.run" > "$R.out" 2>&1)
    ran=$(cd "$W" && ls canary.* 2>/dev/null | tr '\n' ' ')
    if [ -n "$ran" ]; then bad "$doc $sh: message text was run ($ran)"
    elif [ "$(git -C "$R" log -1 --format=%B 2>/dev/null)" != "$(cat "$W/msg")" ]; then bad "$doc $sh: commit message differs ($(head -1 "$R.out"))"
    else ok "$doc $sh: message committed whole, nothing run"
    fi
  done
done

# the run above tries each document's first commit command only, so no `commit -m` may stay behind
for doc in SKILL.md WORKTREE.md; do
  if grep -Fq 'commit -m' "$HERE/$doc"; then bad "$doc: still spells an inline commit message"
  else ok "$doc: no inline commit message left"
  fi
done

# ---- the scanner and this file hold no A line ----
for f in "$S" "$HERE/test-scan.sh"; do
  out=$(bash "$S" --text --file "$f")
  rc=$?
  case $out in
    *"summary: A=0 "*) ok "self-scan of $(basename "$f"): no A" ;;
    *) bad "self-scan of $(basename "$f"): exit $rc" ;;
  esac
done

echo "passed $npass, failed $nfail"
[ "$nfail" -eq 0 ]
