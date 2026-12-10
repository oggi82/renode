#!/bin/bash
# Integration test of the debugging and pin view support (docs/xmc4500/debugging.md, pinview.md):
#   1. debug-server.sh starts Renode with GDB server and robot server for GPIO_Toggle
#   2. arm-none-eabi-gdb connects, stops at main() in main.c and steps
#   3. pinview.py reports P1.0/P1.1 as outputs, sees the LED toggle, drives P1.14 and answers start/pause/reset
# usage: test-debug.sh      (exit code 0 = ok)
# The firmware is the target XMC_DEBUG_TEST_TARGET (default GPIO_Toggle), built with ./build.sh from XMC_EXAMPLES_DIR.
source "$(dirname "$0")/env.sh"
project="${XMC_DEBUG_TEST_TARGET:-GPIO_Toggle}"
GDB="${XMC_GDB:-$(command -v arm-none-eabi-gdb || ls /opt/Tools/mtb-gcc-arm-eabi/*/gcc/bin/arm-none-eabi-gdb 2>/dev/null | head -n 1)}"
[ -n "$XMC_EXAMPLES_DIR" ] || { echo "SKIP: no firmware sources, set XMC_EXAMPLES_DIR"; exit 0; }
xmc_targets | grep -qx "$project" || { echo "SKIP: target $project not found in $XMC_EXAMPLES_DIR"; exit 0; }
[ -x "$GDB" ] || { echo "SKIP: no arm-none-eabi-gdb (set XMC_GDB)"; exit 0; }
server="$XMC_ROOT/scripts/xmc4500/debug-server.sh"
work="$(mktemp -d)"; fail=0; view=""
cleanup() { [ -n "$view" ] && kill "$view" 2>/dev/null; "$server" stop > /dev/null; rm -rf "$work"; }
trap cleanup EXIT
check() { if eval "$2"; then echo "ok   - $1"; else echo "FAIL - $1"; fail=1; fi; }

# --- GDB ---
"$server" start "$project" > "$work/server.log" 2>&1
check "debug server starts" "grep -q 'Renode ready' $work/server.log"
elf="$(xmc_elf_of "$project")"
count() { python3 -c "
import xmlrpc.client as x
print(int(x.ServerProxy('http://localhost:1234/').run_keyword('ExecuteCommand',['sysbus.cpu ExecutedInstructions'])['return'].strip(),16))"; }
sleep 2
check "firmware does not run before a debugger connects" "[ \"\$(count)\" = 0 ]"
timeout 60 "$GDB" -batch -ex "set remotetimeout 10" -ex "target remote :3333" -ex "tbreak main" -ex "continue" \
    -ex "bt" -ex "next" "$elf" > "$work/gdb.log" 2>&1
check "gdb stops at main() with source line" "grep -q 'Temporary breakpoint 1, main () at .*main.c' $work/gdb.log"
check "gdb can step" "tail -n 3 $work/gdb.log | grep -Eq '^[0-9]+[[:space:]]'"

# --- pin view ---
"$server" start "$project" --run > "$work/server.log" 2>&1
"$XMC_ROOT/scripts/xmc4500/pinview.py" --http 18080 > "$work/view.log" 2>&1 & view=$!
sleep 3
p1() { curl -s localhost:18080/state | python3 -c "import json,sys; d=json.load(sys.stdin); p=[x for x in d['ports'] if x['port']==1][0]; print($1)"; }
check "page is served" "curl -s localhost:18080/ | grep -q 'XMC4500'"
check "P1.0 and P1.1 are outputs" "[ \"\$(p1 '((p[\"pc\"][0] & p[\"pc\"][1]) >> 4) & 1')\" = 1 ]"
seen=""; for _ in $(seq 20); do seen="$seen $(p1 '(p["in"]>>1)&1')"; sleep 0.25; done
check "LED1 (P1.1) toggles" "[[ \"$seen\" == *0* && \"$seen\" == *1* ]]"
curl -s -XPOST "localhost:18080/drive?port=1&pin=14&level=1" > /dev/null; sleep 0.6
check "driving P1.14 is visible" "[ \"\$(p1 '(p[\"in\"]>>14)&1')\" = 1 ]"
check "invalid pin is rejected" "[ \"\$(curl -s -o /dev/null -w %{http_code} -XPOST 'localhost:18080/drive?port=9&pin=1&level=1')\" = 400 ]"
check "pause/start/reset accepted" "curl -s -XPOST 'localhost:18080/cmd?name=pause' | grep -q ok && curl -s -XPOST 'localhost:18080/cmd?name=start' | grep -q ok && curl -s -XPOST 'localhost:18080/cmd?name=reset' | grep -q ok"

if [ $fail = 0 ]; then echo "Tests finished successfully :)"; else echo "debug tests FAILED"; tail -n 20 "$work/gdb.log" "$work/view.log"; fi
exit $fail
