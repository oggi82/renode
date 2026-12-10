#!/bin/bash
# Common environment for the XMC4500 helper scripts. Source it, do not execute it.
#   XMC_EXAMPLES_DIR  directory of the Infineon example firmwares (the CMake project with its build.sh).
#                     Needed to build a firmware by its target name (e.g. "GPIO_Toggle"), for "all"
#                     and for the robot tests. There is no default.
#   XMC_BUILD_DIR     optional: build directory of the firmwares (default: $XMC_EXAMPLES_DIR/build).
#                     The ELF of target <t> is $XMC_BUILD_DIR/firmware/<t>.elf
#   XMC_VENV          python venv with robotframework & co. (default: ~/.venvs/renode-xmc)
# Everywhere a firmware is expected, an ELF path can be given instead of a target name.
# Settings can be kept in scripts/xmc4500/local.env (not versioned), e.g.  export XMC_EXAMPLES_DIR=$HOME/xmc4500_samples
XMC_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export XMC_ROOT
[ -f "$XMC_ROOT/scripts/xmc4500/local.env" ] && source "$XMC_ROOT/scripts/xmc4500/local.env"
[ -n "$XMC_EXAMPLES_DIR" ] && export XMC_EXAMPLES_DIR
[ -n "$XMC_BUILD_DIR" ] && export XMC_BUILD_DIR
export XMC_VENV="${XMC_VENV:-$HOME/.venvs/renode-xmc}"
export PATH="$XMC_VENV/bin:$PATH"

# xmc_targets: names of all firmware targets (./build.sh list)
xmc_targets() {
    [ -n "$XMC_EXAMPLES_DIR" ] || { echo "listing targets needs XMC_EXAMPLES_DIR" >&2; return 1; }
    "$XMC_EXAMPLES_DIR/build.sh" list
}

# xmc_build <target|all>: builds with ./build.sh, prints the ELF of each target. Build output goes to
# $XMC_BUILD_DIR/<target>.build.log, which is shown when the build fails.
xmc_build() {
    [ -n "$XMC_EXAMPLES_DIR" ] || { echo "building needs XMC_EXAMPLES_DIR (the directory with build.sh)" >&2; return 1; }
    local build_dir="${XMC_BUILD_DIR:-$XMC_EXAMPLES_DIR/build}" log
    mkdir -p "$build_dir"
    log="$build_dir/$1.build.log"
    if BUILD_DIR="$build_dir" "$XMC_EXAMPLES_DIR/build.sh" "$1" > "$log" 2>&1; then
        echo "$1: $(xmc_elf_of "$1")"
    else
        echo "$1: BUILD FAILED, see $log" >&2; tail -n 20 "$log" >&2
        return 1
    fi
}

# xmc_elf_of <target>: path of the ELF that ./build.sh <target> produces
xmc_elf_of() {
    local build_dir="${XMC_BUILD_DIR:-$XMC_EXAMPLES_DIR/build}"
    echo "$build_dir/firmware/$1.elf"
}

# xmc_elf_for <target|elf>: prints the absolute path of an ELF. An existing file is taken as it is,
# anything else is a target name: it is built first (./build.sh <target>).
xmc_elf_for() {
    local arg="$1" elf
    if [ -f "$arg" ]; then
        elf="$(readlink -f "$arg")"
    else
        xmc_build "$arg" > /dev/null || return 1
        elf="$(readlink -f "$(xmc_elf_of "$arg")")"
    fi
    [ -f "$elf" ] || { echo "no ELF for '$arg'" >&2; return 1; }
    echo "$elf"
}
