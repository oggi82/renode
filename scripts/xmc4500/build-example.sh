#!/bin/bash
# usage: build-example.sh <target>... | all
# Builds firmware targets of the example project with ./build.sh <target> (XMC_EXAMPLES_DIR) and prints
# the ELF of each. "all" builds every target listed by ./build.sh list.
source "$(dirname "$0")/env.sh"
[ $# -ge 1 ] || { sed -n '2,4p' "$0" | sed 's/^# \?//' >&2; exit 2; }
targets=("$@")
if [ "$1" = all ]; then
    mapfile -t targets < <(xmc_targets | grep -vx -e all -e list) || exit 1
fi
rc=0
for t in "${targets[@]}"; do
    xmc_build "$t" || rc=1
done
exit $rc
