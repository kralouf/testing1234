#requires -RunAsAdministrator
<#
.SYNOPSIS
    Downloads and installs Sysmon with SwiftOnSecurity configuration
.DESCRIPTION
    Automates Sysmon installation for enhanced Windows logging
#>

$ErrorActionPreference = "Stop"

Write-Host "=== Sysmon Installation Script ===" -ForegroundColor Cyan

# Configuration
$TempPath = "$env:TEMP\Sysmon"
$SysmonZip = "C:\installers\Sysmon.zip"
$SysmonConfig = "C:\installers\sysmonconfig.xml"

# Create temp directory
New-Item -ItemType Directory -Path $TempPath -Force | Out-Null

# Extract Sysmon
Write-Host "Extracting Sysmon..." -ForegroundColor Yellow
Expand-Archive -Path $SysmonZip -DestinationPath $TempPath -Force

# Check if Sysmon is already installed
$SysmonService = Get-Service -Name Sysmon64 -ErrorAction SilentlyContinue

if ($SysmonService) {
    Write-Host "Sysmon is already installed. Updating configuration..." -ForegroundColor Yellow
    & "$TempPath\Sysmon64.exe" -c $SysmonConfig -accepteula
} else {
    Write-Host "Installing Sysmon..." -ForegroundColor Yellow
    & "$TempPath\Sysmon64.exe" -i $SysmonConfig -accepteula
}

# Verify installation
$SysmonService = Get-Service -Name Sysmon64 -ErrorAction SilentlyContinue

if ($SysmonService -and $SysmonService.Status -eq "Running") {
    Write-Host "`nSysmon installed and running successfully!" -ForegroundColor Green
    Write-Host "Service Status: $($SysmonService.Status)" -ForegroundColor White
    
    # Configure Event Log size
    Write-Host "`nConfiguring Sysmon Event Log size..." -ForegroundColor Yellow
    wevtutil sl "Microsoft-Windows-Sysmon/Operational" /ms:1073741824  # 1GB
    Write-Host "Sysmon Event Log size set to 1GB" -ForegroundColor Green
    
    # Verify events are being logged
    Write-Host "`nVerifying Sysmon events..." -ForegroundColor Yellow
    $RecentEvents = Get-WinEvent -LogName "Microsoft-Windows-Sysmon/Operational" -MaxEvents 5 -ErrorAction SilentlyContinue
    
    if ($RecentEvents) {
        Write-Host "Recent Sysmon events found: $($RecentEvents.Count)" -ForegroundColor Green
    } else {
        Write-Host "No recent events found yet. This is normal for a fresh install." -ForegroundColor Yellow
    }
} else {
    Write-Host "`nWARNING: Sysmon service is not running!" -ForegroundColor Red
    exit 1
}

# Cleanup
Write-Host "`nCleaning up temporary files..." -ForegroundColor Yellow
Remove-Item -Path $TempPath -Recurse -Force

Write-Host "`nNext Steps:" -ForegroundColor Cyan
Write-Host "  1. Verify Sysmon logs in Event Viewer: Microsoft-Windows-Sysmon/Operational" -ForegroundColor White
Write-Host "  2. Check Splunk for Sysmon data: index=sysmon" -ForegroundColor White
Write-Host "  3. Generate test event: Start-Process notepad.exe" -ForegroundColor White

Write-Host "`nSysmon installation completed!" -ForegroundColor Green
