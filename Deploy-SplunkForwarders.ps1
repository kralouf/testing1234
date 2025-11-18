#requires -RunAsAdministrator
<#
.SYNOPSIS
    Master deployment script for Splunk Universal Forwarder across infrastructure
.DESCRIPTION
    Orchestrates deployment to all Windows and Linux systems
    Supports remote execution via PowerShell Remoting and SSH
#>

param(
    [Parameter(Mandatory=$true)]
    [string]$SplunkIndexer,
    
    [Parameter(Mandatory=$false)]
    [int]$IndexerPort = 9997,
    
    [Parameter(Mandatory=$false)]
    [string]$DeploymentServer = "",
    
    [Parameter(Mandatory=$false)]
    [string]$SplunkPassword = "ChangeMeNow!123",
    
    [Parameter(Mandatory=$false)]
    [switch]$InstallSysmon
)

$ErrorActionPreference = "Stop"

# Infrastructure Configuration
$Infrastructure = @{
    Windows = @(
        @{Name = "DC01"; Host = "dc01.yourdomain.local"; Role = "Domain Controller"; OS = "Server 2019"}
        @{Name = "WEB01"; Host = "web01.yourdomain.local"; Role = "Web Server"; OS = "Server 2019"}
        @{Name = "FTP01"; Host = "ftp01.yourdomain.local"; Role = "FTP Server"; OS = "Server 2022"}
        @{Name = "WS01"; Host = "ws01.yourdomain.local"; Role = "Workstation"; OS = "Windows 11"}
    )
    Linux = @(
        @{Name = "ECOM"; Host = "ecom.yourdomain.local"; OS = "Ubuntu 24"; User = "root"}
        @{Name = "WEBMAIL"; Host = "webmail.yourdomain.local"; OS = "Fedora 42"; User = "root"}
        @{Name = "WS-UBUNTU"; Host = "ws-ubuntu.yourdomain.local"; OS = "Ubuntu 24"; User = "user"}
    )
}

Write-Host "=== Splunk Universal Forwarder Mass Deployment ===" -ForegroundColor Cyan
Write-Host "Indexer: $SplunkIndexer`:$IndexerPort" -ForegroundColor Green
Write-Host ""

# Function to test connectivity
function Test-HostConnectivity {
    param($Hostname)
    
    Write-Host "  Testing connectivity to $Hostname... " -NoNewline
    if (Test-Connection -ComputerName $Hostname -Count 1 -Quiet) {
        Write-Host "OK" -ForegroundColor Green
        return $true
    } else {
        Write-Host "FAILED" -ForegroundColor Red
        return $false
    }
}

# Function to deploy to Windows systems
function Deploy-WindowsHost {
    param($HostInfo)
    
    Write-Host "`n--- Deploying to $($HostInfo.Name) ($($HostInfo.Host)) ---" -ForegroundColor Cyan
    Write-Host "Role: $($HostInfo.Role) | OS: $($HostInfo.OS)" -ForegroundColor Gray
    
    if (-not (Test-HostConnectivity -Hostname $HostInfo.Host)) {
        Write-Host "Skipping $($HostInfo.Name) - unreachable" -ForegroundColor Yellow
        return $false
    }
    
    try {
        # Test WinRM connectivity
        Write-Host "  Testing WinRM... " -NoNewline
        $Session = New-PSSession -ComputerName $HostInfo.Host -ErrorAction Stop
        Write-Host "OK" -ForegroundColor Green
        
        # Copy installation script
        Write-Host "  Copying installation script..." -ForegroundColor Yellow
        Copy-Item -Path ".\Install-SplunkForwarder-Windows.ps1" -Destination "C:\Temp\" -ToSession $Session -Force
        
        if ($InstallSysmon) {
            Copy-Item -Path ".\Install-Sysmon.ps1" -Destination "C:\Temp\" -ToSession $Session -Force
        }
        
        # Execute installation
        Write-Host "  Executing installation..." -ForegroundColor Yellow
        
        $InstallScript = @"
Set-Location C:\Temp
`$env:SplunkPassword = '$SplunkPassword'
.\Install-SplunkForwarder-Windows.ps1 -SplunkIndexer '$SplunkIndexer' -IndexerPort $IndexerPort -SplunkPassword '$SplunkPassword' -DeploymentServer '$DeploymentServer'
"@
        
        if ($InstallSysmon) {
            $InstallScript += "`n.\Install-Sysmon.ps1"
        }
        
        Invoke-Command -Session $Session -ScriptBlock {
            param($Script)
            Invoke-Expression $Script
        } -ArgumentList $InstallScript
        
        Remove-PSSession $Session
        
        Write-Host "  Deployment completed successfully!" -ForegroundColor Green
        return $true
        
    } catch {
        Write-Host "  ERROR: $_" -ForegroundColor Red
        if ($Session) { Remove-PSSession $Session -ErrorAction SilentlyContinue }
        return $false
    }
}

# Function to deploy to Linux systems
function Deploy-LinuxHost {
    param($HostInfo)
    
    Write-Host "`n--- Deploying to $($HostInfo.Name) ($($HostInfo.Host)) ---" -ForegroundColor Cyan
    Write-Host "OS: $($HostInfo.OS) | User: $($HostInfo.User)" -ForegroundColor Gray
    
    if (-not (Test-HostConnectivity -Hostname $HostInfo.Host)) {
        Write-Host "Skipping $($HostInfo.Name) - unreachable" -ForegroundColor Yellow
        return $false
    }
    
    try {
        # Test SSH connectivity
        Write-Host "  Testing SSH... " -NoNewline
        $null = ssh -o ConnectTimeout=5 -o StrictHostKeyChecking=no "$($HostInfo.User)@$($HostInfo.Host)" "echo OK" 2>&1
        if ($LASTEXITCODE -eq 0) {
            Write-Host "OK" -ForegroundColor Green
        } else {
            Write-Host "FAILED" -ForegroundColor Red
            Write-Host "  Ensure SSH key authentication is configured" -ForegroundColor Yellow
            return $false
        }
        
        # Copy installation script
        Write-Host "  Copying installation script..." -ForegroundColor Yellow
        scp -o StrictHostKeyChecking=no ".\install-splunk-forwarder-linux.sh" "$($HostInfo.User)@$($HostInfo.Host):/tmp/"
        
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to copy script"
        }
        
        # Execute installation
        Write-Host "  Executing installation..." -ForegroundColor Yellow
        
        $SSHCommand = @"
chmod +x /tmp/install-splunk-forwarder-linux.sh
export SPLUNK_PASSWORD='$SplunkPassword'
sudo /tmp/install-splunk-forwarder-linux.sh '$SplunkIndexer' $IndexerPort '$DeploymentServer'
"@
        
        ssh -o StrictHostKeyChecking=no "$($HostInfo.User)@$($HostInfo.Host)" $SSHCommand
        
        if ($LASTEXITCODE -eq 0) {
            Write-Host "  Deployment completed successfully!" -ForegroundColor Green
            return $true
        } else {
            throw "Installation script failed with exit code $LASTEXITCODE"
        }
        
    } catch {
        Write-Host "  ERROR: $_" -ForegroundColor Red
        return $false
    }
}

# Pre-flight checks
Write-Host "=== Pre-flight Checks ===" -ForegroundColor Cyan

# Check if scripts exist
if (-not (Test-Path ".\Install-SplunkForwarder-Windows.ps1")) {
    Write-Host "ERROR: Install-SplunkForwarder-Windows.ps1 not found" -ForegroundColor Red
    exit 1
}

if (-not (Test-Path ".\install-splunk-forwarder-linux.sh")) {
    Write-Host "ERROR: install-splunk-forwarder-linux.sh not found" -ForegroundColor Red
    exit 1
}

if ($InstallSysmon -and -not (Test-Path ".\Install-Sysmon.ps1")) {
    Write-Host "ERROR: Install-Sysmon.ps1 not found" -ForegroundColor Red
    exit 1
}

# Check if SSH is available for Linux deployments
$SSHAvailable = $null -ne (Get-Command ssh -ErrorAction SilentlyContinue)
if (-not $SSHAvailable -and $Infrastructure.Linux.Count -gt 0) {
    Write-Host "WARNING: SSH not found. Linux deployments will fail." -ForegroundColor Yellow
    Write-Host "Install OpenSSH Client or use WSL for Linux deployments" -ForegroundColor Yellow
    
    $Continue = Read-Host "Continue anyway? (y/n)"
    if ($Continue -ne 'y') {
        exit 1
    }
}

Write-Host "Pre-flight checks passed`n" -ForegroundColor Green

# Deployment confirmation
Write-Host "=== Deployment Plan ===" -ForegroundColor Cyan
Write-Host "Windows Systems: $($Infrastructure.Windows.Count)" -ForegroundColor White
foreach ($host in $Infrastructure.Windows) {
    Write-Host "  - $($host.Name) ($($host.Host)) - $($host.Role)" -ForegroundColor Gray
}

Write-Host "`nLinux Systems: $($Infrastructure.Linux.Count)" -ForegroundColor White
foreach ($host in $Infrastructure.Linux) {
    Write-Host "  - $($host.Name) ($($host.Host)) - $($host.OS)" -ForegroundColor Gray
}

Write-Host "`nSplunk Configuration:" -ForegroundColor White
Write-Host "  Indexer: $SplunkIndexer`:$IndexerPort" -ForegroundColor Gray
if ($DeploymentServer) {
    Write-Host "  Deployment Server: $DeploymentServer" -ForegroundColor Gray
}
Write-Host "  Install Sysmon: $InstallSysmon" -ForegroundColor Gray

Write-Host ""
$Confirm = Read-Host "Proceed with deployment? (y/n)"
if ($Confirm -ne 'y') {
    Write-Host "Deployment cancelled" -ForegroundColor Yellow
    exit 0
}

# Deploy to all systems
$Results = @{
    Windows = @{Success = @(); Failed = @()}
    Linux = @{Success = @(); Failed = @()}
}

# Deploy to Windows systems
Write-Host "`n=== Deploying to Windows Systems ===" -ForegroundColor Cyan

foreach ($WinHost in $Infrastructure.Windows) {
    $Success = Deploy-WindowsHost -HostInfo $WinHost
    
    if ($Success) {
        $Results.Windows.Success += $WinHost.Name
    } else {
        $Results.Windows.Failed += $WinHost.Name
    }
    
    Start-Sleep -Seconds 2
}

# Deploy to Linux systems
Write-Host "`n=== Deploying to Linux Systems ===" -ForegroundColor Cyan

foreach ($LinuxHost in $Infrastructure.Linux) {
    $Success = Deploy-LinuxHost -HostInfo $LinuxHost
    
    if ($Success) {
        $Results.Linux.Success += $LinuxHost.Name
    } else {
        $Results.Linux.Failed += $LinuxHost.Name
    }
    
    Start-Sleep -Seconds 2
}

# Summary
Write-Host "`n=== Deployment Summary ===" -ForegroundColor Cyan

Write-Host "`nWindows Systems:" -ForegroundColor White
Write-Host "  Successful: $($Results.Windows.Success.Count)" -ForegroundColor Green
if ($Results.Windows.Success.Count -gt 0) {
    $Results.Windows.Success | ForEach-Object { Write-Host "    - $_" -ForegroundColor Gray }
}

Write-Host "  Failed: $($Results.Windows.Failed.Count)" -ForegroundColor Red
if ($Results.Windows.Failed.Count -gt 0) {
    $Results.Windows.Failed | ForEach-Object { Write-Host "    - $_" -ForegroundColor Gray }
}

Write-Host "`nLinux Systems:" -ForegroundColor White
Write-Host "  Successful: $($Results.Linux.Success.Count)" -ForegroundColor Green
if ($Results.Linux.Success.Count -gt 0) {
    $Results.Linux.Success | ForEach-Object { Write-Host "    - $_" -ForegroundColor Gray }
}

Write-Host "  Failed: $($Results.Linux.Failed.Count)" -ForegroundColor Red
if ($Results.Linux.Failed.Count -gt 0) {
    $Results.Linux.Failed | ForEach-Object { Write-Host "    - $_" -ForegroundColor Gray }
}

$TotalSuccess = $Results.Windows.Success.Count + $Results.Linux.Success.Count
$TotalFailed = $Results.Windows.Failed.Count + $Results.Linux.Failed.Count
$TotalSystems = $TotalSuccess + $TotalFailed

Write-Host "`nOverall: $TotalSuccess/$TotalSystems systems deployed successfully" -ForegroundColor $(if ($TotalFailed -eq 0) { "Green" } else { "Yellow" })

Write-Host "`nNext Steps:" -ForegroundColor Cyan
Write-Host "  1. Verify data forwarding on Splunk Enterprise:" -ForegroundColor White
Write-Host "     index=windows OR index=linux OR index=sysmon | stats count by host" -ForegroundColor Gray
Write-Host "  2. Check for connectivity issues in Splunk:" -ForegroundColor White
Write-Host "     Settings > Forwarder Management" -ForegroundColor Gray
Write-Host "  3. Review individual system logs for any errors" -ForegroundColor White

Write-Host "`nDeployment completed!" -ForegroundColor Green
