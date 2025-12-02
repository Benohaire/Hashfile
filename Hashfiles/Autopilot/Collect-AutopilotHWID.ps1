# Collect-AutopilotHWID.ps1
# Runs online (PSGallery) when possible, otherwise uses a local fallback copy.
# Saves CSV to USB:\Autopilot-HWID\<Serial>.csv and also to C:\HWID.csv
# Logs to %ProgramData%\Autopilot\CollectHWID.log

[CmdletBinding()]
param(
    [switch]$OfflineOnly # Use this if you want to force the offline fallback
)

function Ensure-Admin {
    $wi  = [Security.Principal.WindowsIdentity]::GetCurrent()
    $wp  = New-Object Security.Principal.WindowsPrincipal($wi)
    if (-not $wp.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Start-Process -FilePath "powershell.exe" -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
        exit
    }
}
Ensure-Admin

# Be permissive for this process only
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force | Out-Null

# Start logging (best effort)
$logDir = Join-Path $env:ProgramData 'Autopilot'
New-Item $logDir -ItemType Directory -Force | Out-Null
try { Start-Transcript -Path (Join-Path $logDir 'CollectHWID.log') -Append | Out-Null } catch {}

# Figure out the USB drive (the drive this script is running from)
$usbDrive = Split-Path -Path $PSScriptRoot -Qualifier
$outDir   = Join-Path $usbDrive 'Autopilot-HWID'
New-Item $outDir -ItemType Directory -Force | Out-Null

# Create a friendly filename from Serial/Service Tag (fallback to UUID)
try {
    $serial = (Get-CimInstance Win32_BIOS).SerialNumber
    if (-not $serial -or $serial -match '^\s*$') {
        $serial = (Get-CimInstance Win32_ComputerSystemProduct).UUID
    }
} catch {
    $serial = (Get-CimInstance Win32_ComputerSystemProduct).UUID
}
$serial = ($serial -replace '[^\w\-]','').Trim()
if (-not $serial) { $serial = 'HWID' }

$usbCsv = Join-Path $outDir ("{0}.csv" -f $serial)
$sysCsv = 'C:\HWID.csv'

# Try to obtain Get-WindowsAutopilotInfo
$scriptPath = $null

function Try-Online {
    try {
        # Quick connectivity probe
        $ok = Test-NetConnection -ComputerName "psgallery.blob.core.windows.net" -Port 443 -InformationLevel Quiet
        if (-not $ok) { return $false }

        # Make PSGallery work nicely at OOBE
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -ErrorAction Stop | Out-Null
        Set-PSRepository -Name "PSGallery" -InstallationPolicy Trusted -ErrorAction SilentlyContinue
        Install-Script -Name Get-WindowsAutopilotInfo -Force -Scope CurrentUser -ErrorAction Stop | Out-Null

        $global:scriptPath = Join-Path $env:USERPROFILE "Documents\WindowsPowerShell\Scripts\Get-WindowsAutopilotInfo.ps1"
        return (Test-Path $global:scriptPath)
    } catch {
        return $false
    }
}

function Try-Offline {
    $local = Join-Path $PSScriptRoot 'Get-WindowsAutopilotInfo.ps1'
    if (Test-Path $local) {
        $global:scriptPath = $local
        return $true
    }
    return $false
}

$haveScript =
    ( -not $OfflineOnly -and (Try-Online) ) -or
    ( Try-Offline )

if (-not $haveScript) {
    Write-Error "Could not acquire Get-WindowsAutopilotInfo.ps1 (no internet and no local fallback)."
    Stop-Transcript | Out-Null 2>$null
    exit 1
}

Write-Host "Using: $scriptPath"
Write-Host "Saving to: $usbCsv and $sysCsv"

# Run the collection
& powershell -NoProfile -ExecutionPolicy Bypass -File $scriptPath -OutputFile $usbCsv

# Also stash a copy on C:\
Copy-Item $usbCsv $sysCsv -Force

Write-Host "Done!"
try { Stop-Transcript | Out-Null } catch {}
