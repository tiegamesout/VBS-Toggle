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
$c=""
while($c -ne "5"){
Write-Host ""
Write-Host "===== VBS / Hypervisor Toggle =====" -ForegroundColor Cyan
Write-Host "1) Disable all"
Write-Host "2) Enable all (restore)"
Write-Host "3) Check status (run after restart)"
Write-Host "4) Restart now"
Write-Host "5) Exit"
$c=Read-Host "Select"
switch($c){
"1"{Dis;Write-Host "Disabled. Pick 4 to restart, then open this again and pick 3." -ForegroundColor Yellow}
"2"{Ena;Write-Host "Re-enabled. Restart to apply." -ForegroundColor Yellow}
"3"{Chk}
"4"{Restart-Computer -Force}
}
}
