@echo off
setlocal
title VBS / Hypervisor Toggle
set "SELF=%~f0"
net session >nul 2>&1
if %errorlevel% neq 0 (
    powershell -NoProfile -Command "Start-Process -FilePath $env:SELF -Verb RunAs"
    exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=Get-Content -LiteralPath $env:SELF -Raw; $i=$t.IndexOf('#PS'+'START'); Invoke-Expression $t.Substring($i)"
exit /b
#PSSTART
$ver="1.3.0"
$dgp="SYSTEM\CurrentControlSet\Control\DeviceGuard"
$lsap="SYSTEM\CurrentControlSet\Control\Lsa"
$bk="$env:ProgramData\VBS-Toggle"
$stateFile="$bk\state.json"
$regTargets=@(
@($dgp,"EnableVirtualizationBasedSecurity"),
@($dgp,"HyperVVirtualizationBasedSecurityOptout"),
@("$dgp\Scenarios\HypervisorEnforcedCodeIntegrity","Enabled"),
@("$dgp\Scenarios\WindowsHello","Enabled"),
@("$dgp\Scenarios\KeyGuard","Enabled"),
@("$dgp\Scenarios\SystemGuard","Enabled"),
@($lsap,"LsaCfgFlags")
)
$features="VirtualMachinePlatform","HypervisorPlatform","Microsoft-Hyper-V-All","Containers-DisposableClientVM"

function Set-Reg($p,$n,$v){reg add "HKLM\$p" /v $n /t REG_DWORD /d $v /f | Out-Null}
function Remove-Reg($p,$n){reg delete "HKLM\$p" /v $n /f 2>&1 | Out-Null}
function Get-RegVal($p,$n){try{(Get-ItemProperty -Path "HKLM:\$p" -Name $n -ErrorAction Stop).$n}catch{$null}}
function Ask($m){return ((Read-Host "$m (y/N)") -match '^[yY]')}

function Save-State{
if(Test-Path -LiteralPath $stateFile){Write-Host "Existing backup found, keeping the original one." -ForegroundColor DarkGray; return}
New-Item -ItemType Directory -Force -Path $bk | Out-Null
$regs=@()
foreach($r in $regTargets){$regs+=[pscustomobject]@{P=$r[0];N=$r[1];V=(Get-RegVal $r[0] $r[1])}}
$feat=@()
foreach($f in $features){
$o=Get-WindowsOptionalFeature -Online -FeatureName $f -ErrorAction SilentlyContinue
if($o -and $o.State -eq "Enabled"){$feat+=$f}
}
$hib=((Get-RegVal "SYSTEM\CurrentControlSet\Control\Power" "HibernateEnabled") -eq 1)
[pscustomobject]@{Saved=(Get-Date).ToString("s");Regs=$regs;Features=$feat;Hibernate=$hib} | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $stateFile -Encoding UTF8
$d="$bk\"+(Get-Date -Format "yyyyMMdd-HHmmss")
New-Item -ItemType Directory -Force -Path $d | Out-Null
reg export "HKLM\$dgp" "$d\DeviceGuard.reg" /y 2>&1 | Out-Null
reg export "HKLM\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard" "$d\DeviceGuardPolicy.reg" /y 2>&1 | Out-Null
bcdedit /export "$d\bcd.bak" 2>&1 | Out-Null
Write-Host "Backup of your current settings saved to $d" -ForegroundColor Green
}

function Dis{
$lsa=Get-RegVal $lsap "LsaCfgFlags"
if($lsa -eq 1){Write-Host "WARNING: Credential Guard looks UEFI-locked. Registry changes alone may not turn it off. See Microsoft's docs on disabling Credential Guard with UEFI lock." -ForegroundColor Red}
Save-State
Set-Reg $dgp EnableVirtualizationBasedSecurity 0
Set-Reg $dgp HyperVVirtualizationBasedSecurityOptout 1
foreach($s in "HypervisorEnforcedCodeIntegrity","WindowsHello","KeyGuard","SystemGuard"){Set-Reg "$dgp\Scenarios\$s" Enabled 0}
Set-Reg $lsap LsaCfgFlags 0
reg delete "HKLM\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard" /f 2>&1 | Out-Null
bcdedit /set hypervisorlaunchtype off | Out-Null
bcdedit /set vsmlaunchtype Off | Out-Null
bcdedit /set "{current}" hypervisorlaunchtype off | Out-Null
bcdedit /set "{default}" hypervisorlaunchtype off | Out-Null
powercfg /h off
foreach($f in $features){if(Get-WindowsOptionalFeature -Online -FeatureName $f -ErrorAction SilentlyContinue){Disable-WindowsOptionalFeature -Online -FeatureName $f -NoRestart | Out-Null}}
}

function Ena{
$s=$null
if(Test-Path -LiteralPath $stateFile){try{$s=Get-Content -LiteralPath $stateFile -Raw | ConvertFrom-Json}catch{$s=$null}}
if($s){
Write-Host "Restoring the settings saved before you ran Disable ($($s.Saved))..." -ForegroundColor Cyan
foreach($r in $s.Regs){if($null -eq $r.V){Remove-Reg $r.P $r.N}else{Set-Reg $r.P $r.N $r.V}}
foreach($f in $s.Features){Enable-WindowsOptionalFeature -Online -FeatureName $f -NoRestart -All | Out-Null}
if($s.Hibernate){powercfg /h on}
}else{
Write-Host "No saved backup found, turning on Windows defaults instead..." -ForegroundColor Cyan
Set-Reg $dgp EnableVirtualizationBasedSecurity 1
Remove-Reg $dgp HyperVVirtualizationBasedSecurityOptout
foreach($n in "HypervisorEnforcedCodeIntegrity","WindowsHello","KeyGuard"){Set-Reg "$dgp\Scenarios\$n" Enabled 1}
Remove-Reg $lsap LsaCfgFlags
powercfg /h on
foreach($f in "VirtualMachinePlatform","HypervisorPlatform"){if(Get-WindowsOptionalFeature -Online -FeatureName $f -ErrorAction SilentlyContinue){Enable-WindowsOptionalFeature -Online -FeatureName $f -NoRestart -All | Out-Null}}
}
bcdedit /set hypervisorlaunchtype auto | Out-Null
bcdedit /set "{current}" hypervisorlaunchtype auto | Out-Null
bcdedit /set "{default}" hypervisorlaunchtype auto | Out-Null
bcdedit /deletevalue vsmlaunchtype 2>&1 | Out-Null
if($s){Remove-Item -LiteralPath $stateFile -Force -ErrorAction SilentlyContinue}
}

function Chk{
"Last boot: "+(Get-CimInstance Win32_OperatingSystem).LastBootUpTime
"Now:       "+(Get-Date)
$h=(Get-CimInstance Win32_ComputerSystem).HypervisorPresent
$x=Get-CimInstance -ClassName Win32_DeviceGuard -Namespace root\Microsoft\Windows\DeviceGuard
"HypervisorPresent: $h"
"VBS status: "+$x.VirtualizationBasedSecurityStatus
"Services running: "+($x.SecurityServicesRunning -join ",")
if(-not $h -and $x.VirtualizationBasedSecurityStatus -eq 0){
Write-Host "READY - hypervisor is off" -ForegroundColor Green
}else{
Write-Host "NOT READY - hypervisor still loaded (restart needed or something else is forcing it)" -ForegroundColor Red
Write-Host "Still on after a restart? Common causes: Credential Guard UEFI lock, Group Policy / Intune enforcing VBS, WSL2 / Docker / VMs re-enabling a hypervisor feature." -ForegroundColor Yellow
}
}

function TpmSb{
Write-Host ""
Write-Host "--- TPM ---" -ForegroundColor Cyan
$t=Get-Tpm -ErrorAction SilentlyContinue
if(-not $t -or -not $t.TpmPresent){
Write-Host "TPM NOT PRESENT/VISIBLE - enable it in UEFI (Intel PTT / AMD fTPM / 'Security Device Support'). Use option 6." -ForegroundColor Red
}else{
"Present: $($t.TpmPresent)  Enabled: $($t.TpmEnabled)  Activated: $($t.TpmActivated)  Ready: $($t.TpmReady)  Owned: $($t.TpmOwned)"
if(-not $t.TpmReady){
Write-Host "TPM not ready, trying to provision..." -ForegroundColor Yellow
try{Enable-TpmAutoProvisioning -ErrorAction Stop}catch{}
try{Initialize-Tpm -ErrorAction Stop | Out-Null; Write-Host "Initialize-Tpm ran. Restart if it reports a reboot is required." -ForegroundColor Yellow}catch{Write-Host "Initialize-Tpm failed: $($_.Exception.Message)" -ForegroundColor Red}
$t=Get-Tpm
"Ready now: $($t.TpmReady)"
}else{Write-Host "TPM OK" -ForegroundColor Green}
$v=Get-CimInstance -Namespace root\cimv2\Security\MicrosoftTpm -ClassName Win32_Tpm -ErrorAction SilentlyContinue
if($v){"Spec version: "+$v.SpecVersion}
}
Write-Host ""
Write-Host "--- Secure Boot ---" -ForegroundColor Cyan
try{
if(Confirm-SecureBootUEFI -ErrorAction Stop){Write-Host "Secure Boot: ON" -ForegroundColor Green}
else{Write-Host "Secure Boot: OFF - enable it in UEFI (Boot/Security > Secure Boot, OS type Windows UEFI). Use option 6." -ForegroundColor Red}
}catch{
Write-Host "Secure Boot: UNSUPPORTED - Legacy/CSM mode or no UEFI. Option 5 can check your disk (optional)." -ForegroundColor Red
}
}

function DiskChk{
Write-Host ""
Write-Host "--- Disk / Boot mode check (optional) ---" -ForegroundColor Cyan
$d=Get-Disk | Where-Object IsBoot | Select-Object -First 1
if(-not $d){Write-Host "Couldn't find the boot disk." -ForegroundColor Red; return}
"Boot disk: Disk $($d.Number)  Partition style: $($d.PartitionStyle)"
try{$null=Confirm-SecureBootUEFI -ErrorAction Stop; "Firmware mode: UEFI"}catch{"Firmware mode: Legacy/CSM (or Secure Boot unsupported)"}
if($d.PartitionStyle -eq "GPT"){Write-Host "Disk is GPT. Nothing to do." -ForegroundColor Green; return}
Write-Host "Disk is MBR. Secure Boot needs GPT + UEFI." -ForegroundColor Yellow
if(-not (Ask "Run mbr2gpt validation (read-only, changes nothing)?")){Write-Host "Skipped."; return}
mbr2gpt /validate /disk:$($d.Number) /allowFullOS
if($LASTEXITCODE -ne 0){Write-Host "Validation failed. Not safe to convert." -ForegroundColor Red; return}
Write-Host "Validation passed." -ForegroundColor Green
Write-Host "CONVERTING MODIFIES YOUR DISK. Back up first. After converting you must switch firmware to UEFI mode or Windows won't boot." -ForegroundColor Red
$b=Read-Host "Type CONVERT to proceed, anything else to cancel"
if($b -ceq "CONVERT"){
mbr2gpt /convert /disk:$($d.Number) /allowFullOS
if($LASTEXITCODE -eq 0){Write-Host "Converted. Use option 6 to enter firmware and switch to UEFI mode now." -ForegroundColor Yellow}else{Write-Host "Convert failed." -ForegroundColor Red}
}else{Write-Host "Cancelled."}
}

function Banner{
$h="?";$tp="?";$sb="?"
try{$h=if((Get-CimInstance Win32_ComputerSystem).HypervisorPresent){"ON"}else{"OFF"}}catch{}
try{$t=Get-Tpm -ErrorAction Stop; $tp=if($t.TpmPresent -and $t.TpmReady){"Ready"}elseif($t.TpmPresent){"Present, not ready"}else{"Not found"}}catch{$tp="Not found"}
try{$sb=if(Confirm-SecureBootUEFI -ErrorAction Stop){"ON"}else{"OFF"}}catch{$sb="Unsupported (Legacy/CSM)"}
Write-Host "  Current status:  Hypervisor: $h  |  TPM: $tp  |  Secure Boot: $sb" -ForegroundColor White
}

function Help{
Write-Host ""
Write-Host "===== HOW TO USE THIS TOOL =====" -ForegroundColor Cyan
Write-Host ""
Write-Host "Recommended order:" -ForegroundColor Yellow
Write-Host " 1. Pick 4. It shows TPM + Secure Boot status. Red = needs to be turned on in firmware."
Write-Host " 2. If anything is red, pick 6. This reboots into your BIOS/UEFI setup."
Write-Host "    Turn on TPM (Intel PTT / AMD fTPM / Security Device Support)."
Write-Host "    Turn on Secure Boot (Boot or Security tab, OS type = Windows UEFI)."
Write-Host "    Save and exit. Open this tool again and pick 4 to confirm."
Write-Host " 3. If Secure Boot says UNSUPPORTED, pick 5 to check if your disk is GPT."
Write-Host "    Secure Boot needs UEFI mode + a GPT disk. Nothing changes unless you confirm."
Write-Host " 4. Pick 1 to disable VBS / hypervisor, then 7 to restart."
Write-Host " 5. After the restart, open this tool and pick 3. It should say READY."
Write-Host " 6. To undo everything, pick 2 and restart."
Write-Host ""
Write-Host "Good to know:" -ForegroundColor Yellow
Write-Host " - TPM and Secure Boot can't be switched on from Windows. They live in firmware."
Write-Host " - Option 1 saves your current settings to $bk first. Option 2 restores them."
Write-Host " - Option 1 turns off Memory Integrity, Credential Guard, Hyper-V, WSL2,"
Write-Host "   Windows Sandbox, hibernation and Fast Startup. Docker Desktop (WSL2) will stop working."
Write-Host " - Turning VBS off lowers Windows' built-in protections."
Write-Host " - Always restart after 1 or 2. Nothing takes effect until you do."
Write-Host " - If your PC is managed by work/school (Group Policy / Intune), they may turn VBS back on."
Write-Host " - Back up before converting a disk (option 5). A wrong firmware mode after"
Write-Host "   converting means Windows won't boot until you fix it."
Write-Host ""
}

$c=""
while($c -ne "8"){
Clear-Host
Write-Host "===== VBS / Hypervisor Toggle v$ver =====" -ForegroundColor Cyan
Banner
Write-Host ""
Write-Host "1) Disable all" -ForegroundColor White
Write-Host "   Backs up your settings, then turns off VBS, Memory Integrity, Credential Guard, Hyper-V. Needs restart." -ForegroundColor DarkGray
Write-Host "2) Restore protections" -ForegroundColor White
Write-Host "   Puts back what option 1 changed (or Windows defaults if no backup). Needs restart." -ForegroundColor DarkGray
Write-Host "3) Check VBS/hypervisor status" -ForegroundColor White
Write-Host "   Run after a restart. Green READY = hypervisor is off." -ForegroundColor DarkGray
Write-Host "4) TPM / Secure Boot status" -ForegroundColor White
Write-Host "   Shows both and tries to provision the TPM if it's off/not ready." -ForegroundColor DarkGray
Write-Host "5) Check disk is GPT / boot mode (optional)" -ForegroundColor White
Write-Host "   Only needed if Secure Boot is unsupported. Asks before doing anything." -ForegroundColor DarkGray
Write-Host "6) Reboot into UEFI firmware setup" -ForegroundColor White
Write-Host "   Where you actually switch TPM and Secure Boot on. Reboots in 3 seconds." -ForegroundColor DarkGray
Write-Host "7) Restart now" -ForegroundColor White
Write-Host "   Needed after 1 or 2 for changes to apply." -ForegroundColor DarkGray
Write-Host "8) Exit" -ForegroundColor White
Write-Host "H) Help - what order to do things in" -ForegroundColor Yellow
$c=Read-Host "Select"
switch($c){
"1"{if(Ask "Disable VBS/hypervisor and related features?"){Dis;Write-Host "Disabled. Pick 7 to restart, then open this again and pick 3." -ForegroundColor Yellow}else{Write-Host "Cancelled."}}
"2"{if(Ask "Restore VBS/hypervisor protections?"){Ena;Write-Host "Restored. Restart to apply." -ForegroundColor Yellow}else{Write-Host "Cancelled."}}
"3"{Chk}
"4"{TpmSb}
"5"{DiskChk}
"6"{if(Ask "Reboot into UEFI setup now? Save your work first."){Write-Host "Rebooting into UEFI setup..." -ForegroundColor Yellow; shutdown /r /fw /t 3}}
"7"{if(Ask "Restart now? Save your work first."){Restart-Computer -Force}}
"8"{}
"h"{Help}
"?"{Help}
default{Write-Host "Invalid choice." -ForegroundColor Red}
}
if($c -ne "8"){Read-Host "Press Enter to continue" | Out-Null}
}
