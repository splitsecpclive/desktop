<#
.SYNOPSIS
  Verifies the splitsecpclive Windows installer on a clean CI user.

.DESCRIPTION
  Installs the release installer silently, checks the installed binary, Apps
  & features metadata, shortcuts and Run entry, reinstalls over the existing
  install, then uninstalls and checks that the installed files and registry
  entries are gone while %APPDATA%\splitsecpclive settings are preserved.

  It refuses to run when splitsecpclive is already installed so it cannot
  overwrite a developer's installation.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Installer,

    [Parameter(Mandatory = $true)]
    [string]$Version,

    [Parameter(Mandatory = $true)]
    [string]$StandaloneExe
)

$ErrorActionPreference = 'Stop'

function Assert {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw "ASSERT FAILED: $Message" }
    Write-Host "PASS: $Message"
}

function Get-Sha256 {
    param([string]$Path)
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
}

$installDir = Join-Path $env:LOCALAPPDATA 'splitsecpclive'
$installedExe = Join-Path $installDir 'splitsecpclive.exe'
$uninst = Join-Path $installDir 'unins000.exe'
$appDataDir = Join-Path $env:APPDATA 'splitsecpclive'
$startLnk = Join-Path ([Environment]::GetFolderPath('Programs')) 'splitsecpclive.lnk'
$deskLnk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'splitsecpclive.lnk'
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$arpKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{AC5C0396-EA8C-4F82-8171-489D8CFE3D9F}_is1'
$shell = New-Object -ComObject WScript.Shell

function Test-Shortcut {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    $link = $shell.CreateShortcut($Path)
    return ($link.TargetPath -eq $installedExe -and $link.WorkingDirectory -eq $installDir)
}

Assert (Test-Path -LiteralPath $Installer) "installer exists: $Installer"
Assert (Test-Path -LiteralPath $StandaloneExe) "standalone exe exists: $StandaloneExe"
if (Test-Path -LiteralPath $arpKey) { throw 'splitsecpclive is already installed (ARP entry exists); uninstall it before verifying the installer.' }
if (Test-Path -LiteralPath $installedExe) { throw 'splitsecpclive is already installed; uninstall it before verifying the installer.' }
if (Test-Path -LiteralPath $startLnk) { throw 'splitsecpclive Start menu shortcut already exists; remove the existing install before verifying the installer.' }
if (Test-Path -LiteralPath $deskLnk) { throw 'splitsecpclive Desktop shortcut already exists; remove the existing install before verifying the installer.' }
if ($null -ne (Get-ItemProperty -Path $runKey -Name 'splitsecpclive' -ErrorAction SilentlyContinue)) {
    throw 'splitsecpclive Run entry already exists; remove the existing install before verifying the installer.'
}
if (Get-Process splitsecpclive -ErrorAction SilentlyContinue) { throw 'splitsecpclive is running; stop it before verifying the installer.' }

$createdAppDataDir = -not (Test-Path -LiteralPath $appDataDir)
New-Item -ItemType Directory -Force -Path $appDataDir | Out-Null
$sentinel = Join-Path $appDataDir ("verify-installer-" + [guid]::NewGuid().ToString('N') + '.sentinel')
Set-Content -LiteralPath $sentinel -Value 'keep me' -Encoding ascii
$sentinelHash = Get-Sha256 $sentinel

$logDir = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } else { $env:TEMP }
$installLog = Join-Path $logDir ("splitsec-install-" + [guid]::NewGuid().ToString('N') + '.log')
$uninstallLog = Join-Path $logDir ("splitsec-uninstall-" + [guid]::NewGuid().ToString('N') + '.log')
$installed = $false

function Invoke-Installer {
    param([string]$LogPath)
    $p = Start-Process -FilePath $Installer `
        -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/LOG=$LogPath" `
        -Wait -PassThru
    return $p.ExitCode
}

try {
    $code = Invoke-Installer $installLog
    $installed = $true
    Assert ($code -eq 0) "silent install exit code 0 (got $code)"

    $expectedExeHash = Get-Sha256 $StandaloneExe
    Assert (Test-Path -LiteralPath $installedExe) 'installed exe exists'
    Assert ((Get-Sha256 $installedExe) -eq $expectedExeHash) 'installed exe matches the built standalone exe'
    Assert (Test-Path -LiteralPath (Join-Path $installDir 'docs\README.md')) 'README docs installed'
    Assert (Test-Path -LiteralPath (Join-Path $installDir 'docs\LICENSE')) 'LICENSE docs installed'
    Assert (Test-Path -LiteralPath $uninst) 'uninstaller installed'

    $arp = Get-ItemProperty -Path $arpKey -ErrorAction SilentlyContinue
    Assert ($null -ne $arp) 'Apps & features entry exists'
    Assert ($arp.DisplayName -eq "splitsecpclive $Version") "DisplayName is splitsecpclive $Version (got $($arp.DisplayName))"
    Assert ($arp.DisplayVersion -eq $Version) "DisplayVersion is $Version (got $($arp.DisplayVersion))"
    Assert ($arp.Publisher -eq 'SplitSecPCLive') "Publisher is SplitSecPCLive (got $($arp.Publisher))"
    Assert ($arp.PSChildName -eq '{AC5C0396-EA8C-4F82-8171-489D8CFE3D9F}_is1') 'ARP product code matches the installer AppId'
    Assert ($arp.UninstallString -eq "`"$uninst`"") 'UninstallString points at the installed uninstaller'

    Assert (Test-Shortcut $startLnk) 'Start menu shortcut targets the installed exe'
    Assert (Test-Shortcut $deskLnk) 'Desktop shortcut targets the installed exe'
    $runValue = (Get-ItemProperty -Path $runKey -Name 'splitsecpclive').'splitsecpclive'
    Assert ($runValue -eq "`"$installedExe`"") "Run entry points at the installed exe (got $runValue)"
    Assert ($null -eq (Get-Process splitsecpclive -ErrorAction SilentlyContinue)) 'silent install did not launch the app'
    Assert (Test-Path -LiteralPath $sentinel) 'existing app data still present after install'
    Assert ((Get-Sha256 $sentinel) -eq $sentinelHash) 'existing app data unchanged after install'

    $code = Invoke-Installer $installLog
    Assert ($code -eq 0) "reinstall over existing exit code 0 (got $code)"
    Assert ((Get-Sha256 $installedExe) -eq $expectedExeHash) 'installed exe still matches after reinstall'
    Assert (Test-Shortcut $startLnk) 'Start menu shortcut still correct after reinstall'
    Assert ((Get-ItemProperty -Path $arpKey).DisplayVersion -eq $Version) 'Apps & features version still correct after reinstall'
    Assert ((Get-ItemProperty -Path $runKey -Name 'splitsecpclive').'splitsecpclive' -eq $runValue) 'Run entry still correct after reinstall'

    $p = Start-Process -FilePath $uninst `
        -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/LOG=$uninstallLog" `
        -Wait -PassThru
    Assert ($p.ExitCode -eq 0) "silent uninstall exit code 0 (got $($p.ExitCode))"
    $installed = $false

    $leftovers = @(Get-ChildItem -LiteralPath $installDir -Recurse -Force -ErrorAction SilentlyContinue)
    Assert ($leftovers.Count -eq 0) 'installed files removed by uninstall'
    Assert (-not (Test-Path -LiteralPath $arpKey)) 'Apps & features entry removed by uninstall'
    Assert (-not (Test-Path -LiteralPath $startLnk)) 'Start menu shortcut removed by uninstall'
    Assert (-not (Test-Path -LiteralPath $deskLnk)) 'Desktop shortcut removed by uninstall'
    Assert ($null -eq (Get-ItemProperty -Path $runKey -Name 'splitsecpclive' -ErrorAction SilentlyContinue)) 'Run entry removed by uninstall'
    Assert (Test-Path -LiteralPath $sentinel) 'existing app data still present after uninstall'
    Assert ((Get-Sha256 $sentinel) -eq $sentinelHash) 'existing app data unchanged after uninstall'
    Write-Host "splitsecpclive $Version installer verified."
} finally {
    if ($installed -or (Test-Path -LiteralPath $uninst)) {
        if (Test-Path -LiteralPath $uninst) {
            Start-Process -FilePath $uninst -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART' -Wait | Out-Null
        }
    }
    if ($installed) {
        if (Test-Path -LiteralPath $installDir) { Remove-Item -LiteralPath $installDir -Recurse -Force -ErrorAction SilentlyContinue }
        if (Test-Path -LiteralPath $arpKey) { Remove-Item -LiteralPath $arpKey -Recurse -Force -ErrorAction SilentlyContinue }
        if (Test-Path -LiteralPath $startLnk) { Remove-Item -LiteralPath $startLnk -Force -ErrorAction SilentlyContinue }
        if (Test-Path -LiteralPath $deskLnk) { Remove-Item -LiteralPath $deskLnk -Force -ErrorAction SilentlyContinue }
        Remove-ItemProperty -Path $runKey -Name 'splitsecpclive' -ErrorAction SilentlyContinue
    }
    if ($sentinel -and (Test-Path -LiteralPath $sentinel)) { Remove-Item -LiteralPath $sentinel -Force -ErrorAction SilentlyContinue }
    if ($createdAppDataDir -and (Test-Path -LiteralPath $appDataDir) -and -not (Get-ChildItem -LiteralPath $appDataDir -Force -ErrorAction SilentlyContinue)) {
        Remove-Item -LiteralPath $appDataDir -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath $installLog) { Remove-Item -LiteralPath $installLog -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $uninstallLog) { Remove-Item -LiteralPath $uninstallLog -Force -ErrorAction SilentlyContinue }
}
