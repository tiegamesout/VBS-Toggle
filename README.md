# VBS-Toggle

**A small, careful Windows tool for turning Virtualization-Based Security (VBS) and the Windows hypervisor off and on — with real backups, honest status reporting, and a restore path that actually restores.**

[![Platform](https://img.shields.io/badge/platform-Windows%2010%20%7C%2011-0078D6?logo=windows&logoColor=white)](#requirements)
[![Version](https://img.shields.io/badge/version-1.4.3-brightgreen)](#changelog)
[![License](https://img.shields.io/badge/license-see%20disclaimer-lightgrey)](#disclaimer)

---

## Table of contents

- [Why this exists](#why-this-exists)
- [What it does](#what-it-does)
- [Live status banner](#live-status-banner)
- [Requirements](#requirements)
- [How to run it](#how-to-run-it)
- [Recommended order](#recommended-order)
- [Important notes](#important-notes)
- [Testing](#testing)
- [Troubleshooting](#troubleshooting)
- [Changelog](#changelog)
- [Repository files](#repository-files)
- [Disclaimer](#disclaimer)

---

## Why this exists

Disabling VBS on Windows 10/11 is not a single switch. It touches optional Windows features, boot configuration, the `DeviceGuard` registry tree, and (sometimes) Credential Guard's UEFI lock. Many "VBS off" scripts do one of those and call it done — then the hypervisor comes back after a reboot because something else re-enabled it, and the user has no idea what happened.

VBS-Toggle tries to be the opposite of that:

- **It backs up before it changes anything.** A `state.json` snapshot plus a timestamped `.reg`/`.bcd` export.
- **It tells you what it is about to do.** The Disable prompt lists the features that are actually enabled on your machine, not a generic checklist.
- **It reports failures honestly.** If a step fails, the menu says "Finished with warnings" — not "Done".
- **It restores only what it owns.** A tampered or unexpected `state.json` entry is skipped and the backup is kept for inspection.
- **It helps you check the things Windows can't change.** TPM and Secure Boot live in firmware; the tool checks them, provisions the TPM if it can, and reboots you into UEFI setup when it can't.

> **Warning:** Turning VBS off lowers Windows' built-in protections — Memory Integrity (HVCI), Credential Guard, System Guard, and related features. Only use this on a machine where you understand and accept that. Option 2 undoes it any time.

---

## What it does

| Option | What it does | Needs restart |
|---|---|---|
| **1. Disable all** | Backs up your current settings, then turns off VBS, Memory Integrity (HVCI), Credential Guard, System Guard, and the hypervisor. Also disables Hyper-V, Virtual Machine Platform, Hypervisor Platform, Windows Sandbox, and hibernation. | Yes |
| **2. Restore protections** | Puts back exactly what option 1 changed. If there is no backup, it applies Windows defaults. Only writes registry entries the script defines. | Yes |
| **3. Check VBS/hypervisor status** | Run after a restart. Green `READY` means the hypervisor is off. | No |
| **4. TPM / Secure Boot status** | Shows both, and tries to provision the TPM if the firmware has it on but it isn't ready. | No |
| **5. Check disk is GPT / boot mode** | Optional. Secure Boot needs UEFI mode and a GPT disk. Asks before doing anything. | No |
| **6. Reboot into UEFI firmware setup** | Takes you straight to the BIOS/UEFI screen where TPM and Secure Boot are switched on. | Yes (reboots) |
| **7. Restart now** | Restarts the PC. Changes from options 1 and 2 only apply after a restart. | Yes |
| **H. Help** | In-tool guide with the recommended order and a color legend. | No |

---

## Live status banner

The top of the menu shows current state at a glance, color-coded:
