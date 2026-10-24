#!/bin/bash
# usage: debug-server.sh start <project-dir|Example|path/to.elf> [--run]     start Renode in the background (detached)
#        debug-server.sh stop                                    stop it again
#        debug-server.sh status
# A project is a directory with a Makefile (built with make all) or, if XMC_EXAMPLES_DIR is set, its name.
# Starts the XMC4500 Relax Lite Kit with the given ELF. Renode serves
#   GDB on  localhost:$XMC_GDB_PORT      (default 3333)  -> arm-none-eabi-gdb, VS Code, Zed
#   robot remote server (XML-RPC, runs monitor commands) on localhost:$XMC_MONITOR_PORT (default 1234) -> pinview.py
# The CPU is halted at the reset vector until a debugger connects (it then starts) or --run is given.
# The command returns as soon as the GDB port accepts connections, so that it can be used as
# pre-launch task of an editor. Log and pid file: output/xmc4500-debug/.
source "$(dirname "$0")/env.sh"
GDB_PORT="${XMC_GDB_PORT:-3333}"; MON_PORT="${XMC_MONITOR_PORT:-1234}"
dir="$XMC_ROOT/output/xmc4500-debug"; mkdir -p "$dir"
pidfile="$dir/renode.pid"; log="$dir/renode.log"

is_running() { [ -f "$pidfile" ] && kill -0 "$(cat "$pidfile")" 2>/dev/null; }
# listening check without connecting: a connection to the GDB port would already start the emulation
port_open() { ss -H -ltn "sport = :$1" 2>/dev/null | grep -q .; }

stop() {
    if is_running; then
        pid="$(cat "$pidfile")"
        # the renode launcher script starts the real process as a child: signal the whole session
        kill -- "-$pid" 2>/dev/null || kill "$pid" 2>/dev/null
        for _ in $(seq 30); do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
        for _ in $(seq 30); do port_open "$GDB_PORT" || port_open "$MON_PORT" || break; sleep 0.1; done
        kill -9 -- "-$pid" 2>/dev/null
        for _ in $(seq 30); do port_open "$GDB_PORT" || port_open "$MON_PORT" || break; sleep 0.1; done
        echo "Renode ($pid) stopped"
    else
        echo "Renode is not running"
    fi
    rm -f "$pidfile"
}

case "${1:-}" in
stop) stop; exit 0 ;;
status)
    if is_running; then echo "running (pid $(cat "$pidfile")), GDB :$GDB_PORT, robot server :$MON_PORT"; else echo "not running"; exit 1; fi
    exit 0 ;;
start) shift ;;
*) sed -n '2,12p' "$0" | sed 's/^# \?//'; exit 2 ;;
esac

target="$1"; run="$2"
[ -n "$target" ] || { echo "usage: $0 start <project-dir|Example|elf> [--run]" >&2; exit 2; }
elf="$target"
if [ ! -f "$elf" ]; then
    "$XMC_ROOT/scripts/xmc4500/build-example.sh" "$target" > /dev/null || exit 1
    elf="$(xmc_elf_of "$target")"
fi
[ -f "$elf" ] || { echo "ELF not found: $target" >&2; exit 1; }

stop > /dev/null
for p in "$GDB_PORT" "$MON_PORT"; do
    port_open "$p" && { echo "port $p is already in use" >&2; exit 1; }
done

resc="$dir/session.resc"
{
    printf '$bin=@%s\n' "$(readlink -f "$elf")"
    printf 'include @%s/scripts/single-node/xmc4500_relax_lite_kit.resc\n' "$XMC_ROOT"
    printf 'machine StartGdbServer %s true\n' "$GDB_PORT"
    [ "$run" = "--run" ] && echo "start"
} > "$resc"

cd "$XMC_ROOT"
setsid nohup ./renode --disable-xwt --hide-log --robot-server-port "$MON_PORT" -e "include @$resc" > "$log" 2>&1 < /dev/null &
echo $! > "$pidfile"
for _ in $(seq 200); do
    is_running || { echo "Renode terminated, see $log" >&2; tail -n 20 "$log" >&2; exit 1; }
    port_open "$GDB_PORT" && port_open "$MON_PORT" && { echo "Renode ready: GDB :$GDB_PORT, robot server :$MON_PORT, ELF $elf"; exit 0; }
    sleep 0.2
done
echo "timeout waiting for Renode, see $log" >&2; stop >/dev/null; exit 1
