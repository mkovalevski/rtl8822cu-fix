#!/bin/sh
set -eu
export LC_ALL=C

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
    echo "Usage: $0 network-interface [cycles, default 20]" >&2
    exit 2
fi
iface=$1
cycles=${2:-20}
case "$iface" in
    ''|*[![:alnum:]_.-]*|[-.]*) echo "Invalid network interface." >&2; exit 2 ;;
esac
case "$cycles" in
    ''|*[!0-9]*|0*) echo "Cycles must be a positive integer." >&2; exit 2 ;;
esac

for tool in nmcli ip ping; do command -v "$tool" >/dev/null; done
usb_path=$(readlink -f "/sys/class/net/$iface/device")
if [ "$(cat "$usb_path/../idVendor")" != 0bda ] || [ "$(cat "$usb_path/../idProduct")" != c812 ]; then
    echo "Specify the 0bda:c812 Wi-Fi interface." >&2
    exit 1
fi
profile=$(nmcli -g GENERAL.CON-UUID device show "$iface")
if [ -z "$profile" ] || [ "$profile" = -- ]; then
    echo "Connect $iface to the Wi-Fi profile you want to test first." >&2
    exit 1
fi
ssid=$(nmcli --escape no -g 802-11-wireless.ssid connection show uuid "$profile")
test -n "$ssid"

probe_gateway() {
    gateway=$(ip -4 route show default dev "$iface" | awk '$2 == "via" { print $3; exit }')
    if [ -z "$gateway" ]; then
        echo "No IPv4 gateway for $iface." >&2
        return 1
    fi
    ping -4 -q -I "$iface" -c 5 -w 8 "$gateway"
}

restore_connection() {
    result=$?
    trap - EXIT INT TERM
    if [ "$result" -ne 0 ] && [ "$reconnecting" = yes ]; then
        echo 'Attempting to restore the saved Wi-Fi connection.' >&2
        nmcli --wait 25 connection up uuid "$profile" ifname "$iface" || true
    fi
    exit "$result"
}

probe_gateway
reconnecting=no
trap restore_connection EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
cycle=1
while [ "$cycle" -le "$cycles" ]; do
    printf '\n%s cycle %s/%s on %s\n' "$(date -Is)" "$cycle" "$cycles" "$iface"
    reconnecting=yes
    nmcli --wait 15 device disconnect "$iface"
    networks=$(nmcli --wait 25 --escape no -g SSID device wifi list ifname "$iface" --rescan yes)
    if ! printf '%s\n' "$networks" | grep -Fxq -- "$ssid"; then
        echo "The active profile's SSID was not found in the scan." >&2
        exit 1
    fi
    nmcli --wait 30 connection up uuid "$profile" ifname "$iface"
    reconnecting=no
    probe_gateway
    cycle=$((cycle + 1))
done

printf '\nCompleted %s scan, reconnect and gateway checks.\n' "$cycles"
