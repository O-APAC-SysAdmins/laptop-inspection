#!/bin/bash
# =============================================================================
# LAPTOP CLEARANCE / ASSET RETURN - HARDWARE INSPECTION
# For inspecting laptops returned by departing employees (Ubuntu 24 LTS)
# =============================================================================
# Usage: sudo bash inspect-clearance.sh
# Output: reports/clearance_<inventory>_<timestamp>.txt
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
echo "  LAPTOP CLEARANCE - HARDWARE INSPECTION"
echo "  Ubuntu 24 LTS"
echo "============================================="
echo -e "${NC}"

read -rp "Inventory Number  : " INV_NUMBER
read -rp "Inspector Name    : " INSPECTOR
read -rp "Physical Notes    : " PHYSICAL_NOTES

# --- Build report filename with inventory number ---
SAFE_INV=$(echo "${INV_NUMBER:-unknown}" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9._-]/-/g')
REPORT_FILE="${REPORT_DIR}/clearance_${SAFE_INV}_${TIMESTAMP}.txt"

echo ""
echo -e "${GREEN}Starting hardware inspection...${NC}"
echo ""

# =============================================================================
# REPORT HEADER
# =============================================================================
{
    echo "╔═══════════════════════════════════════════════════════════════════════════╗"
    echo "║           LAPTOP CLEARANCE - HARDWARE INSPECTION REPORT                 ║"
    echo "╚═══════════════════════════════════════════════════════════════════════════╝"
    echo ""
    echo "  Date              : $(date '+%Y-%m-%d %H:%M:%S %Z')"
    echo "  Inventory Number  : ${INV_NUMBER:-N/A}"
    echo "  Inspector         : ${INSPECTOR:-N/A}"
    echo "  Physical Notes    : ${PHYSICAL_NOTES:-None}"
} > "$REPORT_FILE"

# =============================================================================
# 1. HARDWARE IDENTITY (for asset inventory)
# =============================================================================
progress "Checking hardware identity"
section_header "1. HARDWARE IDENTITY"

MANUFACTURER=$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null || echo 'N/A')
PRODUCT_NAME=$(cat /sys/class/dmi/id/product_name 2>/dev/null || echo 'N/A')
SERIAL=$(cat /sys/class/dmi/id/product_serial 2>/dev/null || echo 'N/A')
CPU_MODEL=$(grep -m1 'model name' /proc/cpuinfo 2>/dev/null | cut -d: -f2 | xargs || echo 'N/A')
CPU_CORES=$(nproc 2>/dev/null || echo 'N/A')
TOTAL_RAM=$(free -h 2>/dev/null | awk '/Mem:/{print $2}' || echo 'N/A')

info_line "Hostname" "$(hostname 2>/dev/null || echo 'N/A')"
info_line "Manufacturer" "$MANUFACTURER"
info_line "Model" "$PRODUCT_NAME"
info_line "Serial Number" "$SERIAL"
info_line "CPU" "$CPU_MODEL"
info_line "CPU Cores" "$CPU_CORES"
info_line "Total RAM" "$TOTAL_RAM"

echo "  Storage:" >> "$REPORT_FILE"
lsblk -dno NAME,SIZE,MODEL 2>/dev/null | grep -vE "loop|sr" | while read -r line; do
    echo "    $line" >> "$REPORT_FILE"
done

# =============================================================================
# 2. DISK HEALTH
# =============================================================================
progress "Checking disk health"
section_header "2. DISK HEALTH"

echo "  Disk Usage:" >> "$REPORT_FILE"
df -h --output=target,size,used,avail,pcent / 2>/dev/null | while read -r line; do
    echo "    $line" >> "$REPORT_FILE"
done

# SMART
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
        fi

        REALLOC=$(smartctl -A "/dev/$disk" 2>/dev/null | grep -i "reallocated" | head -1 || echo "")
        if [[ -n "$REALLOC" ]]; then
            REALLOC_VAL=$(echo "$REALLOC" | awk '{print $NF}')
            if [[ "$REALLOC_VAL" == "0" ]]; then
                pass_check "  Reallocated Sectors" "0"
            else
                fail_check "  Reallocated Sectors" "$REALLOC_VAL (BAD SECTORS!)"
            fi
        fi

        TEMP=$(smartctl -A "/dev/$disk" 2>/dev/null | grep -i "temperature" | head -1 || echo "")
        if [[ -n "$TEMP" ]]; then
            TEMP_VAL=$(echo "$TEMP" | awk '{print $NF}')
            info_line "  Temperature" "${TEMP_VAL}°C"
        fi
    done
else
    warn_check "SMART" "smartmontools not installed (sudo apt install smartmontools)"
fi

# =============================================================================
# 3. BATTERY HEALTH
# =============================================================================
progress "Checking battery"
section_header "3. BATTERY HEALTH"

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
            info_line "Current Capacity" "$(echo "scale=1; $ENERGY_FULL / 1000000" | bc 2>/dev/null || echo 'N/A') Wh"
        fi
    elif [[ -f "$BAT_PATH/charge_full" && -f "$BAT_PATH/charge_full_design" ]]; then
        CHARGE_FULL=$(cat "$BAT_PATH/charge_full" 2>/dev/null || echo 0)
        CHARGE_DESIGN=$(cat "$BAT_PATH/charge_full_design" 2>/dev/null || echo 0)
        if [[ $CHARGE_DESIGN -gt 0 ]]; then
            BAT_HEALTH=$(( CHARGE_FULL * 100 / CHARGE_DESIGN ))
        fi
    fi

    if [[ $BAT_HEALTH -gt 0 ]]; then
        if [[ $BAT_HEALTH -ge 80 ]]; then
            pass_check "Battery Health" "${BAT_HEALTH}% (good)"
        elif [[ $BAT_HEALTH -ge 50 ]]; then
            warn_check "Battery Health" "${BAT_HEALTH}% (degraded)"
        else
            fail_check "Battery Health" "${BAT_HEALTH}% (replace recommended)"
        fi
    fi

    if [[ -f "$BAT_PATH/cycle_count" ]]; then
        info_line "Cycle Count" "$(cat "$BAT_PATH/cycle_count" 2>/dev/null || echo 'N/A')"
    fi
else
    info_line "Battery" "Not detected (desktop/VM)"
fi

# upower summary
if command -v upower &>/dev/null; then
    UPOWER_BAT=$(upower -e 2>/dev/null | grep BAT | head -1)
    if [[ -n "$UPOWER_BAT" ]]; then
        echo "" >> "$REPORT_FILE"
        echo "  Detail (upower):" >> "$REPORT_FILE"
        upower -i "$UPOWER_BAT" 2>/dev/null | grep -E "state|percentage|capacity|energy-full" | while read -r line; do
            echo "    $line" >> "$REPORT_FILE"
        done
    fi
fi

# =============================================================================
# 4. FUNCTIONAL HARDWARE CHECK
# =============================================================================
progress "Checking functional hardware"
section_header "4. FUNCTIONAL HARDWARE"

# --- WiFi ---
# Method 1: nmcli (default on Ubuntu 24)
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

# Method 2: sysfs fallback
if [[ "$WIFI_DETECTED" == "false" ]]; then
    for iface in /sys/class/net/*/; do
        name=$(basename "$iface")
        if [[ -d "${iface}wireless" ]] || [[ -d "${iface}phy80211" ]]; then
            WIFI_DETECTED=true
            WIFI_INFO="$name (detected via sysfs)"
            break
        fi
    done
fi

# Method 3: lspci fallback
if [[ "$WIFI_DETECTED" == "false" ]]; then
    WIFI_HW=$(lspci 2>/dev/null | grep -iE "network|wireless|wifi" | head -1 || echo '')
    if [[ -n "$WIFI_HW" ]]; then
        WIFI_DETECTED=true
        WIFI_INFO="Hardware present: $WIFI_HW"
    fi
fi

if [[ "$WIFI_DETECTED" == "true" ]]; then
    pass_check "WiFi" "$WIFI_INFO"
else
    fail_check "WiFi" "NOT DETECTED"
fi

# WiFi hardware info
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

# Method 1: sysfs (works under sudo)
if [[ -d /sys/class/bluetooth/hci0 ]]; then
    BT_ADDR=$(cat /sys/class/bluetooth/hci0/address 2>/dev/null || echo '')
    BT_DETECTED=true
    pass_check "Bluetooth" "Detected (hci0: $BT_ADDR)"
fi

# Method 2: rfkill fallback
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
else
    warn_check "Audio" "/proc/asound/cards not found"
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
USB_CONTROLLERS=$(lspci 2>/dev/null | grep -ci usb || echo '0')
info_line "USB Controllers" "$USB_CONTROLLERS"

# =============================================================================
# 5. DATA SIZE (for backup coordination with user)
# =============================================================================
progress "Checking data size"
section_header "5. USER DATA (for backup coordination)"

echo "  Note: This laptop will be reimaged. Confirm user has backed up important data." >> "$REPORT_FILE"
echo "" >> "$REPORT_FILE"

for homedir in /home/*/; do
    if [[ -d "$homedir" ]]; then
        USER_NAME=$(basename "$homedir")
        HOME_SIZE=$(du -sh "$homedir" 2>/dev/null | cut -f1 || echo 'N/A')
        info_line "User: $USER_NAME" "Total: $HOME_SIZE"
    fi
done

TOTAL_HOME=$(du -sh /home/ 2>/dev/null | cut -f1 || echo 'N/A')
echo "" >> "$REPORT_FILE"
info_line "TOTAL /home" "$TOTAL_HOME"

# =============================================================================
# 6. SUMMARY
# =============================================================================
progress "Generating summary"
section_header "6. SUMMARY"

echo "" >> "$REPORT_FILE"
echo "  ┌─────────────────────────────────────────────┐" >> "$REPORT_FILE"
echo "  │  HARDWARE INSPECTION RESULT                 │" >> "$REPORT_FILE"
echo "  ├─────────────────────────────────────────────┤" >> "$REPORT_FILE"
printf "  │  %-17s : %-23s │\n" "PASS" "$PASS_COUNT" >> "$REPORT_FILE"
printf "  │  %-17s : %-23s │\n" "WARNING" "$WARN_COUNT" >> "$REPORT_FILE"
printf "  │  %-17s : %-23s │\n" "FAIL" "$FAIL_COUNT" >> "$REPORT_FILE"
echo "  ├─────────────────────────────────────────────┤" >> "$REPORT_FILE"

if [[ $FAIL_COUNT -eq 0 && $WARN_COUNT -eq 0 ]]; then
    echo "  │  ✓ HARDWARE OK — Ready for reimage         │" >> "$REPORT_FILE"
elif [[ $FAIL_COUNT -eq 0 ]]; then
    echo "  │  ~ OK WITH NOTES — Can proceed to reimage  │" >> "$REPORT_FILE"
else
    echo "  │  ✗ ISSUES FOUND — Fix before reimage        │" >> "$REPORT_FILE"
fi
echo "  └─────────────────────────────────────────────┘" >> "$REPORT_FILE"

echo "" >> "$REPORT_FILE"
echo "  CHECKLIST:" >> "$REPORT_FILE"
echo "  ─────────────────────────────────────────────" >> "$REPORT_FILE"
echo "  [ ] Hardware OK (disk, battery, WiFi, etc)" >> "$REPORT_FILE"
echo "  [ ] User has backed up personal data" >> "$REPORT_FILE"
echo "  [ ] Charger & accessories returned" >> "$REPORT_FILE"
echo "  [ ] Physical condition checked" >> "$REPORT_FILE"
echo "  [ ] Ready for reimage" >> "$REPORT_FILE"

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
echo -e "${GREEN}  ✓ Hardware inspection complete!${NC}"
echo ""
echo -e "  Results: ${GREEN}PASS: $PASS_COUNT${NC} | ${YELLOW}WARN: $WARN_COUNT${NC} | ${RED}FAIL: $FAIL_COUNT${NC}"
echo ""

if [[ $FAIL_COUNT -eq 0 ]]; then
    echo -e "  ${GREEN}HARDWARE OK${NC} — Laptop ready for reimage."
else
    echo -e "  ${RED}ISSUES FOUND${NC} — Check report for details."
fi

echo ""
echo -e "  Report: ${CYAN}$REPORT_FILE${NC}"
echo -e "${GREEN}${BOLD}════════════════════════════════════════════════${NC}"
echo ""
