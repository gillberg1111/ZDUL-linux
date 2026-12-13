# ZD Ultimate Legend 2.4 GHz Dongle Fix for Linux & SteamOS

An automated installer that fixes the **ZD Ultimate Legend** 2.4 GHz wireless dongle in XInput mode on Linux and SteamOS.

## The Problem

In default 2.4 GHz XInput mode, the ZD Ultimate Legend dongle spoofs a wired Xbox 360 controller (`045e:028e`). Linux and Steam detect the receiver, but it stays silent and registers zero inputs until it receives a specific 4-byte USB control transfer (`0xC0, 0x01, 0x0000, 0x0000, 4`).

## How This Fix Works

* **Zero performance overhead:** A tiny Python script runs for a few milliseconds when the dongle connects or the system wakes from sleep, sends the 4-byte wake packet, and immediately exits. All controller inputs then flow natively through the Linux `xpad` kernel driver at full polling rate with analog triggers intact.
* **Automatic hotplug & suspend support:** Uses a `udev` rule paired with a `systemd` oneshot service (including a 1-second delay to avoid `xpad` initialization race conditions) so the dongle wakes automatically on boot, hotplug, and resume from sleep/hibernate.

## Supported Distributions

* **SteamOS** — Leaves the read-only root filesystem untouched, installs `pyusb` in a local `venv` on the persistent partition (`/opt/zd-legend-wake` with fallback to `~/.local/share/zd-legend-wake`), and registers `/etc/atomic-update.conf.d/zd-legend-wake.conf` so OS updates preserve the `udev` rule and `systemd` unit.
* **CachyOS / Arch Linux** (and Arch derivatives) — Installs `python-pyusb` via `pacman`.
* **Fedora** (and RHEL derivatives) — Installs `python3-pyusb` via `dnf` and restores SELinux labels.
* **Ubuntu / Debian** (and Debian derivatives) — Installs `python3-usb` via `apt`.

## Installation

1. Clone this repository or download `install-zd-legend-fix.sh`.
2. Run the installer with `sudo bash`:

```bash
sudo bash install-zd-legend-fix.sh
```

*(On SteamOS, switch to **Desktop Mode**, open **Konsole**, and set a `sudo` password with `passwd` if you haven't already.)*

## Usage & Verification

1. Plug in the 2.4 GHz dongle.
2. Power on the controller in 2.4 GHz mode by holding **`Y + HOME`** until the LED flashes blue and settles on **solid blue**.
3. Unplug and replug the dongle—inputs should register in Steam after ~1 second.

You can also check the service status manually:

```bash
systemctl status zd-legend-wake.service --no-pager
```

## Troubleshooting

* **Controller connects (solid blue) but still no input:**
  Verify the dongle is presenting as `045e:028e`:
  ```bash
  lsusb | grep 045e:028e
  ```
  Then trigger the service manually:
  ```bash
  sudo systemctl start zd-legend-wake.service
  ```
* **Left stick won't navigate Steam Big Picture Mode:**
  Open Steam **Settings > Controller > Test Device Inputs** and check if the stick reaches 100% left/right. If not, recalibrate the sticks on the controller (**`D-Pad Up + HOME + A`**, then rotate both sticks in full circles) or via the ZD Game App.

## Uninstall

To cleanly remove the script, virtual environment (if any), `udev` rule, `systemd` service, and SteamOS keep-list:

```bash
sudo bash install-zd-legend-fix.sh --uninstall
```# ZDUL-linux
