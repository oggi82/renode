#!/bin/bash
# usage: test.sh <component> [renode-test args...]   run one component's robot test
#        test.sh all                                  run every tests/platforms/xmc4500/*.robot
#        test.sh debug                                GDB + pin view integration test (test-debug.sh)
#        test.sh list                                 list components that have a test
# Needs a built Renode (./build.sh) and the python venv from env.sh.
source "$(dirname "$0")/env.sh"
cd "$XMC_ROOT"
case "${1:-}" in
    ""|-h|--help) sed -n '2,6p' "$0"; exit 2 ;;
    debug) exec "$XMC_ROOT/scripts/xmc4500/test-debug.sh" ;;
    list) ls tests/platforms/xmc4500/*.robot 2>/dev/null | xargs -n1 basename | sed 's/\.robot$//'; exit 0 ;;
    all)  shift; [ -n "$XMC_EXAMPLES_DIR" ] || { echo "XMC_EXAMPLES_DIR is not set (export it or put it into scripts/xmc4500/local.env)" >&2; exit 2; }; exec ./renode-test tests/platforms/xmc4500/*.robot "$@" ;;
    # (the robot keywords build firmwares with $XMC_EXAMPLES_DIR/build.sh <target>)
esac
[ -n "$XMC_EXAMPLES_DIR" ] || { echo "XMC_EXAMPLES_DIR is not set: the tests build the firmwares with ./build.sh <target> (export it or put it into scripts/xmc4500/local.env)" >&2; exit 2; }
comp="$1"; shift
file="tests/platforms/xmc4500/$comp.robot"
[ -f "$file" ] || { echo "no such test: $file" >&2; exit 2; }
exec ./renode-test "$file" "$@"
