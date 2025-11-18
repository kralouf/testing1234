#requires -RunAsAdministrator
<#
.SYNOPSIS
    Installs and configures Splunk Universal Forwarder on Windows systems
.DESCRIPTION
    Downloads, installs, and configures Splunk UF 9.1.1 with Sysmon and Event Log monitoring
.PARAMETER SplunkIndexer
    IP or hostname of the Splunk Enterprise indexer
.PARAMETER DeploymentServer
    IP or hostname of the deployment server (optional)
.PARAMETER InstallPath
    Installation path for Splunk UF (default: C:\Program Files\SplunkUniversalForwarder)
#>

param(
    [Parameter(Mandatory=$true)]
    [string]$SplunkIndexer,
    
    [Parameter(Mandatory=$false)]
    [string]$DeploymentServer = "",
    
    [Parameter(Mandatory=$false)]
    [string]$InstallPath = "C:\Program Files\SplunkUniversalForwarder",
    
    [Parameter(Mandatory=$false)]
    [string]$SplunkPassword = "Splunk2025!",
    
    [Parameter(Mandatory=$false)]
    [int]$IndexerPort = 9997
)

$ErrorActionPreference = "Stop"

# Configuration
$SplunkVersion = "9.1.1"
$SplunkBuild = "64e843ea36b1"
$InstallerName = "splunkforwarder-$SplunkVersion-$SplunkBuild-x64-release.msi"
$DownloadUrl = "https://download.splunk.com/products/universalforwarder/releases/$SplunkVersion/windows/$InstallerName"
$InstallerPath = "$env:TEMP\splunkforwarder.msi"

# Local installer search paths
$LocalSearchPaths = @(
    ".\$InstallerName",
    "..\$InstallerName",
    ".\installers\$InstallerName",
    "$PSScriptRoot\$InstallerName",
    "$PSScriptRoot\installers\$InstallerName",
    "C:\installers\$InstallerName",
    "C:\temp\$InstallerName"
)

Write-Host "=== Splunk Universal Forwarder Installation Script ===" -ForegroundColor Cyan
Write-Host "Indexer: $SplunkIndexer`:$IndexerPort" -ForegroundColor Green

# Function to download file
function Download-File {
    param($Url, $Output)
    
    Write-Host "Downloading Splunk UF from $Url..." -ForegroundColor Yellow
    
    try {
        # Use TLS 1.2
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        
        $webClient = New-Object System.Net.WebClient
        $webClient.DownloadFile($Url, $Output)
        
        Write-Host "Download completed successfully" -ForegroundColor Green
        return $true
    }
    catch {
        Write-Host "Error downloading file: $_" -ForegroundColor Red
        return $false
    }
}

# Function to find local installer
function Find-LocalInstaller {
    Write-Host "Checking for local installer..." -ForegroundColor Yellow
    
    foreach ($path in $LocalSearchPaths) {
        if (Test-Path $path) {
            Write-Host "Found local installer: $path" -ForegroundColor Green
            return $path
        }
    }
    
    # Also search for any .msi file matching the pattern
    $SearchPattern = "splunkforwarder-*-x64-release.msi"
    foreach ($basePath in @(".", "..", ".\installers", "$PSScriptRoot", "$PSScriptRoot\installers", "C:\installers", "C:\temp")) {
        if (Test-Path $basePath) {
            $found = Get-ChildItem -Path $basePath -Filter $SearchPattern -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($found) {
                Write-Host "Found alternative installer: $($found.FullName)" -ForegroundColor Green
                return $found.FullName
            }
        }
    }
    
    return $null
}

# Check if Splunk is already installed
if (Test-Path $InstallPath) {
    Write-Host "Splunk Universal Forwarder already installed at $InstallPath" -ForegroundColor Yellow
    $Reinstall = Read-Host "Do you want to reinstall? (y/n)"
    if ($Reinstall -ne 'y') {
        Write-Host "Installation cancelled" -ForegroundColor Yellow
        exit 0
    }
    
    # Stop and remove existing service
    Write-Host "Stopping Splunk service..." -ForegroundColor Yellow
    Stop-Service -Name SplunkForwarder -ErrorAction SilentlyContinue
    
    Write-Host "Uninstalling existing Splunk UF..." -ForegroundColor Yellow
    $UninstallString = Get-WmiObject -Class Win32_Product | Where-Object { $_.Name -like "*Splunk*Forwarder*" }
    if ($UninstallString) {
        $UninstallString.Uninstall() | Out-Null
    }
    
    Start-Sleep -Seconds 5
}

# Get installer - check local first, then download
$LocalInstaller = Find-LocalInstaller

if ($LocalInstaller) {
    Write-Host "Using local installer: $LocalInstaller" -ForegroundColor Green
    $InstallerPath = $LocalInstaller
}
elseif (Test-Path $InstallerPath) {
    Write-Host "Using cached installer: $InstallerPath" -ForegroundColor Green
}
else {
    Write-Host "No local installer found. Attempting download..." -ForegroundColor Yellow
    if (-not (Download-File -Url $DownloadUrl -Output $InstallerPath)) {
        Write-Host "Failed to download installer and no local copy found." -ForegroundColor Red
        Write-Host "Please download manually from: $DownloadUrl" -ForegroundColor Yellow
        Write-Host "Or place the installer in one of these locations:" -ForegroundColor Yellow
        foreach ($path in $LocalSearchPaths) {
            Write-Host "  - $path" -ForegroundColor Gray
        }
        exit 1
    }
}

# Verify installer exists
if (-not (Test-Path $InstallerPath)) {
    Write-Host "Installer not found at: $InstallerPath" -ForegroundColor Red
    exit 1
}

# Install Splunk Universal Forwarder
Write-Host "Installing Splunk Universal Forwarder..." -ForegroundColor Yellow

$MSIArguments = @(
    "/i"
    "`"$InstallerPath`""
    "AGREETOLICENSE=yes"
    "SERVICESTARTTYPE=auto"
    "LAUNCHSPLUNK=1"
    "SPLUNKUSERNAME=admin"
    "SPLUNKPASSWORD=$SplunkPassword"
    "RECEIVING_INDEXER=$SplunkIndexer`:$IndexerPort"
    "/quiet"
    "/norestart"
)

if ($DeploymentServer -ne "") {
    $MSIArguments += "DEPLOYMENT_SERVER=$DeploymentServer`:8089"
}

Start-Process "msiexec.exe" -ArgumentList $MSIArguments -Wait -NoNewWindow

Write-Host "Installation completed" -ForegroundColor Green

# Wait for service to start
Write-Host "Waiting for Splunk service to start..." -ForegroundColor Yellow
Start-Sleep -Seconds 10

# Configure inputs.conf for Windows Event Logs and Sysmon
Write-Host "Configuring inputs for Windows Event Logs and Sysmon..." -ForegroundColor Yellow

$InputsConf = @"
[default]
host = $env:COMPUTERNAME

# Windows Event Logs - Security
[WinEventLog://Security]
disabled = 0
index = windows

# Windows Event Logs - System
[WinEventLog://System]
disabled = 0
index = windows

# Windows Event Logs - Application
[WinEventLog://Application]
disabled = 0
index = windows

# Sysmon Event Logs
[WinEventLog://Microsoft-Windows-Sysmon/Operational]
disabled = 0
index = sysmon
source = XmlWinEventLog:Microsoft-Windows-Sysmon/Operational

# PowerShell Operational Logs
[WinEventLog://Microsoft-Windows-PowerShell/Operational]
disabled = 0
index = windows

# Windows Defender
[WinEventLog://Microsoft-Windows-Windows Defender/Operational]
disabled = 0
index = windows

# DNS Server logs (if DNS role installed)
[WinEventLog://DNS Server]
disabled = 0
index = windows

# Active Directory logs (if AD role installed)
[WinEventLog://Directory Service]
disabled = 0
index = windows

# IIS logs (if IIS installed)
[monitor://C:\inetpub\logs\LogFiles\W3SVC*\*.log]
disabled = 0
index = iis
sourcetype = iis

"@

$InputsPath = Join-Path $InstallPath "etc\system\local\inputs.conf"
New-Item -ItemType Directory -Path (Split-Path $InputsPath) -Force | Out-Null
$InputsConf | Out-File -FilePath $InputsPath -Encoding UTF8 -Force

# Configure outputs.conf
Write-Host "Configuring outputs..." -ForegroundColor Yellow

$OutputsConf = @"
[tcpout]
defaultGroup = primary_indexers

[tcpout:primary_indexers]
server = $SplunkIndexer`:$IndexerPort
compressed = true

[tcpout-server://$SplunkIndexer`:$IndexerPort]

"@

$OutputsPath = Join-Path $InstallPath "etc\system\local\outputs.conf"
$OutputsConf | Out-File -FilePath $OutputsPath -Encoding UTF8 -Force

# Configure server.conf
Write-Host "Configuring server settings..." -ForegroundColor Yellow

$ServerConf = @"
[general]
serverName = $env:COMPUTERNAME

[diskUsage]
minFreeSpace = 5000

"@

$ServerPath = Join-Path $InstallPath "etc\system\local\server.conf"
$ServerConf | Out-File -FilePath $ServerPath -Encoding UTF8 -Force

# Restart Splunk service to apply configuration
Write-Host "Restarting Splunk service to apply configuration..." -ForegroundColor Yellow
Restart-Service -Name SplunkForwarder -Force

# Wait for service to restart
Start-Sleep -Seconds 10

# Verify service is running
$Service = Get-Service -Name SplunkForwarder
if ($Service.Status -eq "Running") {
    Write-Host "Splunk Universal Forwarder service is running" -ForegroundColor Green
} else {
    Write-Host "WARNING: Splunk service is not running. Status: $($Service.Status)" -ForegroundColor Red
}

# Check if Sysmon is installed
Write-Host "`nChecking Sysmon installation..." -ForegroundColor Yellow
$SysmonService = Get-Service -Name Sysmon64 -ErrorAction SilentlyContinue

if (-not $SysmonService) {
    Write-Host "Sysmon is NOT installed. Install Sysmon for enhanced logging:" -ForegroundColor Yellow
    Write-Host "  1. Download Sysmon from https://docs.microsoft.com/en-us/sysinternals/downloads/sysmon" -ForegroundColor Cyan
    Write-Host "  2. Download SwiftOnSecurity config: https://github.com/SwiftOnSecurity/sysmon-config" -ForegroundColor Cyan
    Write-Host "  3. Install: sysmon64.exe -accepteula -i sysmonconfig-export.xml" -ForegroundColor Cyan
} else {
    Write-Host "Sysmon is installed and running" -ForegroundColor Green
}

# Configure Windows Firewall
Write-Host "`nConfiguring Windows Firewall..." -ForegroundColor Yellow
try {
    New-NetFirewallRule -DisplayName "Splunk Forwarder - Management" -Direction Inbound -LocalPort 8089 -Protocol TCP -Action Allow -ErrorAction SilentlyContinue
    Write-Host "Firewall rule created" -ForegroundColor Green
}
catch {
    Write-Host "Firewall rule may already exist or failed to create" -ForegroundColor Yellow
}

# Summary
Write-Host "`n=== Installation Summary ===" -ForegroundColor Cyan
Write-Host "Installation Path: $InstallPath" -ForegroundColor White
Write-Host "Indexer: $SplunkIndexer`:$IndexerPort" -ForegroundColor White
Write-Host "Service Status: $($(Get-Service -Name SplunkForwarder).Status)" -ForegroundColor White
Write-Host "Configuration Files:" -ForegroundColor White
Write-Host "  - $InputsPath" -ForegroundColor Gray
Write-Host "  - $OutputsPath" -ForegroundColor Gray
Write-Host "  - $ServerPath" -ForegroundColor Gray
Write-Host "`nMonitored Sources:" -ForegroundColor White
Write-Host "  - Security Event Log" -ForegroundColor Gray
Write-Host "  - System Event Log" -ForegroundColor Gray
Write-Host "  - Application Event Log" -ForegroundColor Gray
Write-Host "  - Sysmon (if installed)" -ForegroundColor Gray
Write-Host "  - PowerShell Operational Logs" -ForegroundColor Gray
Write-Host "  - Windows Defender Logs" -ForegroundColor Gray

Write-Host "`nNext Steps:" -ForegroundColor Yellow
Write-Host "  1. Verify data is flowing to indexer: index=windows OR index=sysmon host=$env:COMPUTERNAME" -ForegroundColor Cyan
Write-Host "  2. Install Sysmon if not already installed" -ForegroundColor Cyan
Write-Host "  3. Test forwarding: Get-WinEvent -LogName Security -MaxEvents 5" -ForegroundColor Cyan

Write-Host "`nInstallation completed successfully!" -ForegroundColor Green
