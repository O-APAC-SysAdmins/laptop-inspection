#!/bin/bash
# =============================================================================
# NEW LAPTOP INSPECTION SCRIPT
# For inspecting new laptops before handover to employees (Ubuntu 24 LTS)
# =============================================================================
# Usage: sudo bash inspect-new-laptop.sh
# Output: reports/new-laptop_<inventory>_<recipient>_<timestamp>.txt
# =============================================================================

set -euo pipefail

# --- Colors ---
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

# --- Root check ---
if [[ $EUID -ne 0 ]]; then
    echo -e "${RED}[ERROR] This script must be run as root (sudo).${NC}"
    exit 1
fi

# --- Setup ---
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPORT_DIR="${SCRIPT_DIR}/reports"
TIMESTAMP=$(date '+%Y%m%d_%H%M%S')
mkdir -p "$REPORT_DIR"

# Counters
PASS_COUNT=0
WARN_COUNT=0
FAIL_COUNT=0

# --- Helper functions ---
separator() {
    echo "=============================================================================" >> "$REPORT_FILE"
}

section_header() {
    echo "" >> "$REPORT_FILE"
    separator
    echo "  $1" >> "$REPORT_FILE"
    separator
}

info_line() {
    printf "  %-30s : %s\n" "$1" "$2" >> "$REPORT_FILE"
}

pass_check() {
    printf "  [PASS] %-25s : %s\n" "$1" "$2" >> "$REPORT_FILE"
    ((PASS_COUNT++)) || true
}

warn_check() {
    printf "  [WARN] %-25s : %s\n" "$1" "$2" >> "$REPORT_FILE"
    ((WARN_COUNT++)) || true
}

fail_check() {
    printf "  [FAIL] %-25s : %s\n" "$1" "$2" >> "$REPORT_FILE"
    ((FAIL_COUNT++)) || true
}

progress() {
    echo -e "${CYAN}[*]${NC} $1..."
}

# --- Collect info ---
echo -e "${BOLD}${CYAN}"
echo "============================================="
echo "  NEW LAPTOP INSPECTION"
echo "  Ubuntu 24 LTS"
echo "============================================="
echo -e "${NC}"

read -rp "Inventory Number  : " INV_NUMBER
read -rp "Recipient Name    : " RECIPIENT
read -rp "Inspector Name    : " INSPECTOR

# --- Build report filename with inventory number and recipient ---
SAFE_INV=$(echo "${INV_NUMBER:-unknown}" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9._-]/-/g')
SAFE_RECIPIENT=$(echo "${RECIPIENT:-unknown}" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9._-]/-/g')
REPORT_FILE="${REPORT_DIR}/new-laptop_${SAFE_INV}_${SAFE_RECIPIENT}_${TIMESTAMP}.txt"

echo ""
echo -e "${GREEN}Starting inspection...${NC}"
echo ""

# =============================================================================
# REPORT HEADER
# =============================================================================
{
    echo "╔═══════════════════════════════════════════════════════════════════════════╗"
    echo "║                    NEW LAPTOP INSPECTION REPORT                         ║"
    echo "╚═══════════════════════════════════════════════════════════════════════════╝"
    echo ""
    echo "  Date              : $(date '+%Y-%m-%d %H:%M:%S %Z')"
    echo "  Inventory Number  : ${INV_NUMBER:-N/A}"
    echo "  Recipient         : ${RECIPIENT:-N/A}"
    echo "  Inspector         : ${INSPECTOR:-N/A}"
} > "$REPORT_FILE"

# =============================================================================
# 1. HARDWARE IDENTITY
# =============================================================================
progress "Checking hardware identity"
section_header "1. HARDWARE IDENTITY"

MANUFACTURER=$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null || echo 'N/A')
PRODUCT_NAME=$(cat /sys/class/dmi/id/product_name 2>/dev/null || echo 'N/A')
SERIAL=$(cat /sys/class/dmi/id/product_serial 2>/dev/null || echo 'N/A')
CPU_MODEL=$(grep -m1 'model name' /proc/cpuinfo 2>/dev/null | cut -d: -f2 | xargs || echo 'N/A')
CPU_CORES=$(nproc 2>/dev/null || echo 'N/A')
ARCH=$(uname -m 2>/dev/null || echo 'N/A')

TOTAL_RAM_KB=$(grep MemTotal /proc/meminfo 2>/dev/null | awk '{print $2}' || echo '0')
TOTAL_RAM_GB=$(echo "scale=1; $TOTAL_RAM_KB / 1048576" | bc 2>/dev/null || echo 'N/A')

info_line "Hostname" "$(hostname 2>/dev/null || echo 'N/A')"
info_line "Manufacturer" "$MANUFACTURER"
info_line "Model" "$PRODUCT_NAME"
info_line "Serial Number" "$SERIAL"
info_line "CPU" "$CPU_MODEL"
info_line "CPU Cores/Threads" "$CPU_CORES"
info_line "Architecture" "$ARCH"
info_line "Total RAM" "${TOTAL_RAM_GB} GB"

# RAM details
echo "  RAM Detail:" >> "$REPORT_FILE"
if command -v dmidecode &>/dev/null; then
    dmidecode -t memory 2>/dev/null | grep -E "Size:|Type:|Speed:|Manufacturer:" | grep -v "No Module" | while read -r line; do
        echo "    $line" >> "$REPORT_FILE"
    done
fi

# GPU
echo "" >> "$REPORT_FILE"
echo "  GPU:" >> "$REPORT_FILE"
lspci 2>/dev/null | grep -iE "vga|3d|display" | while read -r line; do
    echo "    $line" >> "$REPORT_FILE"
done

# Storage
echo "" >> "$REPORT_FILE"
echo "  Storage:" >> "$REPORT_FILE"
lsblk -dno NAME,SIZE,MODEL,ROTA,TRAN 2>/dev/null | grep -vE "loop|sr" | while read -r line; do
    echo "    $line" >> "$REPORT_FILE"
done

# =============================================================================
# 2. OS & FIRMWARE
# =============================================================================
progress "Checking OS & firmware"
section_header "2. OS & FIRMWARE"

OS_PRETTY=$(cat /etc/os-release 2>/dev/null | grep PRETTY_NAME | cut -d'"' -f2 || echo 'N/A')
info_line "OS" "$OS_PRETTY"

if echo "$OS_PRETTY" | grep -q "24.04"; then
    pass_check "Ubuntu Version" "24.04 LTS confirmed"
else
    warn_check "Ubuntu Version" "Not 24.04 LTS! Detected: $OS_PRETTY"
fi

info_line "Kernel" "$(uname -r 2>/dev/null || echo 'N/A')"

# BIOS
info_line "BIOS Vendor" "$(cat /sys/class/dmi/id/bios_vendor 2>/dev/null || echo 'N/A')"
info_line "BIOS Version" "$(cat /sys/class/dmi/id/bios_version 2>/dev/null || echo 'N/A')"
info_line "BIOS Date" "$(cat /sys/class/dmi/id/bios_date 2>/dev/null || echo 'N/A')"

# Secure Boot
if command -v mokutil &>/dev/null; then
    SB_STATUS=$(mokutil --sb-state 2>/dev/null || echo 'N/A')
    info_line "Secure Boot" "$SB_STATUS"
fi

# =============================================================================
# 3. DISK HEALTH
# =============================================================================
progress "Checking disk health"
section_header "3. DISK HEALTH"

echo "  Disk Usage:" >> "$REPORT_FILE"
df -h --output=target,size,used,avail,pcent / 2>/dev/null | while read -r line; do
    echo "    $line" >> "$REPORT_FILE"
done

if command -v smartctl &>/dev/null; then
    echo "" >> "$REPORT_FILE"
    for disk in $(lsblk -dno NAME 2>/dev/null | grep -E '^(sd|nvme|vd)'); do
        echo "  SMART /dev/$disk:" >> "$REPORT_FILE"

        SMART_RESULT=$(smartctl -H "/dev/$disk" 2>/dev/null | grep -i "overall\|result" || echo "Cannot read")
        if echo "$SMART_RESULT" | grep -qi "passed\|ok"; then
            pass_check "SMART Health ($disk)" "PASSED"
        else
            fail_check "SMART Health ($disk)" "$SMART_RESULT"
        fi

        POWER_ON=$(smartctl -A "/dev/$disk" 2>/dev/null | grep -i "power_on\|Power On" | head -1 || echo "")
        if [[ -n "$POWER_ON" ]]; then
            POH=$(echo "$POWER_ON" | awk '{print $NF}')
            info_line "  Power-On Hours" "${POH}h"
            if [[ "$POH" =~ ^[0-9]+$ ]] && [[ $POH -lt 100 ]]; then
                pass_check "  Power-On Hours" "${POH}h (new)"
            elif [[ "$POH" =~ ^[0-9]+$ ]]; then
                warn_check "  Power-On Hours" "${POH}h (high for new laptop)"
            fi
        fi

        TEMP=$(smartctl -A "/dev/$disk" 2>/dev/null | grep -i "temperature" | head -1 || echo "")
        if [[ -n "$TEMP" ]]; then
            TEMP_VAL=$(echo "$TEMP" | awk '{print $NF}')
            info_line "  Temperature" "${TEMP_VAL}°C"
        fi

        REALLOC=$(smartctl -A "/dev/$disk" 2>/dev/null | grep -i "reallocated" | head -1 || echo "")
        if [[ -n "$REALLOC" ]]; then
            REALLOC_VAL=$(echo "$REALLOC" | awk '{print $NF}')
            if [[ "$REALLOC_VAL" == "0" ]]; then
                pass_check "  Reallocated Sectors" "0 (OK)"
            else
                fail_check "  Reallocated Sectors" "$REALLOC_VAL (SHOULD BE 0!)"
            fi
        fi
    done

    # Disk speed test
    echo "" >> "$REPORT_FILE"
    echo "  Disk Write Speed Test (1GB):" >> "$REPORT_FILE"
    WRITE_SPEED=$(dd if=/dev/zero of=/tmp/.disk_test bs=1M count=1024 conv=fdatasync 2>&1 | tail -1 || echo 'N/A')
    echo "    $WRITE_SPEED" >> "$REPORT_FILE"
    rm -f /tmp/.disk_test

    echo "  Disk Read Speed Test:" >> "$REPORT_FILE"
    sync && echo 3 > /proc/sys/vm/drop_caches 2>/dev/null
    dd if=/dev/zero of=/tmp/.disk_test bs=1M count=256 conv=fdatasync 2>/dev/null
    READ_SPEED=$(dd if=/tmp/.disk_test of=/dev/null bs=1M 2>&1 | tail -1 || echo 'N/A')
    echo "    $READ_SPEED" >> "$REPORT_FILE"
    rm -f /tmp/.disk_test
else
    warn_check "SMART" "smartmontools not installed (sudo apt install smartmontools)"
fi

# =============================================================================
# 4. BATTERY HEALTH
# =============================================================================
progress "Checking battery"
section_header "4. BATTERY HEALTH"

BAT_PATH="/sys/class/power_supply/BAT0"
[[ ! -d "$BAT_PATH" ]] && BAT_PATH="/sys/class/power_supply/BAT1"

if [[ -d "$BAT_PATH" ]]; then
    BAT_STATUS=$(cat "$BAT_PATH/status" 2>/dev/null || echo 'N/A')
    info_line "Status" "$BAT_STATUS"

    BAT_HEALTH=0
    if [[ -f "$BAT_PATH/energy_full" && -f "$BAT_PATH/energy_full_design" ]]; then
        ENERGY_FULL=$(cat "$BAT_PATH/energy_full" 2>/dev/null || echo 0)
        ENERGY_DESIGN=$(cat "$BAT_PATH/energy_full_design" 2>/dev/null || echo 0)
        if [[ $ENERGY_DESIGN -gt 0 ]]; then
            BAT_HEALTH=$(( ENERGY_FULL * 100 / ENERGY_DESIGN ))
            info_line "Design Capacity" "$(echo "scale=1; $ENERGY_DESIGN / 1000000" | bc 2>/dev/null || echo 'N/A') Wh"
            info_line "Full Capacity" "$(echo "scale=1; $ENERGY_FULL / 1000000" | bc 2>/dev/null || echo 'N/A') Wh"
        fi
    elif [[ -f "$BAT_PATH/charge_full" && -f "$BAT_PATH/charge_full_design" ]]; then
        CHARGE_FULL=$(cat "$BAT_PATH/charge_full" 2>/dev/null || echo 0)
        CHARGE_DESIGN=$(cat "$BAT_PATH/charge_full_design" 2>/dev/null || echo 0)
        if [[ $CHARGE_DESIGN -gt 0 ]]; then
            BAT_HEALTH=$(( CHARGE_FULL * 100 / CHARGE_DESIGN ))
        fi
    fi

    if [[ $BAT_HEALTH -gt 0 ]]; then
        if [[ $BAT_HEALTH -ge 95 ]]; then
            pass_check "Battery Health" "${BAT_HEALTH}% (excellent)"
        elif [[ $BAT_HEALTH -ge 80 ]]; then
            warn_check "Battery Health" "${BAT_HEALTH}% (slightly low for new)"
        else
            fail_check "Battery Health" "${BAT_HEALTH}% (TOO LOW for new laptop!)"
        fi
    fi

    if [[ -f "$BAT_PATH/cycle_count" ]]; then
        CYCLE=$(cat "$BAT_PATH/cycle_count" 2>/dev/null || echo 'N/A')
        info_line "Cycle Count" "$CYCLE"
        if [[ "$CYCLE" =~ ^[0-9]+$ ]] && [[ $CYCLE -le 5 ]]; then
            pass_check "Cycle Count" "$CYCLE (new)"
        elif [[ "$CYCLE" =~ ^[0-9]+$ ]]; then
            warn_check "Cycle Count" "$CYCLE (high for new laptop)"
        fi
    fi
else
    info_line "Battery" "Not detected (desktop/VM)"
fi

if command -v upower &>/dev/null; then
    UPOWER_BAT=$(upower -e 2>/dev/null | grep BAT | head -1)
    if [[ -n "$UPOWER_BAT" ]]; then
        echo "" >> "$REPORT_FILE"
        echo "  Detail (upower):" >> "$REPORT_FILE"
        upower -i "$UPOWER_BAT" 2>/dev/null | grep -E "state|percentage|capacity|energy|technology" | while read -r line; do
            echo "    $line" >> "$REPORT_FILE"
        done
    fi
fi

# =============================================================================
# 5. FUNCTIONAL HARDWARE
# =============================================================================
progress "Checking functional hardware"
section_header "5. FUNCTIONAL HARDWARE"

# --- WiFi ---
WIFI_DETECTED=false
WIFI_INFO=""

if command -v nmcli &>/dev/null; then
    WIFI_DEV=$(nmcli -t -f DEVICE,TYPE device status 2>/dev/null | grep ":wifi$" | head -1 | cut -d: -f1 || echo '')
    if [[ -n "$WIFI_DEV" ]]; then
        WIFI_STATE=$(nmcli -t -f DEVICE,STATE device status 2>/dev/null | grep "^${WIFI_DEV}:" | cut -d: -f2 || echo '')
        WIFI_DETECTED=true
        WIFI_INFO="$WIFI_DEV ($WIFI_STATE)"
    fi
fi

if [[ "$WIFI_DETECTED" == "false" ]]; then
    for iface in /sys/class/net/*/; do
        name=$(basename "$iface")
        if [[ -d "${iface}wireless" ]] || [[ -d "${iface}phy80211" ]]; then
            WIFI_DETECTED=true
            WIFI_INFO="$name (via sysfs)"
            break
        fi
    done
fi

if [[ "$WIFI_DETECTED" == "false" ]]; then
    WIFI_HW=$(lspci 2>/dev/null | grep -iE "network|wireless|wifi" | head -1 || echo '')
    if [[ -n "$WIFI_HW" ]]; then
        WIFI_DETECTED=true
        WIFI_INFO="Hardware found: $WIFI_HW"
    fi
fi

if [[ "$WIFI_DETECTED" == "true" ]]; then
    pass_check "WiFi" "$WIFI_INFO"
else
    fail_check "WiFi" "NOT DETECTED"
fi

WIFI_HW=$(lspci 2>/dev/null | grep -iE "network|wireless|wifi" | head -1 || echo '')
if [[ -n "$WIFI_HW" ]]; then
    info_line "  WiFi Hardware" "$WIFI_HW"
fi

# --- Ethernet ---
ETH_DEV=$(ip link show 2>/dev/null | grep -oP '(?<=: )(en|eth)\S+(?=:)' | head -1 || echo '')
if [[ -n "$ETH_DEV" ]]; then
    ETH_STATUS=$(cat "/sys/class/net/$ETH_DEV/operstate" 2>/dev/null || echo 'N/A')
    pass_check "Ethernet" "$ETH_DEV ($ETH_STATUS)"
else
    info_line "Ethernet" "No Ethernet adapter detected"
fi

# --- Bluetooth ---
BT_DETECTED=false
if [[ -d /sys/class/bluetooth/hci0 ]]; then
    BT_ADDR=$(cat /sys/class/bluetooth/hci0/address 2>/dev/null || echo '')
    BT_DETECTED=true
    pass_check "Bluetooth" "Detected (hci0: $BT_ADDR)"
fi

if [[ "$BT_DETECTED" == "false" ]] && command -v rfkill &>/dev/null; then
    BT_RFKILL=$(rfkill list 2>/dev/null | grep -i bluetooth || echo '')
    if [[ -n "$BT_RFKILL" ]]; then
        BT_DETECTED=true
        pass_check "Bluetooth" "Detected (via rfkill)"
    fi
fi

if [[ "$BT_DETECTED" == "false" ]]; then
    warn_check "Bluetooth" "Not detected"
fi

# --- Audio ---
if [[ -f /proc/asound/cards ]]; then
    CARD_COUNT=$(grep -c "^\s*[0-9]" /proc/asound/cards 2>/dev/null || echo '0')
    if [[ $CARD_COUNT -gt 0 ]]; then
        pass_check "Audio" "$CARD_COUNT sound card(s)"
    else
        fail_check "Audio" "No sound cards detected"
    fi
fi

# --- Webcam ---
VIDEO_DEVS=$(ls /dev/video* 2>/dev/null | wc -l || echo '0')
if [[ $VIDEO_DEVS -gt 0 ]]; then
    pass_check "Webcam" "Detected ($VIDEO_DEVS device(s))"
else
    warn_check "Webcam" "Not detected"
fi

# --- Display ---
echo "" >> "$REPORT_FILE"
echo "  Display:" >> "$REPORT_FILE"
for card in /sys/class/drm/card*-*/; do
    if [[ -f "${card}status" ]]; then
        CONN_NAME=$(basename "$card")
        CONN_STATUS=$(cat "${card}status" 2>/dev/null || echo 'N/A')
        if [[ "$CONN_STATUS" == "connected" ]]; then
            MODES=$(head -1 "${card}modes" 2>/dev/null || echo 'N/A')
            pass_check "$CONN_NAME" "$MODES"
        fi
    fi
done

# --- USB ---
echo "" >> "$REPORT_FILE"
echo "  USB Controllers:" >> "$REPORT_FILE"
lspci 2>/dev/null | grep -i usb | while read -r line; do
    echo "    $line" >> "$REPORT_FILE"
done

USB_CONTROLLERS=$(lspci 2>/dev/null | grep -ci usb || echo '0')
info_line "USB Controllers" "$USB_CONTROLLERS"

# =============================================================================
# 6. SECURITY BASELINE
# =============================================================================
progress "Checking security baseline"
section_header "6. SECURITY BASELINE"

# Firewall
if command -v ufw &>/dev/null; then
    UFW_STATUS=$(ufw status 2>/dev/null | head -1 || echo 'N/A')
    if echo "$UFW_STATUS" | grep -qi "active"; then
        pass_check "Firewall (UFW)" "$UFW_STATUS"
    else
        warn_check "Firewall (UFW)" "$UFW_STATUS (not active)"
    fi
else
    warn_check "Firewall" "UFW not installed"
fi

# Disk encryption
CRYPT_DEVS=$(lsblk -o NAME,TYPE 2>/dev/null | grep crypt || echo '')
if [[ -n "$CRYPT_DEVS" ]]; then
    pass_check "LUKS Encryption" "Detected"
else
    warn_check "LUKS Encryption" "Not detected (consider enabling)"
fi

# Secure Boot
if command -v mokutil &>/dev/null; then
    SB=$(mokutil --sb-state 2>&1 || echo 'N/A')
    if echo "$SB" | grep -qi "enabled"; then
        pass_check "Secure Boot" "Enabled"
    else
        # info_line "Secure Boot" "$SB"
        pass_check "Secure Boot" "Not enabled"
    fi
fi

# =============================================================================
# 7. SYSTEM SERVICES
# =============================================================================
progress "Checking system services"
section_header "7. SYSTEM SERVICES"

SERVICES=("NetworkManager" "systemd-resolved" "systemd-timesyncd" "gdm")
for svc in "${SERVICES[@]}"; do
    SVC_STATUS=$(systemctl is-active "$svc" 2>/dev/null || echo 'not found')
    if [[ "$SVC_STATUS" == "active" ]]; then
        pass_check "$svc" "active"
    elif [[ "$SVC_STATUS" == "not found" ]]; then
        info_line "$svc" "not installed"
    else
        warn_check "$svc" "$SVC_STATUS"
    fi
done

# =============================================================================
# 8. PERFORMANCE BASELINE
# =============================================================================
progress "Running performance baseline"
section_header "8. PERFORMANCE BASELINE"

echo "  CPU Benchmark (5000 primes):" >> "$REPORT_FILE"
CPU_START=$(date +%s%N)
awk 'BEGIN{c=0;n=2;while(c<5000){p=1;for(i=2;i*i<=n;i++){if(n%i==0){p=0;break}};if(p)c++;n++}}' 2>/dev/null
CPU_END=$(date +%s%N)
CPU_TIME=$(( (CPU_END - CPU_START) / 1000000 ))
info_line "CPU Time (5000 primes)" "${CPU_TIME} ms"

echo "" >> "$REPORT_FILE"
echo "  Memory:" >> "$REPORT_FILE"
free -h 2>/dev/null | while read -r line; do
    echo "    $line" >> "$REPORT_FILE"
done

info_line "System Uptime" "$(uptime -p 2>/dev/null || echo 'N/A')"
info_line "Boot Time" "$(systemd-analyze 2>/dev/null | head -1 || echo 'N/A')"

# =============================================================================
# 9. SUMMARY
# =============================================================================
progress "Generating summary"
section_header "9. SUMMARY"

echo "" >> "$REPORT_FILE"
echo "  ┌─────────────────────────────────────────────┐" >> "$REPORT_FILE"
echo "  │  INSPECTION RESULT                          │" >> "$REPORT_FILE"
echo "  ├─────────────────────────────────────────────┤" >> "$REPORT_FILE"
printf "  │  %-17s : %-23s │\n" "PASS" "$PASS_COUNT" >> "$REPORT_FILE"
printf "  │  %-17s : %-23s │\n" "WARNING" "$WARN_COUNT" >> "$REPORT_FILE"
printf "  │  %-17s : %-23s │\n" "FAIL" "$FAIL_COUNT" >> "$REPORT_FILE"
echo "  ├─────────────────────────────────────────────┤" >> "$REPORT_FILE"

if [[ $FAIL_COUNT -eq 0 && $WARN_COUNT -eq 0 ]]; then
    echo "  │  ✓ PASSED — Ready for handover             │" >> "$REPORT_FILE"
elif [[ $FAIL_COUNT -eq 0 ]]; then
    echo "  │  ~ PASSED WITH NOTES                       │" >> "$REPORT_FILE"
else
    echo "  │  ✗ ISSUES FOUND — Action required           │" >> "$REPORT_FILE"
fi
echo "  └─────────────────────────────────────────────┘" >> "$REPORT_FILE"

echo "" >> "$REPORT_FILE"
echo "  CHECKLIST:" >> "$REPORT_FILE"
echo "  ─────────────────────────────────────────────" >> "$REPORT_FILE"
echo "  [ ] Specs match purchase order" >> "$REPORT_FILE"
echo "  [ ] OS installed and up-to-date" >> "$REPORT_FILE"
echo "  [ ] All hardware functional (WiFi, BT, Audio, Webcam)" >> "$REPORT_FILE"
echo "  [ ] Battery health OK" >> "$REPORT_FILE"
echo "  [ ] Disk health OK (SMART)" >> "$REPORT_FILE"
echo "  [ ] Security baseline set (firewall, encryption)" >> "$REPORT_FILE"
echo "  [ ] User account created" >> "$REPORT_FILE"
echo "  [ ] Standard software installed" >> "$REPORT_FILE"
echo "  [ ] Charger & accessories included" >> "$REPORT_FILE"
echo "  [ ] Asset tag applied" >> "$REPORT_FILE"

# Footer
echo "" >> "$REPORT_FILE"
separator
echo "  Report : $REPORT_FILE" >> "$REPORT_FILE"
echo "  Date   : $(date '+%Y-%m-%d %H:%M:%S %Z')" >> "$REPORT_FILE"
separator

# =============================================================================
# DONE
# =============================================================================
echo ""
echo -e "${GREEN}${BOLD}════════════════════════════════════════════════${NC}"
echo -e "${GREEN}  ✓ Inspection complete!${NC}"
echo ""
echo -e "  Results: ${GREEN}PASS: $PASS_COUNT${NC} | ${YELLOW}WARN: $WARN_COUNT${NC} | ${RED}FAIL: $FAIL_COUNT${NC}"
echo ""

if [[ $FAIL_COUNT -eq 0 ]]; then
    echo -e "  ${GREEN}ALL GOOD${NC} — Laptop ready for handover."
else
    echo -e "  ${RED}ISSUES FOUND${NC} — Check report for details."
fi

echo ""
echo -e "  Report: ${CYAN}$REPORT_FILE${NC}"
echo -e "${GREEN}${BOLD}════════════════════════════════════════════════${NC}"
echo ""
