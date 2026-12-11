#!/bin/bash
set -euo pipefail

if (( EUID != 0 )) || (( $# != 0 )); then
    echo "Usage: sudo $0" >&2
    exit 2
fi

script_dir=$(cd -- "$(dirname -- "$0")" && pwd)
kernelver=$(uname -r)
kernel_source_dir=/lib/modules/$kernelver/build
source "$script_dir/dkms.conf"

exec 9>/run/lock/rtl88x2cu-dkms.lock
flock -x 9

for interface in /sys/bus/usb/drivers/rtl88x2cu/*:*; do
    if [[ -L $interface ]]; then
        echo "The vendor driver still owns ${interface##*/}. Switch it back to rtw88 before removal." >&2
        exit 1
    fi
done

package_status=$(dkms status -m "$PACKAGE_NAME" -v "$PACKAGE_VERSION")
if [[ -n $package_status ]]; then
    dkms remove -m "$PACKAGE_NAME" -v "$PACKAGE_VERSION" --all
fi

source_dir=/usr/src/$PACKAGE_NAME-$PACKAGE_VERSION
if [[ -e $source_dir || -L $source_dir ]]; then
    if [[ ! -L $source_dir ]] && cmp -s "$source_dir/dkms.conf" "$script_dir/dkms.conf"; then
        rm -rf -- "$source_dir"
    else
        echo "Kept modified source directory: $source_dir" >&2
    fi
fi

config=/etc/modprobe.d/rtl88x2cu-staged.conf
if [[ -e $config || -L $config ]]; then
    if [[ ! -L $config ]] && cmp -s "$config" "$script_dir/88x2cu.conf"; then
        rm -- "$config"
    else
        echo "Kept modified module configuration: $config" >&2
    fi
fi
printf 'Removed %s/%s from DKMS.\n' "$PACKAGE_NAME" "$PACKAGE_VERSION"
