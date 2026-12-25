#!/bin/sh
# A local path in a draft must fail, and too few arguments must not print clean.
cd "$(dirname "$0")" || exit 1
d=$(mktemp) || exit 1
trap 'rm -f "$d"' EXIT
printf 'see /home/someone/x\n' >"$d"
for args in "$d https://github.com/o/r/pull/1 yes" "$d"; do
  if out=$(sh check-post.sh $args 2>/dev/null) || [ "${out%% *}" = clean ]; then
    echo "FAIL: passed: $args"; exit 1
  fi
done
echo ok
