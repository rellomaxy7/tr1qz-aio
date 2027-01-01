#!/usr/bin/env bash
# Safe checks: nothing is installed or changed.
set -u
cd "$(dirname "$0")/.." || exit 1
bash -n tr1qz.sh || exit 1
bash tr1qz.sh --version || exit 1
fail=0 n=0
for id in $(bash tr1qz.sh list | awk '{print $1}'); do
  n=$((n+1))
  bash tr1qz.sh --dry-run install "$id" </dev/null >/dev/null 2>&1 || { echo "FAIL: $id"; fail=1; }
done
echo "$n panels checked"
[ "$n" -gt 0 ] && exit $fail
exit 1
