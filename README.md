# Realtek RTL8822CU USB Wi-Fi driver for Ubuntu

This fork packages Realtek's `88x2cu` USB Wi-Fi driver as a DKMS module and updates its USB and `cfg80211` APIs for newer Ubuntu kernels. It was tested with an RTL8822CU adapter with USB ID `0bda:c812`, an ID also used by the COMFAST CF-812AC V2.

## Why this fork exists

With `rtw88`, the test adapter could scan and join a network at boot, then lose access to the local gateway or fail to find the network after disconnecting. Kernel logs showed TX queue timeouts and firmware communication errors. The vendor driver offered an alternative, but its source failed to compile against Ubuntu's `6.8.0-149-generic` kernel.

The vendor module builds on Ubuntu x86-64 kernels `6.8.0-149-generic` and `5.15.0-208-generic`. On `6.8.0-149-generic`, it bound to the `0bda:c812` adapter and passed an initial 5 GHz scan, reconnect, and gateway ping test. Longer reconnect and throughput tests are pending, and the original `rtw88` failure remains undiagnosed.

## Install with DKMS

Clone the repository on Ubuntu, install the build prerequisites, and run the installer. If you already have the repository, start from its directory.

```bash
git clone https://github.com/mkovalevski/rtl8822cu-fix.git
cd rtl8822cu-fix
sudo apt install build-essential dkms bc python3 "linux-headers-$(uname -r)"
sudo ./dkms-install.sh
dkms status -m rtl88x2cu
modinfo -F filename 88x2cu
```

Ubuntu built `6.8.0-149-generic` with GCC 12. Install `gcc-12` if that compiler is missing locally. To build for another installed kernel, pass its release to the installer, for example `sudo ./dkms-install.sh 5.15.0-208-generic`. DKMS is configured to rebuild the module for compatible kernels with headers installed.

The installer places the module on disk and configures it for explicit loading. Your current driver stays bound during installation. If Secure Boot is enabled, follow Ubuntu's DKMS module signing and MOK enrollment prompts before switching. `modinfo -F signer 88x2cu` displays the module signer.

## Switch the adapter to the vendor driver

With the adapter connected, run `lsusb` and look for `0bda:c812`. Some units first appear as `0bda:1a2b` and need to switch to Wi-Fi mode through `usb_modeswitch`. To find the USB interface of an adapter that already has a network interface, use `nmcli device status`, then replace `wlan0` below with the adapter's interface name.

```bash
iface=wlan0
usb_iface=$(basename "$(readlink -f "/sys/class/net/$iface/device")")
./scripts/adapter.py check "$usb_iface"
```

Save the driver name reported by `check` for rollback. The USB interface should look like `7-1:1.0` and `check` should report `0bda:c812`. Switching temporarily disconnects Wi-Fi, so run it from a local terminal or over a separate network connection.

```bash
sudo ./scripts/adapter.py vendor "$usb_iface"
./scripts/adapter.py check "$usb_iface"
```

A successful switch reports `driver=rtl88x2cu`. Reconnect to your Wi-Fi network and use the network interface shown after `net=` for the checks below. The staged configuration suppresses automatic loading of `88x2cu` by USB alias while keeping `rtw88` available for rollback. Repeat the explicit switch after reboot if the adapter comes up on `rtw88`.

## Verify the connection

Start with one reconnect cycle on a saved, visible NetworkManager Wi-Fi profile with an IPv4 gateway. Each cycle disconnects the adapter, rescans for the network, reconnects, and checks for five replies from the gateway.

```bash
iface=wlan0  # Replace with the name shown after net=.
./scripts/reconnect-test.sh "$iface" 1
```

If that passes, repeat with `20` cycles. To check for traffic stalls after reconnection, run a separate gateway ping while using the connection normally.

```bash
gateway=$(ip -4 route show default dev "$iface" | awk '$2 == "via" {print $3; exit}')
test -n "$gateway" && ping -4 -I "$iface" -c 1801 -w 1810 "$gateway"
```

If the failure returns, run `./scripts/diagnose.sh "$iface"` before switching back. Review the output for SSIDs and local addresses before sharing it.

If the adapter stops responding, `sudo ./scripts/adapter.py reset "$usb_iface"` can reset that USB device on x86-64. Run it from a local terminal and check the binding again before reconnecting.

## Roll back and uninstall

Use the driver name recorded before the switch. It is usually `rtw88_8822cu` for Ubuntu's in-kernel driver or `rtw_8822cu` for the out-of-tree DKMS driver. Rollback temporarily disconnects Wi-Fi again.

```bash
sudo ./scripts/adapter.py rtw88_8822cu "$usb_iface"
./scripts/adapter.py check "$usb_iface"
sudo ./dkms-remove.sh
```

Reconnect to your Wi-Fi network after the rollback. The removal script keeps a locally modified `/etc/modprobe.d/rtl88x2cu-staged.conf` so you can review or remove it separately.

The vendor source and original Linux adaptation come from the [joexzh/rtl88x2cu-20220418 project](https://github.com/joexzh/rtl88x2cu-20220418).
