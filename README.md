# VBS-Toggle

A small Windows tool that turns Virtualization-Based Security (VBS) and the Windows hypervisor off and on, and helps you check TPM and Secure Boot status. It has a simple menu, asks before it changes anything, and backs up your settings so you can put them back.

> **Warning:** Turning VBS off lowers Windows' built-in protections (Memory Integrity, Credential Guard, and related features). Only use this on a machine where you understand and accept that. You can undo it any time with option 2.

---

## What it does

| Option | What it does |
|---|---|
| 1. Disable all | Backs up your current settings, then turns off VBS, Memory Integrity (HVCI), Credential Guard, System Guard, and the hypervisor. Also disables Hyper-V, Virtual Machine Platform, Hypervisor Platform, Windows Sandbox, and hibernation. Needs a restart. |
| 2. Restore protections | Puts back exactly what option 1 changed. If there is no backup, it applies Windows defaults. Needs a restart. |
| 3. Check VBS/hypervisor status | Run after a restart. Green **READY** means the hypervisor is off. |
| 4. TPM / Secure Boot status | Shows both, and tries to provision the TPM if the firmware has it on but it isn't ready. |
| 5. Check disk is GPT / boot mode | Optional. Secure Boot needs UEFI mode and a GPT disk. Asks before doing anything. |
| 6. Reboot into UEFI firmware setup | Takes you straight to the BIOS/UEFI screen where TPM and Secure Boot are switched on. |
| 7. Restart now | Restarts the PC (changes from 1 and 2 only apply after a restart). |
| H. Help | In-tool guide with the recommended order. |

The top of the menu shows live status: Hypervisor, TPM, and Secure Boot.

## Requirements

- Windows 10 or Windows 11
- Administrator rights (the tool asks for them automatically)
- A UEFI system if you want Secure Boot

## How to run it

### Option A: Download from GitHub

1. Click **VBS-Toggle.bat** in this repo, then click the **Download raw file** button (the download icon at the top right of the file view).
2. Double-click the downloaded file.
3. Click **Yes** on the admin prompt.

If Windows SmartScreen warns you, click **More info**, then **Run anyway**. This happens with any downloaded script. Read the file first if you'd like to check it (see below).

### Option B: Run it from PowerShell

Open **PowerShell** and paste:

```powershell
$f="$env:TEMP\VBS-Toggle.bat"; irm https://raw.githubusercontent.com/tiegamesout/VBS-Toggle/main/VBS-Toggle.bat -OutFile $f; Start-Process $f
```

This downloads the file to your temp folder and opens it. It does not run the code blind: the file lands on disk first, so you can open and read it before it launches. If you want to read it first, run only the `irm ... -OutFile $f` part, open the file in Notepad, then run `Start-Process $f` when you're happy.

### Option C: Clone the repo

```powershell
git clone https://github.com/tiegamesout/VBS-Toggle.git
cd VBS-Toggle
.\VBS-Toggle.bat
```

## Recommended order

1. Run option **4** to see your TPM and Secure Boot status. Red means it needs to be turned on in firmware.
2. If anything is red, run option **6** to reboot into UEFI setup.
   - Turn on the TPM (named **Intel PTT**, **AMD fTPM**, or **Security Device Support** depending on the board).
   - Turn on Secure Boot (Boot or Security tab, OS type set to **Windows UEFI**).
   - Save and exit, then run the tool again and pick **4** to confirm.
3. If Secure Boot says **UNSUPPORTED**, run option **5** to check your disk and boot mode.
4. Run option **1** to disable VBS and the hypervisor, then **7** to restart.
5. After the restart, run option **3**. It should say **READY**.
6. To undo everything, run option **2** and restart.

## Important notes

- **TPM and Secure Boot can't be switched on from Windows.** They live in your motherboard firmware, so the tool can only check them, provision the TPM, and reboot you into firmware setup.
- **Option 1 stops WSL2, Docker Desktop (WSL2 backend), Hyper-V VMs, and Windows Sandbox** from working, because they need the hypervisor. Option 2 brings them back.
- **Backups** are saved in `C:\ProgramData\VBS-Toggle`. Option 2 uses them to restore your original state.
- **Credential Guard with UEFI lock** can't be turned off by registry changes alone. The tool warns you if it detects this.
- **Work or school PCs** managed by Group Policy or Intune may turn VBS back on automatically.
- **Converting an MBR disk to GPT (option 5)** modifies your disk. Back up first. After converting you must switch the firmware to UEFI mode or Windows won't boot. The tool needs you to type `CONVERT` before it does this.

## Troubleshooting

**Status still says NOT READY after a restart**
- Credential Guard may be UEFI-locked.
- Group Policy or Intune may be enforcing VBS.
- WSL2, Docker, or another VM feature may have re-enabled the hypervisor.
- Make sure you actually restarted (not just signed out) after option 1.

**"Secure Boot: UNSUPPORTED"**
Your PC is booting in Legacy/CSM mode, or has no UEFI. Run option 5, convert the disk to GPT if needed, then switch the firmware to UEFI mode and turn CSM off.

**The UEFI reboot option (6) does nothing**
It only works on UEFI systems. On legacy BIOS, enter firmware setup with your board's key (often `Del`, `F2`, or `F10`) during boot.

**TPM says not present**
Enable it in firmware first (option 6). Then run option 4 again.

## Changelog

### v1.3.0 - 2026-12-20
**Added**
- Automatic backup of current settings before Disable
- Warning when Credential Guard is UEFI-locked
- Troubleshooting hints when the hypervisor stays on after restart

**Changed**
- "Enable all" is now "Restore protections" and restores your saved settings
- Screen clears between menu loops and waits for Enter

**Fixed**
- Elevation failing on paths with apostrophes
- mbr2gpt now targets the boot disk explicitly
- Restore now covers SystemGuard and the Hyper-V/Containers features

## Disclaimer

This tool changes Windows security settings and boot configuration. It is provided as-is with no warranty. Back up important data before using it, and use it at your own risk.
