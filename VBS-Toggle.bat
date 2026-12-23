@echo off
setlocal
title VBS / Hypervisor Toggle
set "SELF=%~f0"
fltmc >nul 2>&1
if %errorlevel% neq 0 (
    powershell -NoProfile -Command "Start-Process -FilePath $env:SELF -WorkingDirectory (Split-Path -Parent $env:SELF) -Verb RunAs"
    exit /b
)
powershell -NoProfile -ExecutionPolicy Bypass -Command "$t=Get-Content -LiteralPath $env:SELF -Raw; $i=$t.IndexOf('#PS'+'START'); Invoke-Expression $t.Substring($i)"
exit /b
#PSSTART
$ver="1.4.6"
$dgp="SYSTEM\CurrentControlSet\Control\DeviceGuard"
$dgpPolicy="SOFTWARE\Policies\Microsoft\Windows\DeviceGuard"
$lsap="SYSTEM\CurrentControlSet\Control\Lsa"
$bk="$env:ProgramData\VBS-Toggle"
$stateFile="$bk\state.json"
$policyBackup="$bk\DeviceGuardPolicy.reg"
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
$script:cachedBanner=$null

function Test-Admin{
    $id=[Security.Principal.WindowsIdentity]::GetCurrent()
    return ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
function Set-Reg($p,$n,$v){
    reg add "HKLM\$p" /v $n /t REG_DWORD /d $v /f 2>&1 | Out-Null
    if($LASTEXITCODE -ne 0){Write-Host "  WARN: could not set HKLM\$p\$n = $v (exit $LASTEXITCODE)" -ForegroundColor DarkYellow; return $false}
    return $true
}
function Remove-Reg($p,$n){
    reg delete "HKLM\$p" /v $n /f 2>&1 | Out-Null
    if($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne 1){Write-Host "  WARN: could not delete HKLM\$p\$n (exit $LASTEXITCODE)" -ForegroundColor DarkYellow; return $false}
    return $true
}
function Get-RegVal($p,$n){try{(Get-ItemProperty -Path "HKLM:\$p" -Name $n -ErrorAction Stop).$n}catch{$null}}
function Ask($m){return ((Read-Host "$m (y/N)") -match '^[yY]')}

function Get-BcdVal($key){
    try{
        $out=bcdedit /enum "{current}" 2>$null
        foreach($line in $out){
            if($line -match "^\s*$key\s+(.+)$"){return $Matches[1].Trim()}
        }
    }catch{}
    return $null
}

function Start-Log{
    try{
        $logDir="$bk\logs"
        New-Item -ItemType Directory -Force -Path $logDir | Out-Null
        Start-Transcript -Path "$logDir\vbs-toggle-$(Get-Date -Format 'yyyyMMdd-HHmmss').log" -Append | Out-Null
    }catch{}
}
function Stop-Log{try{Stop-Transcript | Out-Null}catch{}}

function Save-State{
    New-Item -ItemType Directory -Force -Path $bk | Out-Null
    $d="$bk\"+(Get-Date -Format "yyyyMMdd-HHmmss")
    New-Item -ItemType Directory -Force -Path $d | Out-Null
    reg export "HKLM\$dgp" "$d\DeviceGuard.reg" /y 2>&1 | Out-Null
    reg export "HKLM\$dgpPolicy" "$d\DeviceGuardPolicy.reg" /y 2>&1 | Out-Null
    if((Test-Path -LiteralPath "$d\DeviceGuardPolicy.reg") -and -not (Test-Path -LiteralPath $policyBackup)){
        Copy-Item -LiteralPath "$d\DeviceGuardPolicy.reg" -Destination $policyBackup -Force
    }
    bcdedit /export "$d\bcd.bak" 2>&1 | Out-Null
    Write-Host "Raw backup (reg + bcd) saved to $d" -ForegroundColor Green

    if(Test-Path -LiteralPath $stateFile){
        Write-Host "Existing state.json found, keeping the original one (restore will use that)." -ForegroundColor DarkGray
        return
    }
    $regs=@()
    foreach($r in $regTargets){$regs+=[pscustomobject]@{P=$r[0];N=$r[1];V=(Get-RegVal $r[0] $r[1])}}
    $feat=@()
    foreach($f in $features){
        $o=Get-WindowsOptionalFeature -Online -FeatureName $f -ErrorAction SilentlyContinue
        if($o -and $o.State -eq "Enabled"){$feat+=$f}
    }
    $hib=((Get-RegVal "SYSTEM\CurrentControlSet\Control\Power" "HibernateEnabled") -eq 1)
    $hvLaunch=Get-BcdVal "hypervisorlaunchtype"
    $vsmLaunch=Get-BcdVal "vsmlaunchtype"
    [pscustomobject]@{
        Saved=(Get-Date).ToString("s")
        Regs=$regs
        Features=$feat
        Hibernate=$hib
        HypervisorLaunch=$hvLaunch
        VsmLaunch=$vsmLaunch
    } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $stateFile -Encoding UTF8
    Write-Host "State snapshot saved to $stateFile" -ForegroundColor Green
}

function Dis{
    $ok=$true
    $lsa=Get-RegVal $lsap "LsaCfgFlags"
    $lsaPol=Get-RegVal $dgpPolicy "LsaCfgFlags"
    if($lsa -eq 1 -or $lsaPol -eq 1){
        Write-Host "WARNING: Credential Guard looks UEFI-locked. Registry changes alone may not turn it off. See Microsoft's docs on disabling Credential Guard with UEFI lock." -ForegroundColor Red
    }
    Write-Host "NOTE: this turns off the Windows Hello and KeyGuard scenarios as well." -ForegroundColor Yellow

    $enabled=@()
    try{
        foreach($f in $features){
            $o=Get-WindowsOptionalFeature -Online -FeatureName $f -ErrorAction SilentlyContinue
            if($o -and $o.State -eq "Enabled"){$enabled+=$f}
        }
    }catch{
        Write-Host "ERROR: could not read Windows features: $($_.Exception.Message)" -ForegroundColor Red
        Write-Host "Stopped before changing anything. No restart needed." -ForegroundColor Yellow
        return $false
    }
    if($enabled.Count -gt 0){Write-Host ("Features that will be disabled: "+($enabled -join ", ")) -ForegroundColor Yellow}
    else{Write-Host "No target Windows features are currently enabled." -ForegroundColor DarkGray}

    Save-State
    if(-not (Set-Reg $dgp EnableVirtualizationBasedSecurity 0)){$ok=$false}
    if(-not (Set-Reg $dgp HyperVVirtualizationBasedSecurityOptout 1)){$ok=$false}
    foreach($s in "HypervisorEnforcedCodeIntegrity","WindowsHello","KeyGuard","SystemGuard"){
        if(-not (Set-Reg "$dgp\Scenarios\$s" Enabled 0)){$ok=$false}
    }
    if(-not (Set-Reg $lsap LsaCfgFlags 0)){$ok=$false}
    reg delete "HKLM\$dgpPolicy" /f 2>&1 | Out-Null
    if(-not (Set-Reg $dgpPolicy LsaCfgFlags 0)){$ok=$false}

    bcdedit /set hypervisorlaunchtype off 2>&1 | Out-Null
    bcdedit /set vsmlaunchtype Off 2>&1 | Out-Null
    bcdedit /set "{current}" hypervisorlaunchtype off 2>&1 | Out-Null
    bcdedit /set "{default}" hypervisorlaunchtype off 2>&1 | Out-Null
    powercfg /h off 2>&1 | Out-Null
    foreach($f in $features){
        if(Get-WindowsOptionalFeature -Online -FeatureName $f -ErrorAction SilentlyContinue){
            try{
                Disable-WindowsOptionalFeature -Online -FeatureName $f -NoRestart -ErrorAction Stop | Out-Null
            }catch{
                Write-Host "  WARN: failed to disable $f : $($_.Exception.Message)" -ForegroundColor DarkYellow
                $ok=$false
            }
        }
    }
    return $ok
}

function Ena{
    $s=$null
    if(Test-Path -LiteralPath $stateFile){try{$s=Get-Content -LiteralPath $stateFile -Raw | ConvertFrom-Json}catch{$s=$null}}
    $allOk=$true
    if($s){
        Write-Host "Restoring the settings saved before you ran Disable ($($s.Saved))..." -ForegroundColor Cyan
        foreach($r in $s.Regs){
            $allowed = $regTargets | Where-Object { $_[0] -eq $r.P -and $_[1] -eq $r.N }
            if(-not $allowed){
                Write-Host "  SKIP: $($r.P)\$($r.N) is not a known target" -ForegroundColor DarkGray
                $allOk=$false
                continue
            }
            if($null -eq $r.V){$ok=Remove-Reg $r.P $r.N}else{$ok=Set-Reg $r.P $r.N $r.V}
            $allOk=$allOk -and $ok
        }
        foreach($f in $s.Features){
            try{
                Enable-WindowsOptionalFeature -Online -FeatureName $f -NoRestart -All -ErrorAction Stop | Out-Null
            }catch{
                Write-Host "  WARN: failed to enable $f : $($_.Exception.Message)" -ForegroundColor DarkYellow
                $allOk=$false
            }
        }
        if($s.Hibernate){powercfg /h on 2>&1 | Out-Null}

        if(Test-Path -LiteralPath $policyBackup){
            reg delete "HKLM\$dgpPolicy" /f 2>&1 | Out-Null
            reg import $policyBackup 2>&1 | Out-Null
            if($LASTEXITCODE -ne 0){
                Write-Host "  WARN: failed to import $policyBackup (exit $LASTEXITCODE)" -ForegroundColor DarkYellow
                $allOk=$false
            }else{
                Write-Host "Restored DeviceGuard policy registry key." -ForegroundColor Green
            }
        }else{
            Remove-Reg $dgpPolicy "LsaCfgFlags" | Out-Null
        }

        if($s.HypervisorLaunch){
            bcdedit /set hypervisorlaunchtype $s.HypervisorLaunch 2>&1 | Out-Null
            bcdedit /set "{current}" hypervisorlaunchtype $s.HypervisorLaunch 2>&1 | Out-Null
            bcdedit /set "{default}" hypervisorlaunchtype $s.HypervisorLaunch 2>&1 | Out-Null
        }else{
            bcdedit /set hypervisorlaunchtype auto 2>&1 | Out-Null
            bcdedit /set "{current}" hypervisorlaunchtype auto 2>&1 | Out-Null
            bcdedit /set "{default}" hypervisorlaunchtype auto 2>&1 | Out-Null
        }
        if($s.VsmLaunch){
            bcdedit /set vsmlaunchtype $s.VsmLaunch 2>&1 | Out-Null
        }else{
            bcdedit /deletevalue vsmlaunchtype 2>&1 | Out-Null
        }
    }else{
        Write-Host "No saved backup found, turning on Windows defaults instead..." -ForegroundColor Cyan
        if(-not (Set-Reg $dgp EnableVirtualizationBasedSecurity 1)){$allOk=$false}
        if(-not (Remove-Reg $dgp HyperVVirtualizationBasedSecurityOptout)){$allOk=$false}
        foreach($n in "HypervisorEnforcedCodeIntegrity","WindowsHello","KeyGuard"){
            if(-not (Set-Reg "$dgp\Scenarios\$n" Enabled 1)){$allOk=$false}
        }
        if(-not (Remove-Reg $lsap LsaCfgFlags)){$allOk=$false}
        Remove-Reg $dgpPolicy "LsaCfgFlags" | Out-Null
        powercfg /h on 2>&1 | Out-Null
        foreach($f in $features){
            if(Get-WindowsOptionalFeature -Online -FeatureName $f -ErrorAction SilentlyContinue){
                try{
                    Enable-WindowsOptionalFeature -Online -FeatureName $f -NoRestart -All -ErrorAction Stop | Out-Null
                }catch{
                    Write-Host "  WARN: failed to enable $f : $($_.Exception.Message)" -ForegroundColor DarkYellow
                    $allOk=$false
                }
            }
        }
        bcdedit /set hypervisorlaunchtype auto 2>&1 | Out-Null
        bcdedit /set "{current}" hypervisorlaunchtype auto 2>&1 | Out-Null
        bcdedit /set "{default}" hypervisorlaunchtype auto 2>&1 | Out-Null
        bcdedit /deletevalue vsmlaunchtype 2>&1 | Out-Null
    }

    if($s){
        if($allOk){
            Remove-Item -LiteralPath $stateFile -Force -ErrorAction SilentlyContinue
            Remove-Item -LiteralPath $policyBackup -Force -ErrorAction SilentlyContinue
        }else{
            Write-Host "Some restore steps failed. Keeping backup files in $bk so you can retry." -ForegroundColor Yellow
        }
    }
    return $allOk
}

function Chk{
    "Last boot: "+(Get-CimInstance Win32_OperatingSystem).LastBootUpTime
    "Now:       "+(Get-Date)
    $cs=Get-CimInstance Win32_ComputerSystem
    $h=$cs.HypervisorPresent
    $isVm=($cs.Manufacturer -match "VMware|innotek|Oracle|QEMU|Xen|Parallels|Bochs" -or $cs.Model -match "Virtual Machine|VirtualBox|VMware|KVM|Standard PC")
    $hvBcd=Get-BcdVal "hypervisorlaunchtype"
    $vsmBcd=Get-BcdVal "vsmlaunchtype"
    try{
        $x=Get-CimInstance -ClassName Win32_DeviceGuard -Namespace root\Microsoft\Windows\DeviceGuard -ErrorAction Stop
        $vbs=$x.VirtualizationBasedSecurityStatus
        $svc=($x.SecurityServicesRunning -join ",")
    }catch{
        $vbs="unknown"; $svc="unknown"
        Write-Host "  WARN: could not query Win32_DeviceGuard: $($_.Exception.Message)" -ForegroundColor DarkYellow
    }
    "HypervisorPresent:       $h"
    "VBS status:              $vbs"
    "Services running:        $svc"
    "BCD hypervisorlaunchtype: $(if($hvBcd){$hvBcd}else{'(not set)'})"
    "BCD vsmlaunchtype:        $(if($vsmBcd){$vsmBcd}else{'(not set)'})"
    if($isVm){"Environment:             Virtual Machine ($($cs.Manufacturer) / $($cs.Model))"}

    if(-not $h -and $vbs -eq 0){
        Write-Host "READY - hypervisor is off" -ForegroundColor Green
    }elseif($isVm -and $vbs -eq 0 -and ($hvBcd -eq "Off" -or $hvBcd -eq "off")){
        Write-Host "VM DETECTED - VBS is off and hypervisorlaunchtype is Off. HypervisorPresent=True reflects the VM host." -ForegroundColor Yellow
    }else{
        Write-Host "NOT READY - hypervisor still loaded (restart needed or something else is forcing it)" -ForegroundColor Red
        if($hvBcd -match "^auto$" -or -not $hvBcd){
            Write-Host "BCD hypervisorlaunchtype is still '$hvBcd'. Run Option 1 and restart." -ForegroundColor Yellow
        }else{
            Write-Host "Still on after a restart? Common causes: Credential Guard UEFI lock, Group Policy / Intune enforcing VBS, WSL2 / Docker / VMs re-enabling a hypervisor feature." -ForegroundColor Yellow
        }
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
            if(Ask "TPM is not ready. Attempt to auto-provision and initialize it?"){
                try{Enable-TpmAutoProvisioning -ErrorAction Stop}catch{}
                try{Initialize-Tpm -ErrorAction Stop | Out-Null; Write-Host "Initialize-Tpm ran. Restart if it reports a reboot is required." -ForegroundColor Yellow}catch{Write-Host "Initialize-Tpm failed: $($_.Exception.Message)" -ForegroundColor Red}
                $t=Get-Tpm
                "Ready now: $($t.TpmReady)"
            }else{
                Write-Host "Skipped TPM initialization." -ForegroundColor DarkGray
            }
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

    try{
        $bl=Get-BitLockerVolume -MountPoint "$env:SystemDrive" -ErrorAction Stop
        if($bl.VolumeStatus -ne "FullyDecrypted"){
            Write-Host "BitLocker: $env:SystemDrive is not fully decrypted (VolumeStatus=$($bl.VolumeStatus), ProtectionStatus=$($bl.ProtectionStatus))." -ForegroundColor Red
            Write-Host "mbr2gpt needs a fully decrypted volume. Suspend/disable BitLocker, then rerun." -ForegroundColor Red
            return
        }
    }catch{Write-Host "  (BitLocker status unavailable, continuing)" -ForegroundColor DarkGray}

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

function Update-Banner{
    $h="?";$tp="?";$sb="?"
    try{$h=if((Get-CimInstance Win32_ComputerSystem).HypervisorPresent){"ON"}else{"OFF"}}catch{}
    try{$t=Get-Tpm -ErrorAction Stop; $tp=if($t.TpmPresent -and $t.TpmReady){"Ready"}elseif($t.TpmPresent){"Present, not ready"}else{"Not found"}}catch{$tp="Not found"}
    try{$sb=if(Confirm-SecureBootUEFI -ErrorAction Stop){"ON"}else{"OFF"}}catch{$sb="Unsupported (Legacy/CSM)"}
    $script:cachedBanner=@{H=$h;TP=$tp;SB=$sb}
}

function Show-Banner{
    if(-not $script:cachedBanner){Update-Banner}
    $h=$script:cachedBanner.H; $tp=$script:cachedBanner.TP; $sb=$script:cachedBanner.SB
    $hc=if($h -eq "OFF"){"Green"}else{"Yellow"}
    $tc=if($tp -eq "Ready"){"Green"}elseif($tp -eq "Not found"){"Red"}else{"Yellow"}
    $sc=if($sb -eq "ON"){"Green"}elseif($sb -eq "OFF"){"Red"}else{"Yellow"}
    Write-Host "  Current status:  " -NoNewline -ForegroundColor White
    Write-Host "Hypervisor: " -NoNewline -ForegroundColor White; Write-Host "$h" -NoNewline -ForegroundColor $hc
    Write-Host "  |  TPM: " -NoNewline -ForegroundColor White; Write-Host "$tp" -NoNewline -ForegroundColor $tc
    Write-Host "  |  Secure Boot: " -NoNewline -ForegroundColor White; Write-Host "$sb" -ForegroundColor $sc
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
    Write-Host " - Option 1 turns off the Windows Hello and KeyGuard scenarios."
    Write-Host " - Turning VBS off lowers Windows' built-in protections."
    Write-Host " - Always restart after 1 or 2. Nothing takes effect until you do."
    Write-Host " - If your PC is managed by work/school (Group Policy / Intune), they may turn VBS back on."
    Write-Host " - Back up before converting a disk (option 5). A wrong firmware mode after"
    Write-Host "   converting means Windows won't boot until you fix it."
    Write-Host " - A transcript of every run is saved under $bk\logs\."
    Write-Host " - Restore only touches the registry entries this script defines; unknown entries"
    Write-Host "   are skipped and the backup files are kept."
    Write-Host ""
    Write-Host "Color legend:" -ForegroundColor Cyan
    Write-Host "  Green  = good / ready" -ForegroundColor Green
    Write-Host "  Yellow = attention / not ready" -ForegroundColor Yellow
    Write-Host "  Red    = needs action (usually firmware)" -ForegroundColor Red
    Write-Host ""
}

if(-not (Test-Admin)){
    Write-Host "This tool needs administrator rights. Nothing was changed." -ForegroundColor Red
    Write-Host "Run VBS-Toggle.bat and click Yes on the UAC prompt, or paste this into PowerShell opened with 'Run as administrator'." -ForegroundColor Yellow
}else{
Update-Banner
$c=""
while($c -ne "8"){
    Clear-Host
    Write-Host "===== VBS / Hypervisor Toggle v$ver =====" -ForegroundColor Cyan
    Show-Banner
    Write-Host ""
    Write-Host "1) Disable all" -ForegroundColor White
    Write-Host "   Backs up your settings, then turns off VBS, Memory Integrity, Credential Guard, Hyper-V. Needs restart." -ForegroundColor DarkGray
    Write-Host "2) Restore protections" -ForegroundColor White
    Write-Host "   Puts back what option 1 changed (or Windows defaults if no backup). Needs restart." -ForegroundColor DarkGray
    Write-Host "3) Check VBS/hypervisor status" -ForegroundColor White
    Write-Host "   Run after a restart. Green READY = hypervisor is off." -ForegroundColor DarkGray
    Write-Host "4) TPM / Secure Boot status" -ForegroundColor White
    Write-Host "   Shows both and asks before provisioning the TPM if it's off/not ready." -ForegroundColor DarkGray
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
    "1"{
        if(Ask "Disable VBS/hypervisor and related features?"){
            Start-Log
            try{ $ok=Dis } finally{ Stop-Log }
            Update-Banner
            if($ok){Write-Host "Disabled. Pick 7 to restart, then open this again and pick 3." -ForegroundColor Yellow}
            else{Write-Host "Finished with warnings - check the messages above." -ForegroundColor Yellow}
        }else{Write-Host "Cancelled."}
    }
    "2"{
        if(Ask "Restore VBS/hypervisor protections?"){
            Start-Log
            try{ $ok=Ena } finally{ Stop-Log }
            Update-Banner
            if($ok){Write-Host "Restored. Restart to apply." -ForegroundColor Yellow}
            else{Write-Host "Finished with warnings - check the messages above." -ForegroundColor Yellow}
        }else{Write-Host "Cancelled."}
    }
    "3"{Chk}
    "4"{TpmSb;Update-Banner}
    "5"{DiskChk;Update-Banner}
    "6"{if(Ask "Reboot into UEFI setup now? Save your work first."){Write-Host "Rebooting into UEFI setup..." -ForegroundColor Yellow; shutdown /r /fw /t 3}}
    "7"{if(Ask "Restart now? Save your work first."){Restart-Computer -Force}}
    "8"{}
    "h"{Help}
    "?"{Help}
    default{Write-Host "Invalid choice." -ForegroundColor Red}
    }
    if($c -ne "8"){Read-Host "Press Enter to continue" | Out-Null}
}
}
