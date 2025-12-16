<#
install-openssh.ps1
A helper script to install Win32-OpenSSH (manual release), create administrators_authorized_keys,
apply safe ASCII encoding, fix ACLs, open firewall, and restart sshd.

USAGE: Run in an elevated (Administrator) PowerShell prompt.
Review the variables below, especially $OpenSshUrl and $PublicKey.
#>

param(
    [string]$OpenSshUrl = 'https://github.com/PowerShell/Win32-OpenSSH/releases/download/v8.9.1.0/OpenSSH-Win64.zip',
    [string]$InstallDir = 'C:\Program Files\OpenSSH',
    [string]$AdminKeysPath = 'C:\ProgramData\ssh\administrators_authorized_keys',
    [string]$PublicKey = ''
)

function Assert-Admin {
    if (-not ([bool] (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator))) {
        Write-Error "This script must be run as Administrator."
        exit 1
    }
}

Assert-Admin

# Download and extract (skip download if InstallDir already exists)
if (-not (Test-Path $InstallDir)) {
    $tmp = Join-Path $env:TEMP "openssh_download.zip"
    Write-Host "Downloading OpenSSH from $OpenSshUrl -> $tmp"
    Invoke-WebRequest -Uri $OpenSshUrl -OutFile $tmp -UseBasicParsing
    Write-Host "Creating $InstallDir..."
    New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
    Write-Host "Extracting..."
    Expand-Archive -Path $tmp -DestinationPath $InstallDir -Force
    Remove-Item $tmp -Force
} else {
    Write-Host "Install dir already exists: $InstallDir (skipping download/extract)."
}

# Install services if installer script exists
Push-Location $InstallDir
if (Test-Path ./install-sshd.ps1) {
    Write-Host "Running install-sshd.ps1..."
    try {
        .\install-sshd.ps1
    } catch {
        Write-Warning "install-sshd.ps1 failed or requires manual intervention: $_"
    }
} else {
    Write-Warning "install-sshd.ps1 not found in $InstallDir. Please run installation manually."
}

# Start and set sshd to automatic
Write-Host "Starting sshd and setting StartupType Automatic..."
try {
    Start-Service sshd -ErrorAction SilentlyContinue
    Set-Service -Name sshd -StartupType Automatic
} catch {
    Write-Warning "Could not start or set sshd service: $_"
}

# Add firewall rule if missing
if (-not (Get-NetFirewallRule -DisplayName 'OpenSSH Server' -ErrorAction SilentlyContinue)) {
    Write-Host "Creating firewall rule 'OpenSSH Server' for TCP 22..."
    New-NetFirewallRule -Name sshd -DisplayName 'OpenSSH Server' -Enabled True -Direction Inbound -Protocol TCP -Action Allow -LocalPort 22
} else {
    Write-Host "Firewall rule 'OpenSSH Server' already exists."
}

# Write public key safely
if (-not [string]::IsNullOrWhiteSpace($PublicKey)) {
    Write-Host "Writing administrators_authorized_keys to $AdminKeysPath (ASCII, no BOM)..."
    $dir = Split-Path $AdminKeysPath -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $PublicKey | Out-File -Encoding ascii -FilePath $AdminKeysPath -Force
    Write-Host "Applying ACLs..."
    icacls $AdminKeysPath /inheritance:r | Out-Null
    icacls $AdminKeysPath /grant "Administrators:R" | Out-Null
    Write-Host "Written and ACLs applied. icacls output:"
    icacls $AdminKeysPath
} else {
    Write-Warning "No PublicKey provided. Skip creating administrators_authorized_keys. Provide -PublicKey 'ssh-ed25519 AAAA...' to create it."
}

# Restart sshd
Write-Host "Restarting sshd..."
try {
    Restart-Service sshd -Force -ErrorAction SilentlyContinue
} catch {
    Write-Warning "Restart-Service failed: $_"
}

Write-Host "Done. Verify with:"
Write-Host "  Get-Service sshd"
Write-Host "  netstat -an | findstr :22"
Write-Host "  type $AdminKeysPath"
Pop-Location