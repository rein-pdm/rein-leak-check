#!/bin/sh
# Fail when a public post holds a detail that must not leak. Prints "clean" and
# the path of a neutral copy when it holds none. Otherwise it prints one line on
# stderr that names the leak and its draft line and exits 1, or names the failed
# step and exits 2. scripts/failure.sh lists the codes.
# CHECK_TELLS may name a script that also checks the draft; its line and exit
# status pass through.
# usage: check-post.sh <draft> <pull request link or -> <private yes|no>
set -euf
what="the check did not run" failure_name=public-post
case $0 in */*) here=${0%/*} ;; *) here=. ;; esac
if [ ! -r "$here/failure.sh" ]; then
  printf 'public-post PP2: %s: %s/failure.sh cannot be read. Next step: install the program again, then rerun it (run %s)\n' \
    "$what" "$here" "${run_code:-${CLAUDE_CODE_SESSION_ID:-$$}}" >&2
  exit 2
fi
. "$here/failure.sh"

if [ "$#" -ne 3 ]; then
  fail 2 "$what: check-post.sh takes three arguments, the draft, the pull request link and yes or no" \
    "give all three"
fi
draft=$1 pr=$2 private=$3
case $private in
  yes | no) ;;
  *) fail 2 "$what: the private value must be yes or no" "give yes or no" ;;
esac
# A post about a topic has no pull request: "-", for a public source only.
[ "$pr$private" = -no ] || need_link "$pr"
[ -s "$draft" ] || fail 2 "$what: no draft at $draft" "give the path of the draft"

# leak MATCHES WHAT ends the check: the draft is kept. MATCHES is `grep -n`
# output, so it names the draft line. The line never quotes the draft.
leak() {
  fail 1 "leak found: $2 on draft line ${1%%:*}" \
    "remove it from that line, then rerun it"
}

run_step "the draft could not be read" sed 's/git@github\.com//g' "$draft"
if search "the draft" "$out" -niE '/Users/|/home/|guidde|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'; then
  leak "$out" "a home path, workplace name or email address"
fi
# Fail closed on every way to name a repository. %2F is a slash in a link,
# and a dot after the host (github.com./o/r) is the same host. No step here
# adds or removes a line, so line numbers stay those of the draft.
run_step "the draft could not be read" sed -E -e 's/%2[Ff]/\//g' -e 's/%2[Ee]/./g' \
  -e 's#([Cc][Oo][Mm]|[Ii][Oo])\.([/:])#\1\2#g' "$draft"
plain=$out

# must_be_public REPOSITORY LINE: a repository that is not known to be public
# is a leak. A read that fails says so, with the first error line gh printed.
public=' '
must_be_public() {
  case $public in *" $1 "*) return 0 ;; esac
  visible=$(gh repo view "$1" --json isPrivate --jq .isPrivate 2>"$errf") ||
    read_fail "the visibility of a repository named on draft line $2"
  [ "$visible" = false ] || leak "$2" "a private or unknown repository"
  public="$public$1 "
}

# A GitHub address must have a form this script can read.
lower "$plain"
links=''
if search "the draft" "$out" -noE '([a-z0-9-]+\.)*github(usercontent)?\.(com|io|dev)([/:][a-z0-9_./#?=&%:@~+-]*)?'; then
  links=$out
fi
# The matches hold no spaces, and globbing is off (set -f).
for match in $links; do
  number=${match%%:*} link=${match#*:}
  while :; do
    case $link in
      *[.:/?=\&#!]) link=${link%?} ;;
      *) break ;;
    esac
  done
  unreadable="an address the check cannot read"
  # An encoded character or a second address inside can hide a repository.
  search "an address" "$link" -oE 'github(usercontent)?\.(com|io|dev)' ||
    leak "$number" "$unreadable"
  set -- $out
  case $link in *%*) leak "$number" "$unreadable" ;; esac
  [ "$#" -eq 1 ] || leak "$number" "$unreadable"
  # These name no repository. docs.github.com is GitHub's public manual.
  case $link in
  github.com | www.github.com | api.github.com) continue ;;
  docs.github.com | docs.github.com/*) continue ;;
  esac
  filter "sed could not read an address" "$link" sed -E \
    -e 's#^(www\.)?github\.com:[0-9]+/([^/]+/)#\2#' \
    -e 's#^(www\.)?github\.com[:/]##' \
    -e 's#^(raw\.githubusercontent|codeload\.github)\.com/##' \
    -e 's#^api\.github\.com/repos/##'
  path=$out
  [ "$path" != "$link" ] || leak "$number" "$unreadable"
  filter "cut could not read an address" "$path" cut -s -d/ -f1,2
  filter "sed could not read an address" "$out" sed -E 's/[^a-z0-9_./-].*//; s/\.git$//; s/\.*$//'
  ref=$out
  case $path in */?*) [ -n "$ref" ] || leak "$number" "$unreadable" ;; esac
  # One part is a user or organization page: it names no repository.
  [ -z "$ref" ] || must_be_public "$ref" "$number"
done
# The short forms: owner/repo#1, owner/repo@ref and github:owner/repo.
refs=''
if search "the draft" "$plain" -noiE '(github:[a-z0-9-]+/[a-z0-9_.-]+|[a-z0-9-]+/[a-z0-9_.-]+(#[0-9]|@[a-z0-9]))'; then
  refs=$out
fi
for match in $refs; do
  number=${match%%:*}
  filter "sed could not read a short form" "${match#*:}" \
    sed -E 's/^[Gg][Ii][Tt][Hh][Uu][Bb]://; s/[#@].*//; s/\.git$//; s/\.*$//'
  must_be_public "$out" "$number"
done
# No private repository of this account, in any other form. A failed read stops:
# nothing is published and the draft is kept.
mine=$(gh api 'user/repos?visibility=private&per_page=100' --paginate \
  --jq '.[].full_name' 2>"$errf") ||
  read_fail "the list of your private repositories"
for ref in $mine; do
  filter "sed could not read a repository name" "$ref" sed 's/\./\\./g'
  # A whole name: private o/app does not stop public o/app-web.
  if search "the draft" "$plain" -niE "(^|[^a-z0-9-])$out($|[^a-z0-9-])"; then
    leak "$out" "a private repository of your account"
  fi
done
if [ "$private" = yes ]; then
  rest=${pr#https://github.com/}
  owner=${rest%%/*}
  name=${rest#*/}
  name=${name%%/*}
  run_step "the draft could not be read" sed -n p "$draft"
  if search "the draft" "$out" -niwF -e "$name" -e "$owner"; then
    leak "$out" "the private repository or owner name"
  fi
fi
[ -z "${CHECK_TELLS:-}" ] ||
  sh "$CHECK_TELLS" "$draft" 2>&3 || { status=$?; said=1; exit "$status"; }
# A neutral copy: the draft's own name holds the source repository.
made=$(mktemp "${TMPDIR:-/tmp}/post.XXXXXX" 2>&1) ||
  fail 2 "$what: no neutral copy could be made: $(first_text "$made")"
copy=$made
run_step "the neutral copy could not be written" cp "$draft" "$copy"
echo "clean $copy"
