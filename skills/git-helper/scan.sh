#!/bin/bash
# scan.sh 1.1.2 — git-helper secrets/PII scan with three tiers.
#   A: always stop for the user (reason `closes` apart: the caller rewords the message and scans again, or keeps a close that was asked for).  C: hand to a judge subagent.  B: cleared by rule, counted only.
# Usage: scan.sh [--diff | --text] [--file <path>] [--cleared-out <path>]
#   --diff (default) reads a `git diff` and scans added lines only; --text scans every line
#   and, since its input is a commit message, also flags a closing keyword before an issue reference.
#   Input is --file <path>, else stdin.  --cleared-out writes the B lines (file, line) to <path>.
# Output: one row per A or C line (two when a closing keyword shares a line with another hit), `<A|C>\t<reason>\t<file or ->\t<line>`, then `summary: A=<n> C=<n> B=<n>`.
# Exit: 0 = no hit or B only; 10 = C and no A; 20 = any A; any other value = the scan failed.
# A caller trusts only 0/10/20 together with the `summary:` line; anything else means stop.
#
# Fail closed: every grep goes through g(), called only in this shell (never inside $(...) or a pipe),
# so a grep error ends the whole script with 2 instead of reading as "no match".
# g() reads files, never here-strings, and every file it writes is created and checked first:
# a redirect that fails makes bash skip the command and return 1, which would read as "no match".
# No `set -e` / `trap ERR`: their exit paths skip subshells and conditionals in ways that let a failure pass.
# Every A pattern below is assembled from pieces, so this file scanned with --text yields no A row.

die() { echo "scan.sh: $*" >&2; exit 2; }

# A colour or option variable from the caller's profile would put escape codes into grep's output.
unset GREP_OPTIONS GREP_COLOR GREP_COLORS

g() {
  grep --color=never "$@"
  _g_rc=$?
  if [ "$_g_rc" -gt 1 ]; then
    echo "scan.sh: grep failed (exit $_g_rc)" >&2
    exit 2
  fi
  return "$_g_rc"
}

mode=diff
in=''
cleared=''
while [ $# -gt 0 ]; do
  case $1 in
    --diff) mode=diff ;;
    --text) mode=text ;;
    --file)
      [ $# -ge 2 ] || die "--file needs a path"
      in=$2
      shift ;;
    --cleared-out)
      [ $# -ge 2 ] || die "--cleared-out needs a path"
      cleared=$2
      shift ;;
    -h|--help)
      sed -n '2,10p' "$0"
      exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
  shift
done

# A UTF-8 locale keeps multibyte text (CJK labels) matching the same way under BSD and GNU grep.
# Spellings differ between systems (C.UTF-8 on macOS, C.utf8 on Debian), so match them loosely.
all_loc=$(locale -a 2>/dev/null) || die "locale -a failed"
LOC=''
for want in c en; do
  while IFS= read -r l || [ -n "$l" ]; do
    case $want:$l in
      c:[Cc].[Uu][Tt][Ff]8 | c:[Cc].[Uu][Tt][Ff]-8 | \
      en:en_US.[Uu][Tt][Ff]8 | en:en_US.[Uu][Tt][Ff]-8)
        LOC=$l
        break ;;
    esac
  done <<EOF_LOC
$all_loc
EOF_LOC
  [ -n "$LOC" ] && break
done
[ -n "$LOC" ] || die "no C.UTF-8 or en_US.UTF-8 locale"
export LC_ALL="$LOC"
command -v iconv > /dev/null 2>&1 || die "iconv not found"

T=$(mktemp -d "${TMPDIR:-/tmp}/scan.XXXXXX") || die "mktemp failed"
trap 'rm -rf "$T"' EXIT

# ---- patterns ----------------------------------------------------------------------------
SQ="'"
DQ='"'
AN='A-Za-z0-9'
B64="${AN}+/="
SEGC="${AN}+/=_-"

KW='password|passwd|secret|api.?key|token|private.?key|access.?key|bearer'

# A tier, credential formats.  The basic-auth branch is checked on its own (its value must look like one).
p_bas='bas'
BASIC="${p_bas}ic[[:space:]]+[${B64}]{8,}"
p_ak='AK'
p_as='AS'
p_gh='gh'
p_gp='[g]ithub'
p_gl='glp'
p_sk='sk'
p_lv='_live_'
p_xo='xo'
p_ai='AI'
p_ey='ey'
TOKPAT="(${p_ak}|${p_as})IA[0-9A-Z]{16}"
TOKPAT="${TOKPAT}|${p_gh}[pousr]_[${AN}]{20,}"
TOKPAT="${TOKPAT}|${p_gp}_pat_[${AN}_]{20,}"
TOKPAT="${TOKPAT}|${p_gl}at-[${AN}_-]{20,}"
TOKPAT="${TOKPAT}|(^|[^${AN}])${p_sk}-[${AN}_-]{16,}"
TOKPAT="${TOKPAT}|[sr]k${p_lv}[${AN}]{16,}"
TOKPAT="${TOKPAT}|${p_xo}x[abpr]-[${AN}-]{10,}"
TOKPAT="${TOKPAT}|${p_ai}za[0-9A-Za-z_-]{30,}"
TOKPAT="${TOKPAT}|${p_ey}J[${AN}_-]{10,}\\."
TOKPAT="${TOKPAT}|[0-9]{8,10}:AA[${AN}_-]{30,}"

p_uc=':/'
URLCRED="${p_uc}/[^/ :@]+:[^/ @]+@"

p_ssh='ssh-'
p_ec='ecdsa-sha2-'
p_md='MD5'
p_pem='-----BEG'
KEYMAT="${p_ssh}(ed25519|rsa|dss)[[:space:]]+AAAA[${AN}+/]{16,}"
KEYMAT="${KEYMAT}|${p_ec}nistp[0-9]+[[:space:]]+AAAA[${AN}+/]{16,}"
KEYMAT="${KEYMAT}|${p_md}:([0-9a-f]{2}:){15}"
KEYMAT="${KEYMAT}|${p_pem}IN [A-Z ]*PRIVATE KEY"

# A origin: a note tagging a value as authentic before a swap (it points at where the original lived).
o_tag='(真實|虛構|fictional|real)'
o_swap='(換成|替換|取代|replaced|swapped)'
o_swap2='(換成|替換|取代|replaced with|swapped for)'
o_fake='(虛構|假的|假值|fictional|placeholder)'
o_gap='[^。.,，;；]{0,12}'
o_was='was'
ORIGIN="${o_tag}${o_gap}${o_swap}|${o_swap2}${o_gap}${o_fake}|${o_was} real"

# A closes, --text only: a commit message holding one of these closes the issue once it reaches the default branch.
# The words are GitLab's default list, which contains GitHub's and Gitea's; the optional colon is
# GitHub's and Gitea's too, so a `fix:` type prefix counts when the reference comes right after it.
ISSUE_CLOSE='(^|[^[:alnum:]_])(clos(e[sd]?|ing)|fix(e[sd]|ing)?|resolv(e[sd]?|ing)|implement(s|ed|ing)?)'
ISSUE_CLOSE="${ISSUE_CLOSE}(:[[:space:]]*|[[:space:]]+)(issues?[[:space:]]+)?"
# Before the `#`: a path (`owner/repo`) or punctuation only, so `C#12` is no reference.
ISSUE_CLOSE="${ISSUE_CLOSE}(([^[:space:]]*/[^[:space:]]*|[^[:alnum:][:space:]]*)#|[^[:space:]]*/(issues|work_items)/)[0-9]+"

# C rules.
h1='住'
h2='附近'
HOMEW="${h1}家|家${h2}"
PASSA='(^|[^[:alpha:]])(pass|passwd|pwd)[^[:alnum:]=]{0,2}=[[:space:]]*[^[:space:]$<{(]'
DECIMAL='\b[0-9]{1,3}\.[0-9]{4,}\b'
# `real work` alone is common English ("the real work is"); only a workplace counts.
PIIW="${HOMEW}|real (home|work ?(address|place)|address|coordinate|name)\\b|ssh-(ed25519|rsa|dss)|ecdsa-sha2"
CLOSE="[]${SQ}${DQ})]{0,4}"
ASSIGN='(=>|[:=]|：)'
# A quoted value counts unless it opens with `<` (a placeholder); an unquoted one unless it reads as a
# variable or a template (`$name`, `${`, `{{`, `(` then `$` or `)`).
VQ="[${SQ}${DQ}][^[:space:]${SQ}${DQ}<]"
VU="([^[:space:]${SQ}${DQ}\$<{(]|\\{[^{\$]|\\([^)\$])"
VAL="(${KW})[${AN}_.-]*${CLOSE}[[:space:]]*${ASSIGN}[[:space:]]*(${VQ}|${VU})"
VAL="${VAL}|(${KW})[${AN}_.-]*${CLOSE}[[:space:]]*,[[:space:]]*${VQ}"
VAL="${VAL}|--(password|passwd|token|secret|api-?key)[= ](${VQ}|${VU})"
# SQL sets a password through a call or a clause, away from any `=`: PASSWORD('…'), IDENTIFIED [WITH plugin] BY '…'.
SQLPW="(${KW})[[:space:]]*\\([[:space:]]*${VQ}|identified[[:space:]]+(with[[:space:]]+[^[:space:]]+[[:space:]]+)?by[[:space:]]+${VQ}"
# Keyword, up to two words, then an 8+ char run: the run is checked for letters plus digits in kwsp_hit.
WD='[[:space:]]+[^[:space:]]+'
KWSP0="(${KW})[${AN}_.-]*[[:space:]]+[${SEGC}]{8,}"
KWSP1="(${KW})[${AN}_.-]*${WD}[[:space:]]+[${SEGC}]{8,}"
KWSP2="(${KW})[${AN}_.-]*${WD}${WD}[[:space:]]+[${SEGC}]{8,}"

# Candidates: the previous scan's two filters (with passwd added), plus every A pattern so no A shape is missed.
# The unanchored `sk-` form is the old filter's: as a candidate it keeps `ask-…` counted as B, while TOKPAT stays anchored for A.
CAND1="${KW}|${BASIC}|${URLCRED}|${TOKPAT}|[g]ithub_pat_|${p_xo}x[abpr]-|${SQLPW}|sk-[${AN}_-]{16,}"
CAND2="${PASSA}"
CAND3="${DECIMAL}|real (home|work|address|coordinate|name)|fictional|真實|虛構|${HOMEW}"
CAND3="${CAND3}|${p_ssh}(ed25519|rsa|dss)[[:space:]]+AAAA|${p_ec}nistp|${p_md}:([0-9a-f]{2}:){15}"
CAND4="${KEYMAT}|${ORIGIN}"
if [ "$mode" = text ]; then CAND4="${CAND4}|${ISSUE_CLOSE}"; fi

# ---- classification ----------------------------------------------------------------------
# Shell patterns spell their letters out: bracket ranges in shell patterns follow the locale's collation.
UP='ABCDEFGHIJKLMNOPQRSTUVWXYZ'
LO='abcdefghijklmnopqrstuvwxyz'
DG='0123456789'
BSEG="${UP}${LO}${DG}+/=_-"

put() { # write one line to $T/s for grep to read
  printf '%s\n' "$1" > "$T/s" || die "cannot write temp file"
}

fresh() { # create (or empty) an output file before grep writes it
  : > "$1" || die "cannot write temp file"
}

mixed() { # $1 holds both a letter and a digit
  case $1 in
    *["$DG"]*) case $1 in *["$UP$LO"]*) return 0 ;; esac ;;
  esac
  return 1
}

camel() { # $1 has a capital after its first character and a lowercase letter: base64, not a word
  case ${1#?} in
    *["$UP"]*) case $1 in *["$LO"]*) return 0 ;; esac ;;
  esac
  return 1
}

basic_hit() { # on $T/s: an auth-scheme value counts when it mixes letters and digits, mixes case mid-word, or ends in '='
  fresh "$T/m"
  g -oaiE -e "$BASIC" "$T/s" > "$T/m" || return 1
  while IFS= read -r m || [ -n "$m" ]; do
    v=${m##*[[:space:]]}
    case $v in *=) return 0 ;; esac
    mixed "$v" && return 0
    camel "$v" && return 0
  done < "$T/m"
  return 1
}

kwsp_hit() { # on $T/s: keyword, up to two words, then an 8+ char run holding letters and digits
  for pat in "$KWSP0" "$KWSP1" "$KWSP2"; do
    fresh "$T/m"
    g -oaiE -e "$pat" "$T/s" > "$T/m" || continue
    while IFS= read -r m || [ -n "$m" ]; do
      v=${m##*[[:space:]]}
      mixed "$v" && return 0
    done < "$T/m"
  done
  return 1
}

opaque_hit() { # any 24+ char run holding letters and digits
  set -f
  words=${1//[!${BSEG}]/ }
  for w in $words; do
    if [ ${#w} -ge 24 ] && mixed "$w"; then
      set +f
      return 0
    fi
  done
  set +f
  return 1
}

classify_once() { # $1 = full line; A rules read it whole, C rules its first 400 chars
  # (past 400, only the secret rules re-read it whole); sets TIER and WHY
  TIER=A
  put "$1"
  if basic_hit; then WHY=token; return; fi
  if g -qaiE -e "$TOKPAT" "$T/s"; then WHY=token; return; fi
  if g -qaiE -e "$URLCRED" "$T/s"; then WHY=urlcred; return; fi
  if g -qaiE -e "$KEYMAT" "$T/s"; then WHY=keymat; return; fi
  if g -qaiE -e "$ORIGIN" "$T/s"; then WHY=origin; return; fi
  cs=${1:0:400}
  put "$cs"
  TIER=C
  if g -qaiE -e "$PASSA" "$T/s"; then WHY=passassign; return; fi
  if g -qaE -e "$DECIMAL" "$T/s"; then WHY=decimal; return; fi
  if g -qaiE -e "$PIIW" "$T/s"; then WHY=pii-word; return; fi
  if g -qaiE -e "$SQLPW" "$T/s"; then WHY=kw-value; return; fi
  if g -qaiE -e "$KW" "$T/s"; then
    if g -qaiE -e "$VAL" "$T/s"; then WHY=kw-value; return; fi
    if kwsp_hit; then WHY=kw-value; return; fi
    if opaque_hit "$cs"; then WHY=kw-opaque; return; fi
  fi
  # A long line (minified config) can hold its credential past char 400: the secret and PII-word rules read it whole.
  if [ ${#1} -gt 400 ]; then
    put "$1"
    if g -qaiE -e "$PASSA" "$T/s"; then WHY=passassign; return; fi
    if g -qaiE -e "$VAL" -e "$SQLPW" "$T/s"; then WHY=kw-value; return; fi
    if kwsp_hit; then WHY=kw-value; return; fi
    if g -qaiE -e "$PIIW" "$T/s"; then WHY=pii-word; return; fi
  fi
  TIER=B
  WHY=cleared
}

rank() { case $1 in A) R=3 ;; C) R=2 ;; *) R=1 ;; esac; }

classify() { # with invalid UTF-8 in the input, BSD grep stops matching a line at the bad byte: also read bytes
  classify_once "$1"
  if [ "$badenc" -eq 1 ]; then
    t1=$TIER
    w1=$WHY
    LC_ALL=C
    classify_once "$1"
    LC_ALL=$LOC
    rank "$t1"
    r1=$R
    rank "$TIER"
    if [ "$r1" -ge "$R" ]; then TIER=$t1; WHY=$w1; fi
  fi
}

closes_hit() { # --text only; with invalid UTF-8 in the input, also read bytes, as classify does
  [ "$mode" = text ] || return 1
  put "$1"
  g -qaiE -e "$ISSUE_CLOSE" "$T/s" && return 0
  [ "$badenc" -eq 1 ] || return 1
  LC_ALL=C
  g -qaiE -e "$ISSUE_CLOSE" "$T/s"
  _c_rc=$?
  LC_ALL=$LOC
  return "$_c_rc"
}

is_cand() { put "$1"; g -qaiE -e "$CAND1" -e "$CAND2" -e "$CAND3" -e "$CAND4" "$T/s"; }

# ---- self-test: one synthetic line per reason; any miss means grep or the locale is broken ----
badenc=0
rep() { REP=''; _k=$2; while [ "$_k" -gt 0 ]; do REP="$REP$1"; _k=$((_k - 1)); done; }
expect() { # $1 tier, $2 reason, $3 line
  is_cand "$3" || die "self-test: candidate filter missed the $2 sample"
  classify "$3"
  [ "$TIER" = "$1" ] && [ "$WHY" = "$2" ] || die "self-test: $2 sample read as $TIER/$WHY"
}
rep a 24
x1='gh'
expect A token "${x1}p_${REP}"
x2='https:'
expect A urlcred "${x2}//u:p@h"
rep A 20
x3='ssh-ed25519'
expect A keymat "${x3} ${REP}"
x4='was'
expect A origin "${x4} real"
x10='fix:'
if [ "$mode" = text ]; then
  is_cand "${x10} #12" || die "self-test: candidate filter missed the closes sample"
  closes_hit "${x10} #12" || die "self-test: closes sample missed"
fi
x5='pass'
expect C passassign "${x5}=v1"
x6='25.'
expect C decimal "${x6}03312"
x7='住'
expect C pii-word "${x7}家"
x8='api_key'
expect C kw-value "${x8} = ${SQ}zq${SQ}"
rep b 23
x9='token'
expect C kw-opaque "${x9} was in the ${REP}9"
expect B cleared "a ${x9} here"
is_cand "hello world" && die "self-test: candidate filter hit a plain line"

# ---- input -------------------------------------------------------------------------------
if [ -n "$in" ]; then
  [ -r "$in" ] && [ ! -d "$in" ] || die "cannot read $in"
  src=$in
else
  cat > "$T/in" || die "cannot read stdin"
  src=$T/in
fi
if [ -n "$cleared" ]; then
  if [ -n "$in" ] && [ -e "$cleared" ] && [ "$in" -ef "$cleared" ]; then
    die "--cleared-out names the input file"
  fi
  exec 4> "$cleared" || die "cannot write $cleared"
fi

if [ "$mode" = diff ]; then
  # Colour codes or an external diff tool turn the added lines into something this parser never sees.
  fresh "$T/esc"
  printf '\033' > "$T/esc" || die "cannot write temp file"
  if g -qaF -f "$T/esc" "$src"; then
    die "the diff holds terminal escape codes; produce it with --no-color --no-ext-diff"
  fi
fi

exec 3> "$T/lines" || die "cannot write temp file"
n=0
cur=-
state=hdr
seen_git=0
while IFS= read -r line || [ -n "$line" ]; do
  if [ "$mode" = text ]; then
    printf '%s\n' "$line" >&3 || die "cannot write temp file"
    names[$n]=-
    n=$((n + 1))
    continue
  fi
  case $line in
    'diff --git '*) state=hdr; cur=-; seen_git=1 ;;
    '@@ '*) state=hunk ;;
    '+++ '*)
      if [ "$state" = hdr ]; then
        cur=${line#+++ }
        cur=${cur%%	*}
        cur=${cur#\"}
        cur=${cur%\"}
        cur=${cur#b/}
      else
        printf '%s\n' "${line#+}" >&3 || die "cannot write temp file"
        names[$n]=$cur
        n=$((n + 1))
      fi ;;
    '+'*)
      if [ "$state" = hunk ]; then
        printf '%s\n' "${line#+}" >&3 || die "cannot write temp file"
        names[$n]=$cur
        n=$((n + 1))
      fi ;;
  esac
done < "$src"
exec 3>&-
if [ "$mode" = diff ] && [ "$seen_git" -eq 0 ]; then
  die "no 'diff --git' header: an empty or non-git diff is not a scan (use --text for plain text)"
fi

# Every added line must have reached the temp file; a short write would hide the lines it lost.
fresh "$T/cnt"
g -c '' "$T/lines" > "$T/cnt"
read -r written < "$T/cnt" || written=''
[ "$written" = "$n" ] || die "temp file holds ${written:-?} lines, expected $n"

if ! iconv -f UTF-8 -t UTF-8 "$T/lines" > /dev/null 2>&1; then
  badenc=1
fi

# ---- scan --------------------------------------------------------------------------------
na=0
nc=0
nb=0
fresh "$T/cand"
if [ "$n" -gt 0 ]; then
  g -naiE -e "$CAND1" -e "$CAND2" -e "$CAND3" -e "$CAND4" "$T/lines" > "$T/cand"
  if [ "$badenc" -eq 1 ]; then
    fresh "$T/cand2"
    LC_ALL=C
    g -naiE -e "$CAND1" -e "$CAND2" -e "$CAND3" -e "$CAND4" "$T/lines" > "$T/cand2"
    LC_ALL=$LOC
    fresh "$T/cand3"
    sort -t: -k1,1n -u "$T/cand" "$T/cand2" > "$T/cand3" || die "sort failed"
    mv "$T/cand3" "$T/cand" || die "cannot write temp file"
  fi
fi
while IFS= read -r rec || [ -n "$rec" ]; do
  num=${rec%%:*}
  s=${rec#*:}
  f=${names[$((num - 1))]}
  classify "$s"
  # A row of its own: the line's secret or PII row, if any, still prints, so neither hides the other.
  if closes_hit "$s"; then
    na=$((na + 1))
    printf 'A\tcloses\t%s\t%s\n' "$f" "$s" || die "cannot write output"
    [ "$TIER" = B ] && continue
  fi
  # A and C rows print whole: the hit can sit past column 400, and the judge and the user rule on what they see.
  # Only the cleared (B) list is cut, to keep minified lines from flooding it.
  case $TIER in
    A) na=$((na + 1)); printf 'A\t%s\t%s\t%s\n' "$WHY" "$f" "$s" || die "cannot write output" ;;
    C) nc=$((nc + 1)); printf 'C\t%s\t%s\t%s\n' "$WHY" "$f" "$s" || die "cannot write output" ;;
    *)
      nb=$((nb + 1))
      if [ -n "$cleared" ]; then printf '%s\t%s\n' "$f" "${s:0:400}" >&4 || die "cannot write $cleared"; fi ;;
  esac
done < "$T/cand"

echo "summary: A=$na C=$nc B=$nb" || die "cannot write output"
if [ "$na" -gt 0 ]; then exit 20; fi
if [ "$nc" -gt 0 ]; then exit 10; fi
exit 0
