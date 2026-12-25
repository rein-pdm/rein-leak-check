#!/bin/sh
# Sourced by every script in scripts/, never run alone. A script sets `what`,
# the thing it could not do, before it sources this file. This file holds the
# one place where a script fails: every failure is one line on stderr that says
# what could not be done, its cause, the next step and the run code. It also
# holds the steps that more than one script makes.
#
# A script that sets failure_name starts each line with it and the kind code.
# bad_status (default 2) is the exit status of a check that did not run.
#   public-post PP1: a leak was found. Exit 1.
#   public-post PP3: an AI tell was found. Exit 1.
#   public-post PP2: the check did not run, or a read failed. Exit 2, or the
#   exit status of the signal that stopped it, or of an uncaught exit.
#
# No step reads a tool through a pipe of tools: each tool's status is checked,
# so a tool that fails stops the script and is never read as "no match".

# fd 3 is the caller's stderr, for the one failure line. Everything else that
# writes to stderr goes to a file, set up below.
exec 3>&2
said='' tmp='' copy=''
default_next="fix that cause, then rerun it"

# run_code is exported and kept when a script runs another, so a nested failure
# shows the one run code of the whole run.
now=$(date +%s 2>/dev/null) || now=0
run_code="${run_code:-${CLAUDE_CODE_SESSION_ID:-$now-$$}}"
export run_code

# clean TEXT MAX sets `cleaned` to the first MAX characters of TEXT without
# control characters, quotes and backslashes, so JSON and one line can hold it.
# Plain shell, so a broken tool cannot lose a cause.
clean() {
  left=$1 cleaned='' count=0
  while [ -n "$left" ] && [ "$count" -lt "$2" ]; do
    after=${left#?}
    char=${left%"$after"}
    left=$after
    case $char in
      [[:cntrl:]] | '"' | \\) continue ;;
    esac
    cleaned=$cleaned$char
    count=$((count + 1))
  done
}

# first_text TEXT prints the first line of TEXT that is not empty, cleaned,
# without the next step and run code a nested script appended. It prints
# "no error text" when TEXT holds none.
first_text() {
  nl='
'
  text=$1
  while [ "${text#"$nl"}" != "$text" ]; do text=${text#"$nl"}; done
  clean "${text%%"$nl"*}" 2000
  line=$cleaned
  case $line in
    *". Next step: "*" (run "*")") line=${line%". Next step: "*} ;;
  esac
  clean "$line" 300
  printf '%s\n' "${cleaned:-no error text}"
}

# why STATUS FILE prints the cause of a failed step: the first error line FILE
# holds, or the exit status when it holds none.
why() {
  held=''
  if [ -r "$2" ]; then
    while IFS= read -r held || [ -n "$held" ]; do
      [ -z "$held" ] || break
    done < "$2"
  fi
  if [ -n "$held" ]; then
    first_text "$held"
  else
    printf 'exit status %s with no error text\n' "$1"
  fi
}

# say CODE TEXT NEXT prints the one failure line.
say() {
  said=1
  clean "${failure_name:+$failure_name $1: }$2. Next step: $3" 2000
  printf '%s (run %s)\n' "$cleaned" "$run_code" >&3
}

# fail STATUS TEXT [NEXT] prints the failure line and exits with STATUS. Only a
# leak exits 1.
fail() {
  case $1 in 1) kind=PP1 ;; *) kind=PP2 ;; esac
  say "$kind" "$2" "${3:-$default_next}"
  exit "$1"
}

# The one EXIT trap: an exit that printed no failure line, such as an unset
# variable, prints one here. It also removes the temporary files.
on_exit() {
  status=$1
  trap - EXIT
  if [ "$status" -ne 0 ] && [ -z "$said" ]; then
    say PP2 "$what: a step failed: $(why "$status" "${tmp:-/nonexistent}/log")" "$default_next"
  fi
  if [ "$status" -ne 0 ] && [ -n "$copy" ]; then
    rm -f "$copy" 2>/dev/null || :
  fi
  if [ -n "$tmp" ]; then
    rm -rf "$tmp" 2>/dev/null || :
  fi
  exit "$status"
}

# A signal stops the script: it never goes on to print an answer.
interrupted() {
  trap '' HUP INT TERM
  fail "$1" "$what: interrupted by a $2 signal" "rerun it"
}

trap 'on_exit $?' EXIT
trap 'interrupted 129 HUP' HUP
trap 'interrupted 130 INT' INT
trap 'interrupted 143 TERM' TERM

# The one temporary folder. errf holds the stderr of the step that runs now.
made=$(mktemp -d 2>&1) ||
  fail "${bad_status:-2}" "$what: no temporary folder could be made: $(first_text "$made")" \
    "set TMPDIR to a folder you can write, then rerun it"
tmp=$made
errf=$tmp/err
exec 2>"$tmp/log"

# read_fail WHAT: the read of WHAT could not be made. Call it as
# `cmd 2>"$errf" || read_fail WHAT`.
read_fail() {
  status=$?
  fail "${bad_status:-2}" "could not read $1: $(why "$status" "$errf")"
}

# run_step WHY COMMAND... sets `out` to what COMMAND prints. A failure stops.
run_step() {
  step=$1
  shift
  out=$("$@" 2>"$errf") || {
    status=$?
    fail "${bad_status:-2}" "$what: $step: $(why "$status" "$errf")"
  }
}

# filter WHY TEXT COMMAND... sets `out` to what COMMAND makes of TEXT. A
# failure stops.
filter() {
  step=$1 input=$2
  shift 2
  out=$(printf '%s\n' "$input" | "$@" 2>"$errf") || {
    status=$?
    fail "${bad_status:-2}" "$what: $step: $(why "$status" "$errf")"
  }
}

# search WHAT TEXT GREP_ARGUMENTS... sets `out` to what grep prints for TEXT.
# Bytes that are no text are searched too (-a), so a match is always printed.
# Status 0 is a match and 1 is none. A search that fails (grep exit 2 or more)
# stops the script, so it is never taken for no match.
search() {
  step=$1 input=$2 found=0
  shift 2
  out=$(printf '%s\n' "$input" | grep -a "$@" 2>"$errf") || found=$?
  [ "$found" -le 1 ] ||
    fail "${bad_status:-2}" "$what: a search of $step failed: $(why "$found" "$errf")"
  return "$found"
}

# lower TEXT sets `out` to TEXT in lower case.
lower() {
  filter "tr could not lower the case of a name" "$1" tr '[:upper:]' '[:lower:]'
}

# need_link LINK stops when LINK is not a pull request link.
need_link() {
  case $1 in
    https://github.com/*/*/pull/*) ;;
    *) fail "${bad_status:-2}" "$what: not a pull request link: $1. A link looks like https://github.com/owner/repo/pull/1" \
      "give such a link" ;;
  esac
}
