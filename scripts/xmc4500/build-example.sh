#!/bin/bash
# usage: build-example.sh <project-dir|Example> [...]   (or "all" for every project in $XMC_EXAMPLES_DIR)
# Builds Infineon example projects with 'make all' and prints the resulting ELF paths.
# A project is given as the path of its directory (with the Makefile) or, if XMC_EXAMPLES_DIR is set, by name.
source "$(dirname "$0")/env.sh"
[ $# -ge 1 ] || { sed -n '2,5p' "$0" | sed 's/^# \?//' >&2; exit 2; }
projects=("$@")
if [ "$1" = all ]; then
    mapfile -t projects < <(xmc_examples_list) || exit 1
fi
rc=0
for p in "${projects[@]}"; do
    dir="$(xmc_project_dir "$p")" || { rc=1; continue; }
    name="$(basename "$dir")"
    if (cd "$dir" && make all -j"$(nproc)" > "/tmp/xmc-build-$name.log" 2>&1); then
        echo "$name: $(xmc_elf_of "$dir")"
    else
        echo "$name: BUILD FAILED (see /tmp/xmc-build-$name.log)" >&2; rc=1
    fi
done
exit $rc
