# Asset Inspection Scripts — Ubuntu 24 LTS

Bash scripts for laptop hardware inspection.

## Workflow

```
Clearance (resign):  sudo bash inspect-clearance.sh  →  reimage  →  done
New laptop:          sudo bash inspect-new-laptop.sh  →  handover
```

## Scripts

### `inspect-clearance.sh` — Clearance / Asset Return
Inspects returned laptops from departing employees. Focus: **hardware health only**.

Checks: hardware identity, disk SMART health, battery health %, functional hardware (WiFi, Bluetooth, Audio, Webcam, Display, USB), user data size (for backup coordination).

After passing inspection → laptop gets reimaged with fresh Ubuntu install.

### `inspect-new-laptop.sh` — New Laptop Inspection
Inspects new/reimaged laptops before employee handover. PASS/WARN/FAIL scoring.

Checks: hardware specs, OS & BIOS/firmware, disk SMART + speed test, battery health, functional hardware, security baseline, system services, performance baseline.

## Usage

```bash
sudo bash inspect-clearance.sh     # clearance inspection
sudo bash inspect-new-laptop.sh    # new/reimaged laptop inspection
```

Reports saved to `reports/` as `.txt` files.

## Requirements

- **OS:** Ubuntu 24.04 LTS
- **Privileges:** `sudo`  
- **Optional:** `smartmontools` for disk SMART health (`sudo apt install smartmontools`)
- No other additional tools required — scripts use built-in Ubuntu tools only

## Notes

- Scripts are **read-only** — they do not modify the system
- WiFi detected via `nmcli` (built-in), not `iw` (not installed by default)
- Bluetooth detected via `sysfs`/`rfkill` (works under sudo)
