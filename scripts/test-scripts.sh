#!/bin/sh
# Test check-post.sh with a fake gh on PATH. Never calls the real gh.
cd "$(dirname "$0")/.." || exit 1
fail=0

tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$tmp"' EXIT INT TERM
mkdir "$tmp/bin"

# The fake gh answers by its arguments. It never reaches GitHub. A FAKE_*_FAILS
# variable makes that one read exit 1, as a refused read does.
cat > "$tmp/bin/gh" <<'EOF'
#!/bin/sh
case "$*" in
  "pr view "*"--json state"*) [ -z "$FAKE_PR_FAILS" ] || { echo "HTTP 403: refused by the test" >&2; exit 1; }; echo "$FAKE_STATE" ;;
  "pr view "*"is_bot"*) echo "$FAKE_BOT" ;;
  "pr view "*"--json author"*) echo "$FAKE_AUTHOR" ;;
  "repo view "*) [ -z "$FAKE_REPO_FAILS" ] || { echo "HTTP 403: refused by the test" >&2; exit 1; }; echo "$FAKE_PRIVATE" ;;
  "api user/repos"*) [ -z "$FAKE_LIST_FAILS" ] || { echo "HTTP 403: refused by the test" >&2; exit 1; }
    echo me/vault ;;
  "api user/orgs "*) [ -z "$FAKE_ORGS_FAILS" ] || { echo "HTTP 403: refused by the test" >&2; exit 1; }; echo myorg ;;
  "api user "*) echo "$FAKE_ME" ;;
  "pr list "*"--head post/"*"--state all"*) [ -z "$FAKE_PR_LIST_FAILS" ] || { echo "HTTP 403: refused by the test" >&2; exit 1; }
    echo "$FAKE_POSTS" ;;
  *) echo "fake gh: unknown args: $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$tmp/bin/gh"

# check_case <name> <want exit> <draft text> <pull request link> <private yes|no>
check=$(pwd)/scripts/check-post.sh
check_case() {
  name=$1 want=$2 text=$3 link=$4 private=$5
  printf '%s\n' "$text" > "$tmp/draft.md"
  PATH="$tmp/bin:$PATH" FAKE_PRIVATE=${6:-false} \
    sh "$check" "$tmp/draft.md" "$link" "$private" >/dev/null 2>&1
  status=$?
  if [ "$status" -eq "$want" ]; then
    echo "ok   $name"
  else
    echo "FAIL $name: want exit $want got $status"
    fail=1
  fi
}

link=https://github.com/someone/secretproj/pull/7
check_case "clean draft passes" 0 \
  "Title on line 1 names the lesson. Review the change with a second person." \
  "$link" no
check_case "home path fails" 1 \
  "Run the tool from /Users/x/dev and read the output." "$link" no
check_case "email address fails" 1 \
  "Thanks to bob@example.com for the fix." "$link" no
check_case "private repository name fails" 1 \
  "We fixed a bug in secretproj parsing." "$link" yes
check_case "private owner name fails" 1 \
  "A tip from someone who ships often." "$link" yes
check_case "public repository link passes" 0 \
  "Read https://github.com/o/open.git now." "$link" no false
check_case "private repository link fails" 1 \
  "Read https://github.com/o/hidden now." "$link" no true
check_case "ssh remote is not an email" 0 \
  "Run git clone git@github.com:o/open.git" "$link" no false
check_case "public repository name passes" 0 \
  "We fixed a bug in secretproj parsing." "$link" no


# leak_case <name> <want exit> <draft text> [isPrivate] [list fails]
leak_case() {
  printf '%s\n' "$3" > "$tmp/draft.md"
  PATH="$tmp/bin:$PATH" FAKE_PRIVATE=${4:-true} FAKE_LIST_FAILS=${5:-} \
    sh "$check" "$tmp/draft.md" https://github.com/o/open/pull/1 no >/dev/null 2>&1
  status=$?
  if [ "$status" -eq "$2" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1: want exit $2 got $status"
    fail=1
  fi
}
leak_case "raw link fails" 1 "See https://raw.githubusercontent.com/o/hidden/main/a.sh"
leak_case "api link fails" 1 "GET https://api.github.com/repos/o/hidden/pulls"
leak_case "codeload link fails" 1 "https://codeload.github.com/o/hidden/tar.gz/main"
leak_case "ssh remote fails" 1 "git clone git@github.com:o/hidden.git"
leak_case "ssh url with port fails" 1 "ssh://git@github.com:22/o/hidden"
leak_case "encoded link fails" 1 "https://github.com/o%2Fhidden"
leak_case "issue short form fails" 1 "As in o/hidden#12."
leak_case "commit short form fails" 1 "As in o/hidden@1a2b3c4."
leak_case "github install form fails" 1 "rein install -g github:o/hidden"
leak_case "pages address fails" 1 "Read https://o.github.io/hidden/" false
leak_case "gist address fails" 1 "Read https://gist.github.com/o/0123abc" false
leak_case "other api address fails" 1 "https://api.github.com/orgs/o" false
leak_case "own private name in a bare form fails" 1 "Run gh pr list -R Me/Vault now." false
leak_case "failed private list fails" 2 "A lesson." false yes
leak_case "branch short form fails" 1 "As in o/hidden@main."
leak_case "manual link passes" 0 "Read https://docs.github.com/en/actions now."
leak_case "question after the site name passes" 0 "Why github.com? Read on."
leak_case "dot after the host fails" 1 "https://github.com./o/hidden"
leak_case "encoded character fails" 1 "https://github.com/%6F/hidden" false
leak_case "double encoded slash fails" 1 "https://github.com/o%252Fhidden" false
leak_case "address inside an address fails" 1 \
  "https://docs.github.com/?u=https://github.com/o/hidden" false
leak_case "path with no readable name fails" 1 "https://github.com/~x/hidden" false
leak_case "encoded dot in the host fails" 1 "https://github%2Ecom/o/hidden"
leak_case "editor address fails" 1 "https://github.dev/o/hidden" false
leak_case "own private name with .git fails" 1 "see me/vault.git" false
leak_case "longer name is not the private one" 0 "see me/vault-web" false
leak_case "numeric owner is not a port" 1 "git@github.com:123/hidden"
leak_case "own private name in italics fails" 1 "see _me/vault_ now" false
leak_case "public raw link passes" 0 "https://raw.githubusercontent.com/o/open/main/a.sh" false
leak_case "public short form passes" 0 "Use actions/checkout@v4 and o/open#3." false
leak_case "profile link passes" 0 "Thanks to https://github.com/someone." false
leak_case "the site name passes" 0 "Open an issue on github.com. It helps." false

# A refused private list prints its first error line and the run code, and the check fails.
printf 'A lesson.\n' > "$tmp/draft.md"
out=$(PATH="$tmp/bin:$PATH" FAKE_PRIVATE=false FAKE_LIST_FAILS=1 \
  sh "$check" "$tmp/draft.md" https://github.com/o/open/pull/1 no 2>&1)
status=$?
if [ "$status" -eq 2 ] &&
  printf '%s\n' "$out" | grep -qF "public-post PP2: could not read the list of your private repositories: HTTP 403: refused by the test. Next step: " &&
  printf '%s\n' "$out" | grep -qF "(run "; then
  echo "ok   a refused private list is named, with its first line and the run code"
else
  echo "FAIL a refused private list is named: exit $status out '$out'"; fail=1
fi

# A refused repository read says the read failed, and keeps only gh's first line.
printf 'See https://github.com/o/open for the code.\n' > "$tmp/draft.md"
out=$(PATH="$tmp/bin:$PATH" FAKE_REPO_FAILS=1 \
  sh "$check" "$tmp/draft.md" https://github.com/o/open/pull/1 no 2>&1)
status=$?
if [ "$status" -eq 2 ] &&
  printf '%s\n' "$out" | grep -qF "could not read the visibility of a repository named on draft line 1: HTTP 403: refused by the test. Next step: " &&
  ! printf '%s\n' "$out" | grep -qF "leak found"; then
  echo "ok   a refused repository read says it failed, with gh's first line"
else
  echo "FAIL a refused repository read says it failed: exit $status out '$out'"; fail=1
fi

# A leak prints one line and none of the draft's text, however many lines match.
printf 'Run it from /Users/x/dev, then mail bob@example.com. The work was at guiddeco.\n' > "$tmp/draft.md"
out=$(PATH="$tmp/bin:$PATH" FAKE_PRIVATE=false \
  sh "$check" "$tmp/draft.md" https://github.com/o/open/pull/1 no 2>&1)
status=$?
lines=$(printf '%s\n' "$out" | wc -l)
if [ "$status" -eq 1 ] && [ "$lines" -eq 1 ] &&
  printf '%s\n' "$out" | grep -qF "public-post PP1: leak found: a home path, workplace name or email address on draft line 1. Next step: remove it from that line" &&
  ! printf '%s\n' "$out" | grep -qE '/Users|bob@|guiddeco'; then
  echo "ok   a leak prints one line with no draft text"
else
  echo "FAIL a leak prints one line with no draft text: exit $status out '$out'"; fail=1
fi
printf 'We fixed a bug in secretproj, see me/vault now.\n' > "$tmp/draft.md"
out=$(PATH="$tmp/bin:$PATH" FAKE_PRIVATE=true \
  sh "$check" "$tmp/draft.md" "$link" no 2>&1)
status=$?
lines=$(printf '%s\n' "$out" | wc -l)
if [ "$status" -eq 1 ] && [ "$lines" -eq 1 ] && ! printf '%s\n' "$out" | grep -qE 'secretproj|vault'; then
  echo "ok   a private repository leak names no private name"
else
  echo "FAIL a private repository leak names no private name: exit $status out '$out'"; fail=1
fi

# The file to publish must not carry the draft name, which names the source.
printf 'A lesson.\n' > "$tmp/someone-secretproj-7.md"
out=$(PATH="$tmp/bin:$PATH" FAKE_PRIVATE=true sh "$check" "$tmp/someone-secretproj-7.md" "$link" yes)
case $out in
  *secretproj*) echo "FAIL clean copy has a neutral name: $out"; fail=1 ;;
  "clean ${TMPDIR:-/tmp}/post."*) echo "ok   clean copy has a neutral name" ;;
  *) echo "FAIL clean copy has a neutral name: $out"; fail=1 ;;
esac

# The neutral copy is made in TMPDIR.
mkdir "$tmp/td"
out=$(PATH="$tmp/bin:$PATH" TMPDIR="$tmp/td" FAKE_PRIVATE=true sh "$check" "$tmp/someone-secretproj-7.md" "$link" yes)
case $out in
  "clean $tmp/td/post."*) echo "ok   the neutral copy is made in TMPDIR" ;;
  *) echo "FAIL the neutral copy is made in TMPDIR: $out"; fail=1 ;;
esac

# Every failure line says what could not be done and ends with the run code.
# expect_line <name> <want exit> <text the line must hold> <command...>
expect_line() {
  name=$1 want=$2 text=$3
  shift 3
  out=$("$@" 2>&1)
  status=$?
  if [ "$status" -eq "$want" ] && printf '%s\n' "$out" | grep -qF -- "$text" &&
    printf '%s\n' "$out" | grep -qE '\(run [^)]+\)$'; then
    echo "ok   $name"
  else
    echo "FAIL $name: want exit $want with '$text' got exit $status '$out'"; fail=1
  fi
}

expect_line "check-post with too few arguments says what to run" 2 \
  "check-post.sh takes three arguments" \
  sh "$check" "$tmp/draft.md"
expect_line "check-post with a bad private value names it" 2 \
  "the private value must be yes or no" \
  sh "$check" "$tmp/draft.md" https://github.com/o/open/pull/1 maybe
expect_line "check-post with no draft names the draft" 2 \
  "no draft at $tmp/none.md" \
  sh "$check" "$tmp/none.md" https://github.com/o/open/pull/1 no
expect_line "check-post shows the run code it is given" 2 \
  "public-post PP2: the check did not run: no draft at $tmp/none.md. Next step: give the path of the draft (run given-code)" \
  env run_code=given-code sh "$check" "$tmp/none.md" https://github.com/o/open/pull/1 no
mkdir "$tmp/alone"
cp "$check" "$tmp/alone/check-post.sh"
expect_line "check-post with no failure.sh says so with the run code" 2 \
  "public-post PP2: the check did not run: $tmp/alone/failure.sh cannot be read. Next step: install the program again, then rerun it (run given-code)" \
  env run_code=given-code sh "$tmp/alone/check-post.sh" "$tmp/draft.md" https://github.com/o/open/pull/1 no

# cause_case <name> <want exit> <text the one line must hold> <command...>
# A failure prints exactly one line: the cause and one run code, nothing else.
cause_case() {
  name=$1 want=$2 text=$3
  shift 3
  out=$("$@" 2>&1)
  status=$?
  lines=$(printf '%s\n' "$out" | wc -l)
  codes=$(printf '%s\n' "$out" | grep -o '(run ' | wc -l)
  if [ "$status" -eq "$want" ] && [ "$lines" -eq 1 ] && [ "$codes" -eq 1 ] &&
    printf '%s\n' "$out" | grep -qF -- "$text"; then
    echo "ok   $name"
  else
    echo "FAIL $name: want exit $want and one line with '$text' got exit $status, $lines line(s), $codes run code(s): '$out'"
    fail=1
  fi
}

printf 'A lesson.\n' > "$tmp/draft.md"
cause_case "check-post: no temporary file names the cause" 2 \
  "the check did not run: no temporary folder could be made: mktemp" \
  env TMPDIR="$tmp/missing" PATH="$tmp/bin:$PATH" CLAUDE_CODE_SESSION_ID=test \
    sh "$check" "$tmp/draft.md" https://github.com/o/open/pull/1 no
mkdir -p "$tmp/dirdraft"
cause_case "check-post: an unreadable draft names the cause" 2 \
  "the draft could not be read: sed" \
  env PATH="$tmp/bin:$PATH" CLAUDE_CODE_SESSION_ID=test \
    sh "$check" "$tmp/dirdraft" https://github.com/o/open/pull/1 no
mkdir "$tmp/cpfail"
printf '#!/bin/sh\necho "cp: simulated copy failure" >&2\nexit 1\n' > "$tmp/cpfail/cp"
chmod +x "$tmp/cpfail/cp"
cause_case "check-post: a neutral copy that cannot be written names the cause" 2 \
  "the neutral copy could not be written: cp: simulated copy failure" \
  env PATH="$tmp/cpfail:$tmp/bin:$PATH" CLAUDE_CODE_SESSION_ID=test \
    sh "$check" "$tmp/draft.md" https://github.com/o/open/pull/1 no

# A search that fails (grep exit 2) stops the check: it is never taken for no match, so it never prints clean.
mkdir "$tmp/grepfail"
printf '#!/bin/sh\necho "grep: simulated search failure" >&2\nexit 2\n' > "$tmp/grepfail/grep"
chmod +x "$tmp/grepfail/grep"
printf 'A lesson.\n' > "$tmp/draft.md"
cause_case "check-post: a failed search stops the check, never clean" 2 \
  "a search of the draft failed: grep: simulated search failure" \
  env PATH="$tmp/grepfail:$tmp/bin:$PATH" CLAUDE_CODE_SESSION_ID=test \
    sh "$check" "$tmp/draft.md" https://github.com/o/open/pull/1 no
out=$(env PATH="$tmp/grepfail:$tmp/bin:$PATH" CLAUDE_CODE_SESSION_ID=test \
  sh "$check" "$tmp/draft.md" https://github.com/o/open/pull/1 no 2>/dev/null)
case $out in
  *clean*) echo "FAIL a failed search printed clean: $out"; fail=1 ;;
  *) echo "ok   a failed search never prints clean" ;;
esac

# A leak names the draft line, and nothing of the draft.
# line_case <name> <line> <private yes|no> <draft>
line_case() {
  printf '%b' "$4" > "$tmp/draft.md"
  cause_case "$1" 1 "on draft line $2. Next step: " \
    env PATH="$tmp/bin:$PATH" FAKE_PRIVATE=true CLAUDE_CODE_SESSION_ID=test \
      sh "$check" "$tmp/draft.md" "$link" "$3"
  if "$real_grep" -qE 'hidden|vault|secretproj|/Users|@' <<END
$out
END
  then echo "FAIL $1: quotes the draft: $out"; fail=1; fi
}
real_grep=$(command -v grep)
line_case "a home path leak names its line" 3 no 'A lesson.\n\nRun /Users/x/a.\n'
line_case "a link leak names its line" 2 no 'A lesson.\nSee https://github.com/o/hidden now.\n'
line_case "an unreadable address names its line" 2 no 'A lesson.\nSee https://github.com/o%%252Fhidden now.\n'
line_case "a short form leak names its line" 2 no 'A lesson.\nAs in o/hidden#1.\n'
line_case "a private name leak names its line" 3 yes 'A lesson.\nMore.\nThe secretproj parser.\n'

# Every tool that a script runs can fail: each failure is one line with its
# cause, a next step and the run code, and no answer is printed.
# broken_case <name> <tool> <match in its arguments> <script> <arguments...>
broken_case() {
  name=$1 tool=$2 match=$3
  shift 3
  rm -rf "$tmp/broken"; mkdir "$tmp/broken"
  cat > "$tmp/broken/$tool" <<EOF2
#!/bin/sh
case "\$*" in *'$match'*) echo "$tool: broken in this test" >&2; exit 2 ;; esac
exec $(command -v "$tool") "\$@"
EOF2
  chmod +x "$tmp/broken/$tool"
  cause_case "$name" 2 "$tool: broken in this test. Next step: " \
    env HOME=$tmp PATH="$tmp/broken:$tmp/bin:$PATH" FAKE_STATE=MERGED FAKE_AUTHOR=bob \
      FAKE_ME=alice FAKE_PRIVATE=false FAKE_BOT=false FAKE_POSTS=0 CLAUDE_CODE_SESSION_ID=test \
      sh "$@"
}
printf 'See https://github.com/o/open and o/open#1.\nMore.\n' > "$tmp/draft.md"
for broken in "sed git@github" "sed %2" "tr [:upper:]" "grep -noE" "grep -oE" "sed raw" "cut -f1,2" "sed a-z0-9_./-" "grep -noiE" "sed Gg" "sed \\\\./g" "grep -niE" "grep -niwF" "sed -n p" "cp draft"; do
  broken_case "check: a broken ${broken%% *} (${broken#* }) stops, never clean" "${broken%% *}" "${broken#* }" \
    "$check" "$tmp/draft.md" "$link" yes
done

# A tool error with control characters still gives one clean line.
mkdir "$tmp/ctl"
printf '#!/bin/sh\ncase "$*" in "repo view "*) printf "HTTP\\t403\\033[0m bad\\n" >&2; exit 1 ;; esac\nexec "%s" "$@"\n' \
  "$tmp/bin/gh" > "$tmp/ctl/gh"
chmod +x "$tmp/ctl/gh"
printf 'See https://github.com/o/open now.\n' > "$tmp/draft.md"
out=$(env PATH="$tmp/ctl:$tmp/bin:$PATH" FAKE_PRIVATE=false \
  sh "$check" "$tmp/draft.md" https://github.com/o/open/pull/1 no 2>&1)
lines=$(printf '%s\n' "$out" | wc -l)
if [ "$lines" -eq 1 ] && printf '%s\n' "$out" | grep -qF "HTTP403[0m bad"; then
  echo "ok   control characters are removed from a cause"
else
  echo "FAIL control characters are removed from a cause: $out"; fail=1
fi

# An exit that no step caught still prints one line with its cause.
printf '#!/bin/sh\nset -eu\nwhat="the test step failed"\n. "%s/scripts/failure.sh"\necho "$UNSET_IN_TEST"\n' \
  "$(pwd)" > "$tmp/unset.sh"
# An unset variable exits with the status of the running sh: 1 in bash, 2 in dash.
printf 'set -u\necho "$UNSET_IN_TEST"\n' > "$tmp/probe.sh"
sh "$tmp/probe.sh" >/dev/null 2>&1
unset_want=$?
if [ "$unset_want" -eq 0 ]; then echo "FAIL an unset variable exits nonzero"; fail=1; fi
cause_case "an uncaught exit is one line with its cause" "$unset_want" "the test step failed: a step failed: " \
  env CLAUDE_CODE_SESSION_ID=test sh "$tmp/unset.sh"

# A signal stops the script: one line, and no answer. The fake gh signals the
# script that runs it, then answers as usual.
mkdir "$tmp/sig"
# The signal goes to the script, not to the command substitution around gh.
# A forked subshell of the check has the same command line, so walk up through
# "sh $check" processes only, and take the top one: the check itself.
cat > "$tmp/sig/gh" <<EOF2
#!/bin/sh
target=\$PPID
while :; do
  up=\$(ps -o ppid= -p "\$target" | tr -d ' ')
  case \$(ps -o args= -p "\$up") in "sh $check"*) target=\$up ;; *) break ;; esac
done
kill -"\$FAKE_SIGNAL" "\$target"
sleep 1
exec "$tmp/bin/gh" "\$@"
EOF2
chmod +x "$tmp/sig/gh"
printf 'See https://github.com/o/open now.\n' > "$tmp/draft.md"
# A background job ignores INT on entry, and a shell cannot trap such a signal.
# perl sets INT back to its default action, then execs the check with the same
# command line, so the check can trap INT as usual.
for signal in "TERM 143" "INT 130" "HUP 129"; do
  cause_case "a ${signal% *} stops the check" "${signal#* }" "interrupted by a ${signal% *} signal" \
    env PATH="$tmp/sig:$PATH" FAKE_SIGNAL="${signal% *}" FAKE_PRIVATE=false CLAUDE_CODE_SESSION_ID=test \
      perl -e '$SIG{INT}="DEFAULT"; exec @ARGV or die "exec: $!"' sh "$check" "$tmp/draft.md" https://github.com/o/open/pull/1 no
done

printf 'A lesson.\n' > "$tmp/draft.md"
if PATH="$tmp/bin:$PATH" sh "$check" "$tmp/draft.md" - no >/dev/null 2>&1; then echo "ok   no link passes"; else echo "FAIL no link passes"; fail=1; fi

# CHECK_TELLS also checks the draft: its failure keeps the draft, with its status.
printf 'exit 0\n' > "$tmp/pass.sh"
printf 'echo told >&2; exit 1\n' > "$tmp/tell.sh"
if CHECK_TELLS="$tmp/pass.sh" PATH="$tmp/bin:$PATH" sh "$check" "$tmp/draft.md" - no >/dev/null 2>&1; then echo "ok   a passing tells script stays clean"; else echo "FAIL a passing tells script stays clean"; fail=1; fi
out=$(CHECK_TELLS="$tmp/tell.sh" PATH="$tmp/bin:$PATH" sh "$check" "$tmp/draft.md" - no 2>&1); status=$?
if [ "$status" -eq 1 ] && [ "$out" = told ]; then echo "ok   a tell stops the check"; else echo "FAIL a tell stops the check: $status $out"; fail=1; fi

exit $fail
