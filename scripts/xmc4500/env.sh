#!/bin/bash
# Common environment for the XMC4500 helper scripts. Source it, do not execute it.
#   XMC_EXAMPLES_DIR  optional: directory that contains the Infineon example projects. Only needed to refer to
#                     a project by its bare name (e.g. "GPIO_Toggle"), for "all" and for the robot tests.
#                     There is no default. Every script also accepts the path of a project directory (the one
#                     with the Makefile), e.g. ./build-example.sh ~/work/my-xmc-project
#   XMC_VENV          python venv with robotframework & co. (default: ~/.venvs/renode-xmc)
# Settings can be kept in scripts/xmc4500/local.env (not versioned), e.g.  export XMC_EXAMPLES_DIR=$HOME/mtw
XMC_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export XMC_ROOT
[ -f "$XMC_ROOT/scripts/xmc4500/local.env" ] && source "$XMC_ROOT/scripts/xmc4500/local.env"
[ -n "$XMC_EXAMPLES_DIR" ] && export XMC_EXAMPLES_DIR
export XMC_VENV="${XMC_VENV:-$HOME/.venvs/renode-xmc}"
export XMC_TARGET="${XMC_TARGET:-APP_KIT_XMC45_RELAX_V1}"
export PATH="$XMC_VENV/bin:$PATH"

# xmc_project_dir <path|name>: prints the absolute project directory (the one with the Makefile).
# A directory with a Makefile is taken as it is; otherwise the argument is a name below XMC_EXAMPLES_DIR.
xmc_project_dir() {
    local arg="$1"
    if [ -f "$arg/Makefile" ]; then
        (cd "$arg" && pwd)
    elif [ -n "$XMC_EXAMPLES_DIR" ] && [ -f "$XMC_EXAMPLES_DIR/$arg/Makefile" ]; then
        (cd "$XMC_EXAMPLES_DIR/$arg" && pwd)
    else
        if [ -z "$XMC_EXAMPLES_DIR" ]; then
            echo "'$arg' is not a project directory (no Makefile); to use project names set XMC_EXAMPLES_DIR" >&2
        else
            echo "no project '$arg' (neither a directory with a Makefile nor in $XMC_EXAMPLES_DIR)" >&2
        fi
        return 1
    fi
}

# xmc_examples_list: names of all projects below XMC_EXAMPLES_DIR
xmc_examples_list() {
    [ -n "$XMC_EXAMPLES_DIR" ] || { echo "'all' needs XMC_EXAMPLES_DIR" >&2; return 1; }
    local d
    for d in "$XMC_EXAMPLES_DIR"/*/; do [ -f "$d/Makefile" ] && basename "$d"; done
}

# xmc_elf_of <path|name>: path of the ELF a (built) project produces
xmc_elf_of() {
    local dir
    dir="$(xmc_project_dir "$1" 2>/dev/null)" || return 1
    ls "$dir/build/$XMC_TARGET/Debug"/*.elf 2>/dev/null | head -n 1
}
