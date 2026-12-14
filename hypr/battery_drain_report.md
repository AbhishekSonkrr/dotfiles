# Arch Linux + Hyprland Battery Drain Diagnostic Report

__Generated:__ 2026-12-06  
__System:__ AMD Ryzen 5 5600H (Radeon Graphics iGPU) + NVIDIA GeForce RTX 3050 Mobile (dGPU)  
__Compositor:__ Hyprland (modular Lua config at `~/.config/hypr/`)

---
## Executive Summary

Your fast battery drain is primarily caused by two factors:

1. __NVIDIA RTX 3050 dGPU stays powered ON continuously (`active`):__ Hyprland and `hyprpolkitagent` are holding `/dev/nvidia0` and `/dev/nvidiactl` open because `AQ_DRM_DEVICES` is unset, and `NVreg_DynamicPowerManagement` is not configured in `/etc/modprobe.d/`.
2. __Physical battery degradation (~61.4% health):__ `BAT0` currently holds __38.7 Wh__ at full charge compared to its __63.0 Wh__ design capacity.

---

## 1. Observed System Diagnostics

### Hardware
* __CPU:__ AMD Ryzen 5 5600H with Radeon Graphics (12 threads)
* __CPU Governor / EPP:__ `powersave` / `balance_power`
* __iGPU (`04:00.0`):__ AMD Cezanne Radeon Vega Series (`/dev/dri/by-path/pci-0000:04:00.0-card` -> `card1`)
* __dGPU (`01:00.0`):__ NVIDIA GeForce RTX 3050 Mobile (`/dev/dri/by-path/pci-0000:01:00.0-card` -> `card2`)
* __Display (`eDP-1`):__ `1920x1080@60.00Hz`

### Battery Status (`/sys/class/power_supply/BAT0`)
| Metric | Value | Notes |
| :--- | :--- | :--- |
| Status | `Discharging` | — |
| Capacity | `52%` | — |
| Current Draw (`power_now`) | `10.59 W` (`10594000` uW) | Measured at light/idle load |
| Current Energy (`energy_now`) | `20.09 Wh` | — |
| Full Charge (`energy_full`) | `38.72 Wh` | Degraded from design capacity |
| Design Capacity (`energy_full_design`) | `63.04 Wh` | __~61.4% battery health remaining__ |

### NVIDIA Runtime Power Management
* `/sys/bus/pci/devices/0000:01:00.0/power/runtime_status`: __`active`__
* `/sys/bus/pci/devices/0000:01:00.0/power/control`: __`on`__
* Loaded kernel modules: `nvidia_drm`, `nvidia_uvm`, `nvidia_modeset`, `nvidia`
* Processes holding `/dev/nvidia0` and `/dev/nvidiactl`:
  * `Hyprland` (`PID 1357`)
  * `hyprpolkitagent` (`PID 1434`)
* `NVreg_DynamicPowerManagement`: __Not configured__ in `/etc/modprobe.d/` or `/usr/lib/modprobe.d/`.

### Power Management Services
* Installed packages: `tlp` (`1.11.0-1`), `tlp-pd` (`1.11.0-1`)
* `tlp.service`: __Enabled and active__ (`active (exited)`)

### Hyprland Configuration Findings
* `~/.config/hypr/sections/env.lua`: `AQ_DRM_DEVICES` is not set, so Hyprland/Aquamarine opens both the AMD iGPU and NVIDIA dGPU.
* `~/.config/hypr/sections/appearance.lua`:
  * `active_opacity = 0.88`, `inactive_opacity = 0.82`
  * `blur`: `enabled = true`, `size = 6`, `passes = 3`, `vibrancy = 0.28`
  * `shadow`: `enabled = true`, `range = 12`, `render_power = 3`
  * `animations`: `enabled = true`

---

## 2. Recommended Fixes (Ordered by Impact)

### Step 1: Pin Hyprland to the AMD iGPU
Prevent Hyprland from opening the NVIDIA card by adding the persistent PCI path of your AMD iGPU to `~/.config/hypr/sections/env.lua`:

```lua
hl.env("AQ_DRM_DEVICES", "/dev/dri/by-path/pci-0000:04:00.0-card")
```

> Using `/dev/dri/by-path/` ensures the setting stays valid even if `card1`/`card2` numbering changes across reboots. You can still run heavy apps or games on the RTX 3050 on demand using `prime-run`.

---

### Step 2: Enable NVIDIA Runtime D3 (RTD3) Power Management
Allow the RTX 3050 to power down completely (`D3cold`) when idle by creating `/etc/modprobe.d/nvidia-pm.conf`:

```conf
options nvidia NVreg_DynamicPowerManagement=0x02
```

Rebuild your initramfs and reboot:

```bash
sudo mkinitcpio -P
sudo reboot
```

After rebooting, verify that the dGPU suspends when no NVIDIA-offloaded app is running:

```bash
cat /sys/bus/pci/devices/0000:01:00.0/power/runtime_status
# Expected output: suspended
```

Also verify no compositor processes are holding `/dev/nvidia*`:

```bash
fuser -v /dev/nvidia*
```

---

### Step 3: Reduce Hyprland GPU Compositor Overhead
In `~/.config/hypr/sections/appearance.lua`, multi-pass blur (`passes = 3`), drop shadows, and global transparency increase iGPU wakeups and power draw. To save power on battery:

* Lower `blur.passes` from `3` to `1` (or disable blur/shadows while on battery).
* Explicitly set `misc = { vfr = true }` in your Hyprland config to ensure Variable Frame Rate is active when the screen is static.

---

### Step 4: Optional TLP Battery Tuning
`tlp.service` is already running and `tlp-pd` is installed. If you want more aggressive savings on battery:

* Switch to the power-saver profile when unplugged:
  ```bash
  powerprofilesctl set power-saver
  ```
* Or configure `/etc/tlp.conf` for battery mode:
  ```conf
  CPU_ENERGY_PERF_POLICY_ON_BAT=power
  CPU_BOOST_ON_BAT=0
  ```
  Then apply with `sudo tlp start`.

---

## 3. Monitoring Power Draw After Changes

Check live battery wattage anytime with:

```bash
awk '{printf "%.2f W\n", $1/1e6}' /sys/class/power_supply/BAT0/power_now
```

Or inspect detailed wakeups and device power states with `powertop` (if installed via `sudo pacman -S powertop`).
