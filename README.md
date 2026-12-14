# zdul-linux

Linux 2.4 GHz wireless dongle wake and auto-bind fix for the **ZD Ultimate Legend** controller.

## The Problem

When connected via its 2.4 GHz USB dongle on Linux, the ZD Ultimate Legend receiver can exhibit two issues:

1. **Silent Input After Connect / Wake / Reboot:** The dongle enumerates and powers on, and the controller pairs (solid blue HOME LED), but no stick or button events reach `/dev/input/js*` or Steam until a 4-byte vendor USB control packet is sent to wake the receiver.
2. **Alternating USB Vendor/Product IDs:** Depending on power state or mode toggles, the dongle can enumerate as either `045e:028e` (Microsoft Xbox 360 Controller) or `11c0:5505` (Betop XBOX 360 For Windows Controller). Stock Linux kernels bind `045e:028e` to `xpad` automatically, but `11c0:5505` is not in the built-in `xpad` device table and remains unbound unless registered via `new_id`.

## How It Works

Instead of hardcoding specific USB IDs, the installer configures a `udev` rule and `systemd` oneshot service that match any **Xbox 360 XInput interface** (`bInterfaceClass=ff`, `bInterfaceSubClass=5d`, `bInterfaceProtocol=01`):

* **Dynamic XInput Discovery:** Scans `/sys/bus/usb/devices/` for any `ff/5d/01` interface, automatically catching `045e:028e`, `11c0:5505`, or any future XInput ID the dongle uses.
* **Automatic `xpad` Binding:** If a discovered `ff/5d/01` interface has no driver bound, the helper loads `xpad` and writes its `VID PID` to `/sys/bus/usb/drivers/xpad/new_id`.
* **Dongle Wake Packet:** Sends the 4-byte vendor control transfer (`ctrl_transfer(0xC0, 0x01, 0x0000, 0x0000, 4)`) so wireless inputs immediately flow to `xpad` and Steam.
* **Full Lifecycle Coverage:** Triggers automatically on cold boot and warm reboots (`multi-user.target`), USB hotplug (`udev`), and resume from suspend/hibernate/hybrid-sleep.

## Supported Distributions

* **Fedora / RHEL** (`python3-pyusb` via `dnf`, automatic SELinux context restore)
* **Ubuntu / Debian** (`python3-usb` via `apt`)
* **Arch / CachyOS** (`python-pyusb` via `pacman`)
* **SteamOS** (creates a self-contained `pyusb` venv in `/opt/zd-legend-wake` and registers `/etc/atomic-update.conf.d/zd-legend-wake.conf` so the service survives A/B OS updates)

## Installation

```bash
git clone [https://github.com/jakwgrav/zdul-linux.git](https://github.com/jakwgrav/zdul-linux.git)
cd zdul-linux
sudo bash install-zd-legend-fix.sh
```

### Verify Installation

Check the service status and confirm the controller registers as an Xbox 360 pad:

```bash
systemctl status zd-legend-wake.service --no-pager
grep . /sys/class/input/js*/device/name
```

You should see `Microsoft X-Box 360 pad` (when enumerated as `045e:028e`) or `Generic X-Box pad` (when enumerated as `11c0:5505`).

## Uninstall

To cleanly remove the systemd unit, udev rule, helper script, and SteamOS persistence files:

```bash
sudo bash install-zd-legend-fix.sh --uninstall
```

## Enabling 1000 Hz Wireless Polling

Linux's `xpad` driver already polls the 2.4 GHz dongle at **1000 Hz** (`bInterval=1` / `1.00 ms`), but the controller's onboard profile defaults to **500 Hz** out of the box:

1. Connect the controller to the **ZD mobile app**.
2. Open your active profile settings and change **Report Rate / Polling Rate** from `500 Hz` to **`1000 Hz`**.
3. Save the profile. The setting is stored in the controller's onboard flash and persists across reboots, dongle replugs, and OS switches without any changes to the Linux script.

*(Note: Report rate is stored per profile slot on the controller—if you switch profile slots or factory-reset the controller, re-enable 1000 Hz on that profile.)*

## Controller Mode Reference

Check the **HOME button indicator LED** (not the decorative front RGB strip) to confirm the active wireless mode:

* **Solid Blue:** Connected in 2.4 GHz Receiver or Wired XInput mode.
* **Solid Green:** Connected in Bluetooth mode.
* **Solid Red:** Connected in Nintendo Switch Pro mode (`057e:2009`).

### Quick Mode Shortcuts

* **Force 2.4 GHz Dongle Mode:** Hold `HOME` for 5 seconds to power off, then hold `Y + HOME` until the indicator flashes blue and settles on solid blue.
* **Switch Back from Switch Mode (`057e:2009`) to XInput:** Hold `START + BACK` until the controller vibrates.
* **Exit E-Sport Mode (if buttons type keyboard keys):** Hold `MODE + START` for 2 seconds.

## AI Disclosure

I used Gemini to resolve this issue and create an automated script to fix the issue.
