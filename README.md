# VBS-Toggle

[![Platform](https://img.shields.io/badge/platform-Windows%2010%20%7C%2011-0078D6.svg)](#requirements)
[![Version](https://img.shields.io/badge/version-1.4.5-informational.svg)](#changelog)
[![Admin Required](https://img.shields.io/badge/privileges-Administrator-orange.svg)](#requirements)

A lightweight, self-contained Windows batch + PowerShell utility that toggles **Virtualization-Based Security (VBS)** and the **Windows hypervisor** off and on—while also giving you quick diagnostics for **TPM**, **Secure Boot**, and **GPT/UEFI** boot readiness.

It runs from a single `.bat` file with a cached, color-coded live status banner, confirms before making changes, logs every Disable/Restore run, and automatically snapshots your original settings so you can roll back cleanly at any time.

> **Security notice:** Disabling VBS lowers Windows' built-in virtualization protections (Memory Integrity, Credential Guard, System Guard, Windows Hello, KeyGuard, and related features). Only use this on a machine where you understand and accept that trade-off. You can restore your original settings anytime with **option 2**.

---

## Table of Contents

- [Menu overview](#menu-overview)
- [Requirements](#requirements)
- [Quick start](#quick-start)
- [Recommended workflow](#recommended-workflow)
- [What option 1 modifies](#what-option-1-modifies)
- [Backups, logs & restore behavior](#backups-logs--restore-behavior)
- [Windows 10 / 11 compatibility notes](#windows-10--11-compatibility-notes)
- [Important notes & side effects](#important-notes--side-effects)
- [Troubleshooting](#troubleshooting)
- [Changelog](#changelog)
- [Disclaimer](#disclaimer)

---

## Menu overview

The top of the menu displays a cached, color-coded status banner for **Hypervisor**, **TPM**, and **Secure Boot** (Green = good/ready, Yellow = attention/not ready, Red = needs action). It refreshes at startup and after options **1**, **2**, **4**, or **5**.

| Option | Action | Details |
| :---: | :--- | :--- |
| **1** | **Disable all** | Saves a backup of your current state (including `bcdedit` values), then turns off VBS, Memory Integrity (HVCI), Credential Guard, System Guard, Windows Hello, KeyGuard, and the hypervisor. Also disables Hyper-V, Virtual Machine Platform, Hypervisor Platform, Windows Sandbox, and hibernation. **Requires a restart.** |
| **2** | **Restore protections** | Restores the exact allow-listed registry values, `DeviceGuardPolicy.reg` (if present), saved `bcdedit` values, Windows optional features, and hibernation state saved before option 1. If no backup exists, it applies Windows defaults instead. **Requires a restart.** |
| **3** | **Check VBS/hypervisor status** | Run after a restart. Prints last boot time, `HypervisorPresent`, `Win32_DeviceGuard` VBS status, running security services, and active `bcdedit` values. Detects VM guests to avoid false-positive `NOT READY` warnings. Green **READY** means the hypervisor is off. |
| **4** | **TPM / Secure Boot status** | Shows both states, prints the TPM spec version, and prompts before attempting auto-provisioning / `Initialize-Tpm` if the TPM is present in firmware but not ready. |
| **5** | **Check disk is GPT / boot mode** | Optional diagnostic for the boot disk. Checks BitLocker encryption status before offering a read-only `mbr2gpt /validate` check, and only converts if you explicitly type `CONVERT`. |
| **6** | **Reboot into UEFI firmware setup** | Reboots directly into your BIOS/UEFI setup screen (`shutdown /r /fw /t 3`) where TPM and Secure Boot are toggled. |
| **7** | **Restart now** | Restarts the PC immediately (`Restart-Computer -Force`) so changes from option 1 or 2 take effect. |
| **8** | **Exit** | Closes the menu. |
| **C** | **Turn off CPU virtualization (guided)** | Checks whether Intel VT-x / AMD SVM is on, shows which setting to disable, and asks before rebooting into UEFI setup. It does **not** change the BIOS itself. |
| **H / ?** | **Help** | Displays the in-tool guide, recommended step order, and color legend. |

---

## Requirements

- **OS:** Windows 10 or Windows 11 (including recent 24H2 / 25H2 / 26H2 builds)
- **Privileges:** Administrator rights (the script requests UAC elevation automatically)
- **Firmware:** UEFI system if you plan to use Secure Boot or option 6

---

## Quick start

### Option A: Download from GitHub

1. Open **`VBS-Toggle.bat`** in this repository and click **Download raw file** (top-right download icon).
2. Double-click the downloaded file.
3. Click **Yes** on the Administrator (UAC) prompt.

> If Windows SmartScreen appears, click **More info** -> **Run anyway**. This is standard for downloaded scripts—feel free to open the file in Notepad first to review every line.

### Option B: Download and launch via PowerShell

Open **PowerShell** and run:

    $f="$env:TEMP\VBS-Toggle.bat"; irm https://raw.githubusercontent.com/tiegamesout/VBS-Toggle/main/VBS-Toggle.bat -OutFile $f; Start-Process $f

This downloads the script to disk first rather than executing it in memory. To inspect it before running, run only the `irm ... -OutFile $f` portion, open `$f` in Notepad, and then run `Start-Process $f`.

### Option C: Clone the repository

    git clone https://github.com/tiegamesout/VBS-Toggle.git
    cd VBS-Toggle
    .\VBS-Toggle.bat

---

## Recommended workflow

1. Run **4** to check **TPM** and **Secure Boot** status. Red means it needs to be enabled in firmware.
2. If anything is red, run **6** to reboot into UEFI setup:
   - Enable TPM (usually named **Intel PTT**, **AMD fTPM**, or **Security Device Support**).
   - Enable Secure Boot (**Boot** or **Security** tab -> OS type set to **Windows UEFI**).
   - Save and exit, then reopen the tool and run **4** to confirm.
3. If Secure Boot reports **UNSUPPORTED**, run **5** to check whether your boot disk is **MBR** or **GPT** and verify your boot mode.
4. Run **1** to disable VBS and the hypervisor, then **7** to restart.
5. After rebooting, reopen the tool and run **3**. It should report green **READY** (or yellow **VM DETECTED** when testing inside a VM).
6. Whenever you want to revert everything, run **2** and restart.

---

## What option 1 modifies

### Registry (`HKLM`)

- `SYSTEM\CurrentControlSet\Control\DeviceGuard`
  - `EnableVirtualizationBasedSecurity` -> `0`
  - `HyperVVirtualizationBasedSecurityOptout` -> `1`
- `SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\*` (`Enabled` -> `0`)
  - `HypervisorEnforcedCodeIntegrity`
  - `WindowsHello`
  - `KeyGuard`
  - `SystemGuard`
- `SYSTEM\CurrentControlSet\Control\Lsa`
  - `LsaCfgFlags` -> `0`
- `SOFTWARE\Policies\Microsoft\Windows\DeviceGuard`
  - Backed up to `DeviceGuardPolicy.reg` first, cleared, and `LsaCfgFlags` set to `0`

### Boot configuration (`bcdedit`) & power

- Sets `hypervisorlaunchtype` to `off` (global, `{current}`, and `{default}`)
- Sets `vsmlaunchtype` to `Off`
- Runs `powercfg /h off` (disables hibernation and Fast Startup)

### Windows optional features

- `VirtualMachinePlatform`
- `HypervisorPlatform`
- `Microsoft-Hyper-V-All`
- `Containers-DisposableClientVM`

---

## Backups, logs & restore behavior

Every run of **option 1** saves a timestamped raw backup under `C:\ProgramData\VBS-Toggle\<yyyyMMdd-HHmmss>\` and writes a session transcript under `C:\ProgramData\VBS-Toggle\logs\`:

- **`state.json`** — Exact pre-change registry values, enabled optional features, hibernation state, and original `bcdedit` values (`HypervisorLaunch` / `VsmLaunch`). If a `state.json` already exists, it is preserved so your original snapshot is not overwritten.
- **`DeviceGuardPolicy.reg`** — Copy of `HKLM\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard` (if present before Disable), used by option 2 to restore policy settings.
- **Timestamped folder (`yyyyMMdd-HHmmss\`)** — Raw exports of `DeviceGuard.reg`, `DeviceGuardPolicy.reg` (if present), and `bcd.bak`.

When you run **option 2**:
- Only the known registry targets defined in the script are restored (unknown entries are skipped).
- If `DeviceGuardPolicy.reg` exists, the policy key is cleared and re-imported from backup; otherwise the temporary `LsaCfgFlags` value is removed.
- Saved `hypervisorlaunchtype` and `vsmlaunchtype` values are restored (falling back to `auto` / deleting `vsmlaunchtype` for older backups or when no backup exists).
- Backup files (`state.json` and `DeviceGuardPolicy.reg`) are only removed if **every** restore step succeeds without errors; otherwise they are kept so you can retry.

---

## Windows 10 / 11 compatibility notes

This tool supports both **Windows 10** and **Windows 11** (including recent builds such as **24H2**, **25H2**, and **26H2**). On most personal PCs without UEFI locks or managed policies, option 1 disables VBS and the hypervisor as expected. A few edge cases to keep in mind:

- **UEFI-locked Credential Guard:** If Credential Guard was enabled with a UEFI lock, registry edits and `bcdedit /set hypervisorlaunchtype off` cannot disable it alone. Use Microsoft's `SecConfig.efi` (`DISABLE-LSA-ISO`) confirmation process or Microsoft's Device Guard/Credential Guard Readiness Tool (`DG_Readiness_Tool_v3.6.ps1 -Disable -AutoReboot`).
- **Windows 11 25H2 / 26H2 persistence:** On some newer Windows 11 builds, VBS or the hypervisor may remain loaded even after disabling Hyper-V, Memory Integrity, and `hypervisorlaunchtype`. In those cases, Microsoft's Readiness Tool or adjusting Group Policy / Intune settings is typically required.
- **Windows Home editions & older Windows 10 builds:** Hyper-V is not included on Windows Home (missing optional features are skipped automatically). On some older or stripped Windows 10 builds, `Win32_DeviceGuard` may fail to query; option 3 handles that gracefully with a warning.

---

## Important notes & side effects

- **TPM and Secure Boot live in motherboard firmware.** Windows cannot toggle them directly—this tool can only inspect them, attempt TPM provisioning (after asking), and reboot you into UEFI setup.
- **Hypervisor-dependent tools will stop working after option 1.** WSL2, Docker Desktop (WSL2 backend), Hyper-V VMs, and Windows Sandbox require the hypervisor. Option 2 re-enables them.
- **CPU virtualization (option C) is a firmware setting.** With it off, WSL2, Hyper-V, Android emulators and most VMware / VirtualBox VMs won't run. Option 2 does not turn it back on, so re-enable it in UEFI yourself. Have your BitLocker recovery key handy. If a hypervisor is running, run option 1 and restart first.
- **Credential Guard with UEFI lock** cannot be turned off by registry changes alone. The tool checks both `Control\Lsa` and `Policies\Microsoft\Windows\DeviceGuard` for `LsaCfgFlags = 1` and warns you if detected.
- **Work or school PCs** managed by Group Policy or Intune may re-enable VBS automatically after reboot or policy refresh.
- **Option 5 (`mbr2gpt /convert`) modifies your boot disk.** BitLocker must be fully decrypted first (the tool checks this automatically). Back up your data first. After converting from MBR to GPT, you **must** switch your firmware to UEFI mode or Windows will not boot. The script requires you to type `CONVERT` explicitly before proceeding.
- **Option 7 forces a restart** (`Restart-Computer -Force`)—save any open work first.

---

## Troubleshooting

**Status still says `NOT READY` after a restart**
- If you are running inside a **Virtual Machine**, `HypervisorPresent: True` is expected (it reports the VM host). Option 3 will display yellow **VM DETECTED** when `VBS status: 0` and `hypervisorlaunchtype` is `Off`.
- Credential Guard may be UEFI-locked.
- Group Policy or Intune may be enforcing VBS.
- WSL2, Docker, or another VM feature may have re-enabled the hypervisor.
- Confirm you performed a full **Restart** (not a sign-out or Fast Startup shutdown).

**`Secure Boot: UNSUPPORTED`**
- Your PC is booting in Legacy/CSM mode, or does not support UEFI. Run **5** to check the boot disk, convert to GPT if necessary, then enable UEFI mode and disable CSM in firmware.

**Option 6 (reboot to UEFI) does nothing**
- `shutdown /r /fw` only works on UEFI systems. On legacy BIOS boards, press your motherboard's setup key (typically `Del`, `F2`, or `F10`) during startup.

**TPM says not present**
- Enable it in firmware first (option **6**), save and reboot, then run option **4** again.

---

## Changelog

### Unreleased

**Added**
- Option **C**: guided way to turn off CPU virtualization (VT-x / SVM) through UEFI setup

### v1.4.5 — 2026-12-20

**Added**
- Option 3 now displays active `bcdedit` values (`hypervisorlaunchtype` and `vsmlaunchtype`)
- Option 3 now detects common VM hosts and reports yellow **VM DETECTED** instead of a false red **NOT READY** when `VBS status: 0` and `hypervisorlaunchtype` is `Off`
- `state.json` now saves and restores original `HypervisorLaunch` and `VsmLaunch` values (backward-compatible with older backups)
- Option 4 now asks `(y/N)` before attempting TPM auto-provisioning / `Initialize-Tpm`

**Changed**
- Option 1 now explicitly sets `HKLM\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard\LsaCfgFlags = 0` after backing up `DeviceGuardPolicy.reg`; option 2 restores the original policy key or cleans up `LsaCfgFlags`
- Status banner is now cached and only refreshes at startup and after options **1**, **2**, **4**, or **5**

### v1.4.4 — 2026-12-20

**Added**
- Option 2 now re-imports `DeviceGuardPolicy.reg` when a policy backup existed before Disable
- Credential Guard UEFI-lock warning now checks `HKLM\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard\LsaCfgFlags` in addition to `Control\Lsa`

**Changed**
- Backup cleanup on Restore now removes `DeviceGuardPolicy.reg` alongside `state.json` only when all restore steps succeed

### v1.4.3

- Added session transcript logging under `C:\ProgramData\VBS-Toggle\logs\`
- Added BitLocker decryption check before `mbr2gpt` in option 5
- Added allow-list validation and error-safe `state.json` retention on Restore
- Added color-coded live status banner and error handling for `Win32_DeviceGuard` queries

### v1.3.0 — 2026-12-20

**Added**
- Automatic backup of current settings (`state.json`, `.reg` exports, and `bcd.bak`) before Disable
- Warning when Credential Guard appears UEFI-locked
- Troubleshooting hints when the hypervisor remains active after restart

**Changed**
- Renamed "Enable all" to **"Restore protections"** so it restores your saved snapshot rather than overwriting with defaults
- Screen clears between menu loops and waits for Enter

**Fixed**
- UAC elevation failing on file paths containing apostrophes
- `mbr2gpt` now targets the boot disk explicitly
- Restore now covers `SystemGuard` and Hyper-V/Containers optional features

---

## Disclaimer

This tool modifies Windows security settings and boot configuration. It is provided **as-is**, without warranty of any kind. Back up important data before making changes, and use it at your own risk.
### v1.4.5 — 2026-12-30

**Fixed**
- Stopped Option 1 (**Disable all**) and the Option 2 default fallback from disabling `WindowsHello` and `KeyGuard` scenarios, preventing Windows Hello PINs, biometrics, and passkeys from breaking after reboot
- Kept `WindowsHello` and `KeyGuard` in the restore allow-list so users with older `state.json` backups can still restore them cleanly without `SKIP` errors

**Changed**
- Updated the Option 1 notice and Help screen to confirm Windows Hello and KeyGuard remain enabled
