#!/bin/bash
set -euo pipefail

if (( EUID != 0 )) || (( $# > 1 )); then
    echo "Usage: sudo $0 [kernel-release]" >&2
    exit 2
fi

script_dir=$(cd -- "$(dirname -- "$0")" && pwd)
# DKMS expands these variables in the build command.
kernelver=${1:-$(uname -r)}
if [[ ! $kernelver =~ ^[[:alnum:]][[:alnum:].+_-]*$ ]]; then
    echo "Invalid kernel release: $kernelver" >&2
    exit 2
fi
kernel_source_dir=/lib/modules/$kernelver/build
if [[ ! -f $kernel_source_dir/Makefile ]]; then
    echo "Missing headers for $kernelver. Install linux-headers-$kernelver." >&2
    exit 1
fi
source "$script_dir/dkms.conf"

exec 9>/run/lock/rtl88x2cu-dkms.lock
flock -x 9
config=/etc/modprobe.d/rtl88x2cu-staged.conf
if [[ -L $config ]] || [[ -e $config && ! -f $config ]]; then
    echo "Unexpected file type at $config" >&2
    exit 1
fi
if [[ -f $config ]]; then
    if ! awk '$1 == "blacklist" && $2 == "88x2cu" { found = 1 }
        END { exit !found }' "$config"; then
        echo "Add 'blacklist 88x2cu' to $config before staging the driver." >&2
        exit 1
    fi
else
    install -m 0644 -- "$script_dir/88x2cu.conf" "$config"
fi

package_status=$(dkms status -m "$PACKAGE_NAME" -v "$PACKAGE_VERSION")
if [[ -z $package_status ]]; then
    stage=$(mktemp -d /tmp/rtl88x2cu-src.XXXXXX)
    trap 'rm -rf -- "$stage"' EXIT
    tar -C "$script_dir" --exclude='*.o' --exclude='*.ko' --exclude='*.mod' \
        --exclude='.*.cmd' --exclude='*.mod.c' --exclude='.tmp_versions' \
        -cf - Makefile Kconfig dkms.conf dkms-make.sh halmac.mk rtl8822c.mk \
        core hal include os_dep platform | tar -xf - -C "$stage"
    dkms add "$stage"
fi

dkms install -m "$PACKAGE_NAME" -v "$PACKAGE_VERSION" -k "$kernelver"
module_path=$(modinfo -k "$kernelver" -F filename "${BUILT_MODULE_NAME[0]}")
printf 'Installed %s for %s. Runtime driver selection requires a separate local command.\n' \
    "$module_path" "$kernelver"
