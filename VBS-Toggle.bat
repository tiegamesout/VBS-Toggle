@echo off
title VBS / Hypervisor Toggle
net session >nul 2>&1
if %errorlevel% neq 0 (
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=Get-Content -LiteralPath '%~f0' -Raw; $i=$t.IndexOf('#PS'+'START'); Invoke-Expression $t.Substring($i)"
exit /b
#PSSTART
$dg="HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard"
function Set-Reg($p,$n,$v){reg add $p /v $n /t REG_DWORD /d $v /f | Out-Null}
function Dis{
Set-Reg $dg EnableVirtualizationBasedSecurity 0
Set-Reg $dg HyperVVirtualizationBasedSecurityOptout 1
foreach($s in "HypervisorEnforcedCodeIntegrity","WindowsHello","KeyGuard","SystemGuard"){Set-Reg "$dg\Scenarios\$s" Enabled 0}
Set-Reg "HKLM\SYSTEM\CurrentControlSet\Control\Lsa" LsaCfgFlags 0
reg delete "HKLM\SOFTWARE\Policies\Microsoft\Windows\DeviceGuard" /f 2>&1 | Out-Null
bcdedit /set hypervisorlaunchtype off | Out-Null
bcdedit /set vsmlaunchtype Off | Out-Null
bcdedit /set "{current}" hypervisorlaunchtype off | Out-Null
bcdedit /set "{default}" hypervisorlaunchtype off | Out-Null
powercfg /h off
foreach($f in "VirtualMachinePlatform","HypervisorPlatform","Microsoft-Hyper-V-All","Containers-DisposableClientVM"){if(Get-WindowsOptionalFeature -Online -FeatureName $f -ErrorAction SilentlyContinue){Disable-WindowsOptionalFeature -Online -FeatureName $f -NoRestart | Out-Null}}
}
function Ena{
Set-Reg $dg EnableVirtualizationBasedSecurity 1
reg delete $dg /v HyperVVirtualizationBasedSecurityOptout /f 2>&1 | Out-Null
foreach($s in "HypervisorEnforcedCodeIntegrity","WindowsHello","KeyGuard"){Set-Reg "$dg\Scenarios\$s" Enabled 1}
reg delete "HKLM\SYSTEM\CurrentControlSet\Control\Lsa" /v LsaCfgFlags /f 2>&1 | Out-Null
bcdedit /set hypervisorlaunchtype auto | Out-Null
bcdedit /set "{current}" hypervisorlaunchtype auto | Out-Null
bcdedit /set "{default}" hypervisorlaunchtype auto | Out-Null
bcdedit /deletevalue vsmlaunchtype 2>&1 | Out-Null
powercfg /h on
foreach($f in "VirtualMachinePlatform","HypervisorPlatform"){if(Get-WindowsOptionalFeature -Online -FeatureName $f -ErrorAction SilentlyContinue){Enable-WindowsOptionalFeature -Online -FeatureName $f -NoRestart -All | Out-Null}}
}
function Chk{
"Last boot: "+(Get-CimInstance Win32_OperatingSystem).LastBootUpTime
"Now:       "+(Get-Date)
$h=(Get-CimInstance Win32_ComputerSystem).HypervisorPresent
$x=Get-CimInstance -ClassName Win32_DeviceGuard -Namespace root\Microsoft\Windows\DeviceGuard
"HypervisorPresent: $h"
"VBS status: "+$x.VirtualizationBasedSecurityStatus
"Services running: "+($x.SecurityServicesRunning -join ",")
if(-not $h -and $x.VirtualizationBasedSecurityStatus -eq 0){Write-Host "READY - hypervisor is off" -ForegroundColor Green}else{Write-Host "NOT READY - hypervisor still loaded (restart needed or something else is forcing it)" -ForegroundColor Red}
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
if(Confirm-SecureBootUEFI){Write-Host "Secure Boot: ON" -ForegroundColor Green}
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
$a=Read-Host "Run mbr2gpt validation (read-only, changes nothing)? (y/N)"
if($a -notmatch '^[yY]'){Write-Host "Skipped."; return}
mbr2gpt /validate /allowFullOS
if($LASTEXITCODE -ne 0){Write-Host "Validation failed. Not safe to convert." -ForegroundColor Red; return}
Write-Host "Validation passed." -ForegroundColor Green
Write-Host "CONVERTING MODIFIES YOUR DISK. Back up first. After converting you must switch firmware to UEFI mode or Windows won't boot." -ForegroundColor Red
$b=Read-Host "Type CONVERT to proceed, anything else to cancel"
if($b -ceq "CONVERT"){
mbr2gpt /convert /allowFullOS
if($LASTEXITCODE -eq 0){Write-Host "Converted. Use option 6 to enter firmware and switch to UEFI mode now." -ForegroundColor Yellow}else{Write-Host "Convert failed." -ForegroundColor Red}
}else{Write-Host "Cancelled."}
}
$c=""
while($c -ne "8"){
Write-Host ""
Write-Host "===== VBS / Hypervisor Toggle =====" -ForegroundColor Cyan
Write-Host "1) Disable all"
Write-Host "2) Enable all (restore)"
Write-Host "3) Check VBS/hypervisor status (run after restart)"
Write-Host "4) TPM / Secure Boot status + provision TPM"
Write-Host "5) Check disk is GPT / boot mode (optional, can validate/convert MBR)"
Write-Host "6) Reboot into UEFI firmware setup (to enable TPM / Secure Boot)"
Write-Host "7) Restart now"
Write-Host "8) Exit"
$c=Read-Host "Select"
switch($c){
"1"{Dis;Write-Host "Disabled. Pick 7 to restart, then open this again and pick 3." -ForegroundColor Yellow}
"2"{Ena;Write-Host "Re-enabled. Restart to apply." -ForegroundColor Yellow}
"3"{Chk}
"4"{TpmSb}
"5"{DiskChk}
"6"{Write-Host "Rebooting into UEFI setup..." -ForegroundColor Yellow; shutdown /r /fw /t 3}
"7"{Restart-Computer -Force}
}
}
