#!/usr/bin/env python3
"""Inspect, rebind or reset one Realtek 0bda:c812 USB Wi-Fi interface."""

import argparse
import fcntl
import os
from pathlib import Path
import platform
import re
import stat
import subprocess
import sys

USB_DEVICES = Path('/sys/bus/usb/devices')
USB_DRIVERS = Path('/sys/bus/usb/drivers')
VENDOR_DRIVER = 'rtl88x2cu'
RTW88_DRIVERS = ('rtw_8822cu', 'rtw88_8822cu')


def read_attr(path, name):
    return (path / name).read_text().strip()


def locate(name):
    if not re.fullmatch(r'[1-9][0-9]*-[0-9]+(?:\.[0-9]+)*:[0-9]+\.[0-9]+', name):
        raise ValueError('Specify a USB interface, for example 7-1:1.0.')
    interface = (USB_DEVICES / name).resolve(strict=True)
    device = interface.parent
    if device.name != name.split(':', 1)[0]:
        raise ValueError('USB interface does not belong to the requested port.')

    vid_pid = (read_attr(device, 'idVendor'), read_attr(device, 'idProduct'))
    classes = tuple(read_attr(interface, 'bInterface' + field)
                    for field in ('Class', 'SubClass', 'Protocol'))
    if (vid_pid != ('0bda', 'c812') or classes != ('ff', 'ff', 'ff')
            or read_attr(device, 'bDeviceClass') != '00'
            or read_attr(device, 'bNumInterfaces') != '1'
            or read_attr(device, 'bNumConfigurations') != '1'):
        raise ValueError('Expected the single-interface 0bda:c812 Wi-Fi device.')
    return device, interface


def bound_driver(interface):
    link = interface / 'driver'
    if link.is_symlink():
        return Path(os.readlink(link)).name
    return None


def switch_driver(interface, driver, module):
    previous = bound_driver(interface)
    if previous == driver:
        return
    if previous is not None and previous not in (VENDOR_DRIVER, *RTW88_DRIVERS):
        raise ValueError(f'Unexpected current driver: {previous}.')

    # Load and verify the replacement before giving up the current binding.
    subprocess.run(['modprobe', module], check=True)
    bind = USB_DRIVERS / driver / 'bind'
    if not bind.exists():
        raise ValueError(f'{driver} did not register a USB bind interface.')
    locate(interface.name)
    if bound_driver(interface) == driver:
        return
    if bound_driver(interface) != previous:
        raise ValueError('USB binding changed during preparation. Inspect the adapter again.')

    name = interface.name
    try:
        if previous:
            (USB_DRIVERS / previous / 'unbind').write_text(name)
        bind.write_text(name)
        if bound_driver(interface) != driver:
            raise ValueError(f'{name} did not bind to {driver}.')
    except (OSError, ValueError, KeyboardInterrupt):
        if previous and bound_driver(interface) is None:
            try:
                locate(name)
                (USB_DRIVERS / previous / 'bind').write_text(name)
            except (OSError, ValueError) as error:
                print(f'Could not restore {previous}: {error}', file=sys.stderr)
        raise


def reset_device(device, interface):
    if platform.machine() != 'x86_64':
        raise ValueError('The USB reset command currently supports x86_64 only.')
    bus = int(read_attr(device, 'busnum'))
    number = int(read_attr(device, 'devnum'))
    expected_dev = tuple(map(int, read_attr(device, 'dev').split(':')))
    node = f'/dev/bus/usb/{bus:03d}/{number:03d}'
    fd = os.open(node, os.O_RDWR | os.O_CLOEXEC | os.O_NOFOLLOW)
    try:
        info = os.fstat(fd)
        if not stat.S_ISCHR(info.st_mode) or (os.major(info.st_rdev), os.minor(info.st_rdev)) != expected_dev:
            raise ValueError('USB device node does not match sysfs.')
        descriptor = os.read(fd, 18)
        # USB device descriptor offsets for class and little-endian VID/PID.
        if len(descriptor) != 18 or descriptor[:2] != bytes((18, 1)):
            raise ValueError('Could not read the USB device descriptor.')
        if descriptor[4] != 0 or descriptor[8:12] != bytes.fromhex('da0b12c8'):
            raise ValueError('The opened descriptor does not identify the Realtek Wi-Fi adapter.')
        if locate(interface.name) != (device, interface) or int(read_attr(device, 'devnum')) != number:
            raise ValueError('USB device changed before reset.')
        # USBDEVFS_RESET == _IO('U', 20) on x86_64.
        fcntl.ioctl(fd, 0x5514)
    finally:
        os.close(fd)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=('check', 'vendor', *RTW88_DRIVERS, 'reset'))
    parser.add_argument('interface', help='USB interface such as 7-1:1.0')
    args = parser.parse_args()

    device, interface = locate(args.interface)
    if args.action == 'check':
        names = ', '.join(sorted(net.name for net in (interface / 'net').glob('*')))
        print(f'{interface.name}: 0bda:c812, driver={bound_driver(interface) or "unbound"}, '
              f'net={names or "none"}, power/control={read_attr(device, "power/control")}')
        return
    if os.geteuid() != 0:
        raise ValueError('Run a network-changing action with sudo from a local terminal.')

    with open('/run/lock/rtl88x2cu-dkms.lock', 'a', encoding='utf-8') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        device, interface = locate(args.interface)
        if args.action == 'reset':
            reset_device(device, interface)
            print(f'Reset {device.name} (0bda:c812). Check the binding and reconnect if needed.')
        elif args.action == 'vendor':
            switch_driver(interface, VENDOR_DRIVER, '88x2cu')
            print(f'{interface.name} is bound to {VENDOR_DRIVER}.')
        else:
            switch_driver(interface, args.action, args.action)
            print(f'{interface.name} is bound to {args.action}.')


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(error, file=sys.stderr)
        sys.exit(1)
