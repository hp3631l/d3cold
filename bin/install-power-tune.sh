#!/usr/bin/env bash
# Install persistent system-level AC/battery power tuning (run once with sudo).

set -euo pipefail

if [ "${EUID}" -ne 0 ]; then
    echo "Run with sudo: sudo $0" >&2
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

install -m 0755 "${SCRIPT_DIR}/d3cold-power-tune" /usr/local/sbin/d3cold-power-tune

cat << 'EOF' > /etc/systemd/system/d3cold-power-tune.service
[Unit]
Description=Apply d3cold AC/battery power tuning
After=systemd-tmpfiles-setup.service NetworkManager.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/d3cold-power-tune auto

[Install]
WantedBy=multi-user.target
EOF

cat << 'EOF' > /etc/udev/rules.d/99-d3cold-power-tune.rules
ACTION=="change", SUBSYSTEM=="power_supply", ENV{POWER_SUPPLY_TYPE}=="Mains|USB", RUN+="/usr/local/sbin/d3cold-power-tune auto"
EOF

mkdir -p /etc/NetworkManager/dispatcher.d
cat << 'EOF' > /etc/NetworkManager/dispatcher.d/99-d3cold-power-tune
#!/usr/bin/env bash
if [ "${2:-}" = "up" ]; then
    /usr/local/sbin/d3cold-power-tune auto
fi
EOF
chmod 0755 /etc/NetworkManager/dispatcher.d/99-d3cold-power-tune

mkdir -p /usr/lib/systemd/system-sleep
cat << 'EOF' > /usr/lib/systemd/system-sleep/d3cold-power-tune
#!/usr/bin/env bash
if [ "${1:-}" = "post" ]; then
    /usr/local/sbin/d3cold-power-tune auto
fi
EOF
chmod 0755 /usr/lib/systemd/system-sleep/d3cold-power-tune

cat << 'EOF' > /etc/modprobe.d/snd-hda-pm.conf
options snd_hda_intel power_save=1 power_save_controller=Y
EOF

# Stop NetworkManager from forcing Wi-Fi power save off on reconnect (1 = ignore).
mkdir -p /etc/NetworkManager/conf.d
cat << 'EOF' > /etc/NetworkManager/conf.d/zz-d3cold-wifi-powersave.conf
[connection]
wifi.powersave = 1
EOF

systemctl daemon-reload
systemctl enable d3cold-power-tune.service
udevadm control --reload-rules
if command -v nmcli >/dev/null 2>&1; then
    nmcli general reload conf >/dev/null 2>&1 || true
fi

/usr/local/sbin/d3cold-power-tune auto

echo "=== Applied ==="
echo "no_turbo=$(cat /sys/devices/system/cpu/intel_pstate/no_turbo 2>/dev/null || echo N/A)"
echo "max_perf_pct=$(cat /sys/devices/system/cpu/intel_pstate/max_perf_pct 2>/dev/null || echo N/A)"
echo "hwp_dynamic_boost=$(cat /sys/devices/system/cpu/intel_pstate/hwp_dynamic_boost 2>/dev/null || echo N/A)"
for n in /sys/bus/pci/devices/*/drm/card*/gt_max_freq_mhz; do
    [ -f "$n" ] && echo "gt_max_freq_mhz=$(cat "$n")"
done
for iface in $(iw dev 2>/dev/null | awk '$1=="Interface"{print $2}'); do
    echo "$iface: $(iw dev "$iface" get power_save 2>/dev/null | tr '\n' ' ')"
done
echo "snd_hda_intel power_save=$(cat /sys/module/snd_hda_intel/parameters/power_save 2>/dev/null || echo N/A)"
echo "dGPU=$(cat /sys/bus/pci/devices/0000:01:00.0/power/runtime_status 2>/dev/null || echo N/A)"
echo "ASPM=$(cat /sys/module/pcie_aspm/parameters/policy 2>/dev/null || echo N/A)"
echo "reboot_type=$(cat /sys/kernel/reboot/type 2>/dev/null || echo N/A)"
