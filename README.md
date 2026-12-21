# VBS-Toggle

[![Platform](https://img.shields.io/badge/platform-Windows%2010%20%7C%2011-0078D6.svg)](#requirements)
[![Version](https://img.shields.io/badge/version-1.4.4-informational.svg)](#menu-options)
[![Admin Required](https://img.shields.io/badge/privileges-Administrator-orange.svg)](#requirements)

A single-file Windows utility that toggles **Virtualization-Based Security (VBS)** and the **Windows hypervisor** off or back on, with built-in **TPM**, **Secure Boot**, and **GPT/UEFI** diagnostics.

It displays a live status banner, asks before making changes, logs every run, and automatically snapshots your original settings so you can roll everything back cleanly.

> **Warning:** Disabling VBS lowers Windows' built-in protections (Memory Integrity, Credential Guard, System Guard, Windows Hello, and KeyGuard). Use option **2** anytime to restore them.

---

## Menu options

The top of the window shows live status for **Hypervisor**, **TPM**, and **Secure Boot** (`Green` = good/ready, `Yellow` = attention/not ready, `Red` = needs action).

| Option | Name | What it does |
| :---: | :--- | :--- |
| **1** | **Disable all** | Backs up your current settings, then disables VBS, Memory Integrity (HVCI), Credential Guard, System Guard, Windows Hello, KeyGuard, Hyper-V, Virtual Machine Platform, Hypervisor Platform, Windows Sandbox, and hibernation. **Needs a restart.** |
| **2** | **Restore protections** | Restores your saved registry settings, `DeviceGuardPolicy.reg` (if present), optional features, and hibernation (or applies Windows defaults if no backup exists). **Needs a restart.** |
| **3** | **Check VBS/hypervisor status** | Run after restarting. Prints boot time, `HypervisorPresent`, `Win32_DeviceGuard` status, and running security services. Green **READY** means everything is off. |
| **4** | **TPM / Secure Boot status** | Shows both states, prints the TPM spec version, and attempts auto-provisioning / `Initialize-Tpm` if TPM is enabled in firmware but not ready. |
| **5** | **Check disk is GPT / boot mode** | Optional. Checks BitLocker status first, runs a read-only `mbr2gpt /validate` check, and only converts MBR to GPT if you type `CONVERT`. |
| **6** | **Reboot into UEFI firmware setup** | Reboots directly into your BIOS/UEFI menu (`shutdown /r /fw /t 3`) so you can toggle TPM and Secure Boot. |
| **7** | **Restart now** | Forces an immediate restart (`Restart-Computer -Force`) so changes from option 1 or 2 take effect. |
| **H / ?** | **Help** | Shows the recommended step order and notes inside the tool. |

---

## Requirements

- **OS:** Windows 10 or Windows 11 (including 24H2 / 25H2 / 26H2)
- **Privileges:** Administrator (auto-prompts via UAC on launch)
- **Firmware:** UEFI (required for Secure Boot and option 6)

---

## How to run

### Option A: Download & run
1. Open **`VBS-Toggle.bat`** in this repo and click **Download raw file**.
2. Double-click the file and click **Yes** on the admin prompt.
3. If SmartScreen pops up, click **More info** -> **Run anyway**.

### Option B: PowerShell one-liner
Downloads the script to `%TEMP%` first so you can inspect it if you want, then launches it:

    $f="$env:TEMP\VBS-Toggle.bat"; irm https://raw.githubusercontent.com/tiegamesout/VBS-Toggle/main/VBS-Toggle.bat -OutFile $f; Start-Process $f

---

## Recommended order

1. **4** — Check **TPM** and **Secure Boot**. If either is red, run **6** to turn them on in BIOS/UEFI (`Intel PTT` / `AMD fTPM` and `Windows UEFI` Secure Boot), then re-check with **4**.
2. **5** — Only needed if Secure Boot says `UNSUPPORTED` (MBR drive).
3. **1** -> **7** — Disable VBS/hypervisor and restart.
4. **3** — Confirm it reports green **READY**.
5. **2** -> **7** — Undo everything and restart whenever you want protections back.

---

## What gets changed & backed up

### Changed by Option 1
- **Registry (`HKLM`):** Disables `EnableVirtualizationBasedSecurity`, `HypervisorEnforcedCodeIntegrity`, `WindowsHello`, `KeyGuard`, `SystemGuard`, and `LsaCfgFlags`; sets `HyperVVirtualizationBasedSecurityOptout = 1`; removes `SOFTWARE\Policies\Microsoft\Windows\DeviceGuard`.
- **Boot & Power:** Sets `hypervisorlaunchtype` and `vsmlaunchtype` to `off` via `bcdedit`; disables hibernation and Fast Startup (`powercfg /h off`).
- **Windows Features:** Disables `VirtualMachinePlatform`, `HypervisorPlatform`, `Microsoft-Hyper-V-All`, and `Containers-DisposableClientVM`.

### Saved in `C:\ProgramData\VBS-Toggle\`
- **`state.json` & `DeviceGuardPolicy.reg`** — Your exact pre-change snapshot used by Option 2. Kept automatically if any restore step fails so you never lose your rollback data.
- **`<timestamp>\`** — Raw `.reg` exports and `bcd.bak`.
- **`logs\`** — Full PowerShell transcripts of every Disable/Restore run.

---

## Good to know

- **Breaks hypervisor apps while disabled:** WSL2, Docker Desktop (WSL2), Hyper-V VMs, and Windows Sandbox will not run until you restore with Option 2.
- **Testing inside a VM:** `HypervisorPresent: True` is normal in a guest VM (it detects the host hypervisor). As long as `VBS status: 0` and `Services running: 0`, VBS is off.
- **UEFI locks & managed PCs:** If Credential Guard is UEFI-locked (the tool warns you if detected), Group Policy/Intune enforces VBS, or a stubborn Windows 11 25H2/26H2 build keeps VBS active, registry/BCD edits alone won't clear it—use Microsoft's Device Guard Readiness Tool (`DG_Readiness_Tool_v3.6.ps1 -Disable -AutoReboot`).
- **Disk conversion risk (Option 5):** `mbr2gpt /convert` modifies your boot disk. Back up first, ensure BitLocker is decrypted, and switch firmware to UEFI mode immediately after converting or Windows won't boot.

---

## Disclaimer

This tool modifies Windows security settings, boot configuration, and disk partitions (if option 5 is used). Provided **as-is** with no warranty—back up important data and use at your own risk.
