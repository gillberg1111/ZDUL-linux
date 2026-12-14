#!/usr/bin/env bash
set -euo pipefail

SERVICE_NAME="zd-legend-wake.service"
SERVICE_PATH="/etc/systemd/system/${SERVICE_NAME}"
UDEV_RULE_PATH="/etc/udev/rules.d/99-zd-ultimate-legend.rules"
STEAMOS_KEEP_PATH="/etc/atomic-update.conf.d/zd-legend-wake.conf"
LEGACY_SLEEP_HOOK="/usr/lib/systemd/system-sleep/zd-legend-wake"

if [[ "${EUID}" -ne 0 ]]; then
    echo "Run with sudo: sudo bash $0" >&2
    exit 1
fi

# Detect OS family
DISTRO="unknown"
if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    source /etc/os-release
    if [[ "${ID:-}" == "steamos" ]] || command -v steamos-readonly >/dev/null 2>&1; then
        DISTRO="steamos"
    elif [[ "${ID:-}" == "fedora" ]] || [[ "${ID_LIKE:-}" == *fedora* ]] || [[ "${ID_LIKE:-}" == *rhel* ]]; then
        DISTRO="fedora"
    elif [[ "${ID:-}" == "ubuntu" ]] || [[ "${ID:-}" == "debian" ]] || [[ "${ID_LIKE:-}" == *debian* ]] || [[ "${ID_LIKE:-}" == *ubuntu* ]]; then
        DISTRO="ubuntu"
    elif [[ "${ID:-}" == "cachyos" ]] || [[ "${ID:-}" == "arch" ]] || [[ "${ID_LIKE:-}" == *arch* ]]; then
        DISTRO="arch"
    fi
fi

# Optional clean uninstall: sudo bash install-zd-legend-fix.sh --uninstall
if [[ "${1:-}" == "--uninstall" ]]; then
    echo "Removing ZD Ultimate Legend 2.4 GHz wake fix..."
    systemctl disable --now "${SERVICE_NAME}" 2>/dev/null || true
    rm -f "${SERVICE_PATH}" "${UDEV_RULE_PATH}" "${STEAMOS_KEEP_PATH}" "${LEGACY_SLEEP_HOOK}" \
          /usr/local/bin/zd-legend-wake.py
    rm -rf /opt/zd-legend-wake
    if [[ -n "${SUDO_USER:-}" ]]; then
        USER_HOME="$(getent passwd "${SUDO_USER}" | cut -d: -f6 || true)"
        [[ -n "${USER_HOME}" ]] && rm -rf "${USER_HOME}/.local/share/zd-fix" "${USER_HOME}/.local/share/zd-legend-wake"
    fi
    systemctl daemon-reload
    udevadm control --reload-rules
    echo "Uninstall complete."
    exit 0
fi

echo "Detected OS family: ${DISTRO} (${PRETTY_NAME:-unknown})"

SLEEP_BIN="$(command -v sleep)"
PYTHON_BIN="$(command -v python3 || true)"
WAKE_SCRIPT="/usr/local/bin/zd-legend-wake.py"

case "${DISTRO}" in
    fedora)
        if [[ -z "${PYTHON_BIN}" ]] || ! "${PYTHON_BIN}" -c "import usb.core" 2>/dev/null; then
            dnf install -y python3-pyusb
        fi
        PYTHON_BIN="$(command -v python3)"
        rm -f "${LEGACY_SLEEP_HOOK}"
        ;;
    ubuntu)
        if [[ -z "${PYTHON_BIN}" ]] || ! "${PYTHON_BIN}" -c "import usb.core" 2>/dev/null; then
            apt-get update
            apt-get install -y python3-usb
        fi
        PYTHON_BIN="$(command -v python3)"
        ;;
    arch)
        if [[ -z "${PYTHON_BIN}" ]] || ! "${PYTHON_BIN}" -c "import usb.core" 2>/dev/null; then
            if ! pacman -S --needed --noconfirm python-pyusb; then
                echo "pacman could not install python-pyusb (your sync DB may be stale)." >&2
                echo "Run 'sudo pacman -Syu python-pyusb' and re-run this script." >&2
                exit 1
            fi
        fi
        PYTHON_BIN="$(command -v python3)"
        ;;
    steamos)
        if [[ -z "${PYTHON_BIN}" ]]; then
            echo "python3 not found on SteamOS." >&2
            exit 1
        fi
        # Keep SteamOS read-only rootfs intact; store venv + script on persistent partition
        if mkdir -p /opt/zd-legend-wake 2>/dev/null && touch /opt/zd-legend-wake/.write_test 2>/dev/null; then
            rm -f /opt/zd-legend-wake/.write_test
            INSTALL_DIR="/opt/zd-legend-wake"
        else
            TARGET_USER="${SUDO_USER:-deck}"
            TARGET_HOME="$(getent passwd "${TARGET_USER}" | cut -d: -f6)"
            INSTALL_DIR="${TARGET_HOME}/.local/share/zd-legend-wake"
            mkdir -p "${INSTALL_DIR}"
        fi

        VENV_DIR="${INSTALL_DIR}/venv"
        WAKE_SCRIPT="${INSTALL_DIR}/wake.py"

        if [[ ! -x "${VENV_DIR}/bin/python" ]]; then
            "${PYTHON_BIN}" -m venv "${VENV_DIR}"
        fi
        if ! "${VENV_DIR}/bin/python" -m pip --version >/dev/null 2>&1; then
            "${VENV_DIR}/bin/python" -m ensurepip --upgrade
        fi
        if ! "${VENV_DIR}/bin/python" -c "import usb.core" 2>/dev/null; then
            "${VENV_DIR}/bin/python" -m pip install --upgrade pyusb
        fi

        PYTHON_BIN="${VENV_DIR}/bin/python"
        ;;
    *)
        echo "Unrecognized distro (ID=${ID:-none}, ID_LIKE=${ID_LIKE:-none})." >&2
        exit 1
        ;;
esac

# Verify pyusb imports cleanly before writing system units
"${PYTHON_BIN}" -c "import usb.core"

# Write dynamic XInput (ff/5d/01) bind + wake script
mkdir -p "$(dirname "${WAKE_SCRIPT}")"
cat << 'EOF' > "${WAKE_SCRIPT}"
#!/usr/bin/env python3
import glob
import os
import shutil
import subprocess
import time
import usb.core


def find_modprobe():
    for candidate in (shutil.which("modprobe"), "/usr/sbin/modprobe", "/sbin/modprobe"):
        if candidate and os.path.exists(candidate):
            return candidate
    return "modprobe"


def read_sysfs(path):
    try:
        with open(path, "r") as f:
            return f.read().strip().lower()
    except OSError:
        return ""


def discover_xinput_devices():
    """Return {(vid, pid): needs_bind} for all USB XInput (ff/5d/01) interfaces."""
    found = {}
    for intf_dir in glob.glob("/sys/bus/usb/devices/*:*"):
        if (
            read_sysfs(os.path.join(intf_dir, "bInterfaceClass")) == "ff"
            and read_sysfs(os.path.join(intf_dir, "bInterfaceSubClass")) == "5d"
            and read_sysfs(os.path.join(intf_dir, "bInterfaceProtocol")) == "01"
        ):
            dev_dir = os.path.dirname(os.path.realpath(intf_dir))
            vid_hex = read_sysfs(os.path.join(dev_dir, "idVendor"))
            pid_hex = read_sysfs(os.path.join(dev_dir, "idProduct"))
            if not (vid_hex and pid_hex):
                continue
            key = (int(vid_hex, 16), int(pid_hex, 16))
            unbound = not os.path.exists(os.path.join(intf_dir, "driver"))
            found[key] = found.get(key, False) or unbound
    return found


devices = discover_xinput_devices()
unbound = [(vid, pid) for (vid, pid), needs_bind in devices.items() if needs_bind]

if unbound:
    subprocess.run([find_modprobe(), "xpad"], check=False)
    for vid, pid in unbound:
        try:
            with open("/sys/bus/usb/drivers/xpad/new_id", "w") as f:
                f.write(f"{vid:04x} {pid:04x}\n")
        except OSError:
            pass
    time.sleep(0.5)

for vid, pid in devices:
    for dev in usb.core.find(find_all=True, idVendor=vid, idProduct=pid):
        try:
            dev.ctrl_transfer(0xC0, 0x01, 0x0000, 0x0000, 4)
        except usb.core.USBError:
            pass
EOF
chmod 0755 "${WAKE_SCRIPT}"

# Ensure proper SELinux label on Fedora/RHEL
if command -v restorecon >/dev/null 2>&1; then
    restorecon -F "${WAKE_SCRIPT}" 2>/dev/null || true
fi

# Write systemd service (handles boot, udev hotplug, and wake from suspend/hibernate)
cat << EOF > "${SERVICE_PATH}"
[Unit]
Description=Wake and Bind ZD Ultimate Legend 2.4GHz Dongle
After=systemd-udev-trigger.service suspend.target hibernate.target hybrid-sleep.target

[Service]
Type=oneshot
ExecStartPre=${SLEEP_BIN} 1
ExecStart=${PYTHON_BIN} ${WAKE_SCRIPT}

[Install]
WantedBy=multi-user.target suspend.target hibernate.target hybrid-sleep.target
EOF
chmod 0644 "${SERVICE_PATH}"

# Write dynamic udev rule matching any USB XInput interface (ff/5d/01)
cat << EOF > "${UDEV_RULE_PATH}"
ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_interface", ATTR{bInterfaceClass}=="ff", ATTR{bInterfaceSubClass}=="5d", ATTR{bInterfaceProtocol}=="01", TAG+="systemd", ENV{SYSTEMD_WANTS}="${SERVICE_NAME}"
EOF
chmod 0644 "${UDEV_RULE_PATH}"

# Preserve /etc files across SteamOS atomic A/B OS updates
if [[ "${DISTRO}" == "steamos" ]]; then
    mkdir -p /etc/atomic-update.conf.d
    cat << EOF > "${STEAMOS_KEEP_PATH}"
${SERVICE_PATH}
/etc/systemd/system/multi-user.target.wants/${SERVICE_NAME}
/etc/systemd/system/suspend.target.wants/${SERVICE_NAME}
/etc/systemd/system/hibernate.target.wants/${SERVICE_NAME}
/etc/systemd/system/hybrid-sleep.target.wants/${SERVICE_NAME}
${UDEV_RULE_PATH}
${STEAMOS_KEEP_PATH}
EOF
    chmod 0644 "${STEAMOS_KEEP_PATH}"
fi

# Reload daemons, refresh target symlinks, and trigger once immediately
systemctl daemon-reload
systemctl reenable "${SERVICE_NAME}"
udevadm control --reload-rules
systemctl start "${SERVICE_NAME}"

echo "Install complete. Service status:"
systemctl status "${SERVICE_NAME}" --no-pager || true
