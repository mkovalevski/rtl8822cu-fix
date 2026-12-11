#!/bin/sh
set -eu

kernel=$1
headers=${2:-/lib/modules/$kernel/build}
jobs=$(getconf _NPROCESSORS_ONLN)
mem_kb=$(awk '/^MemAvailable:/ { print $2 }' /proc/meminfo)
if [ "${mem_kb:-0}" -lt 700000 ]; then
    jobs=1
elif [ "$jobs" -gt 2 ] && [ "$mem_kb" -lt 1400000 ]; then
    jobs=2
fi

# DKMS exports the kernel's compiler when it is installed. Pass it to Kbuild.
if [ -n "${CC:-}" ]; then
    set -- "CC=$CC"
else
    set --
fi
exec make "-j$jobs" "KVER=$kernel" "KSRC=$headers" "$@"
