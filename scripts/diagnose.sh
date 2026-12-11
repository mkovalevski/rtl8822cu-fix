#!/bin/sh
# Collect state without changing the Wi-Fi association or scanning.
set -u
export LC_ALL=C

iface=${1:-}
case "$iface" in
    ''|*[![:alnum:]_.-]*|[-.]*) echo "Usage: $0 network-interface" >&2; exit 2 ;;
esac
net_path=/sys/class/net/$iface
if [ ! -e "$net_path" ]; then
    echo "Unknown network interface: $iface" >&2
    exit 2
fi

show() {
    printf '\n$ %s\n' "$*"
    if ! "$@"; then
        printf 'Unavailable or unsuccessful: %s\n' "$1"
    fi
}

show date -Is
show uname -a
show lsusb
show lsusb -t
show dkms status
show mokutil --sb-state
show ethtool -i "$iface"
show iw dev "$iface" link
show nmcli -f GENERAL,IP4,IP6 device show "$iface"
show ip -brief address show dev "$iface"
show ip -4 route show dev "$iface"
show ip -6 route show dev "$iface"
show ip neigh show dev "$iface"

if [ -L "$net_path/device" ]; then
    bus_path=$(readlink -f "$net_path/device")
    printf '\nPhysical interface: %s\n' "$bus_path"
    if [ -f "$bus_path/../idVendor" ]; then
        show cat "$bus_path/../idVendor" "$bus_path/../idProduct" "$bus_path/../speed" \
            "$bus_path/../power/control" "$bus_path/../power/runtime_status"
    fi
fi

printf '\nRealtek and wireless modules and their parameters\n'
awk '$1 ~ /^(88x2cu|rtw_|rtw88_|mac80211$|cfg80211$)/' /proc/modules
for module in 88x2cu rtw_8822cu rtw_8822c rtw_usb rtw_core rtw88_8822cu rtw88_8822c rtw88_usb rtw88_core; do
    for parameter in /sys/module/"$module"/parameters/*; do
        if [ -r "$parameter" ]; then
            printf '%s.%s=%s\n' "$module" "${parameter##*/}" "$(cat "$parameter")"
        fi
    done
done

show journalctl -k -b --no-pager -n 180 -g 'rtw[8_]|88x2cu|RTW:|usb .*([Rr]eset|[Dd]isconnect)|[Ff]irmware|deauth|disassoc'
show journalctl -u NetworkManager -b --no-pager -n 100 -g "$iface"

gateway=$(ip -4 route show default dev "$iface" | awk '$2 == "via" { print $3; exit }')
if [ -n "$gateway" ]; then
    show ping -4 -I "$iface" -c 4 -w 8 "$gateway"
else
    printf '\nNo IPv4 gateway on %s.\n' "$iface"
fi
show ping -4 -I "$iface" -c 4 -w 8 1.1.1.1
