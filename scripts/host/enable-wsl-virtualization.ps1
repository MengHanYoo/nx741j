# enable-wsl-virtualization.ps1 - run in an elevated PowerShell (Run as Administrator)
# Enables the Windows features WSL2 needs and reports the remaining BIOS requirement.
$ErrorActionPreference = 'Stop'
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  Write-Host 'Please run this script as Administrator.' -ForegroundColor Red
  exit 1
}
foreach ($f in 'VirtualMachinePlatform','HypervisorPlatform','Microsoft-Windows-Subsystem-Linux') {
  $state = (Get-WindowsOptionalFeature -Online -FeatureName $f).State
  Write-Host ("{0}: {1}" -f $f, $state)
  if ($state -ne 'Enabled') {
    Write-Host ("Enabling {0} ..." -f $f)
    Enable-WindowsOptionalFeature -Online -FeatureName $f -All -NoRestart | Out-Null
  }
}
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$cs  = Get-CimInstance Win32_ComputerSystem
Write-Host ''
Write-Host ("HypervisorPresent              = {0}" -f $cs.HypervisorPresent)
Write-Host ("VirtualizationFirmwareEnabled  = {0}" -f $cpu.VirtualizationFirmwareEnabled)
if (-not $cpu.VirtualizationFirmwareEnabled) {
  Write-Host ''
  Write-Host 'BIOS/UEFI still has AMD SVM (Secure Virtual Machine) disabled.' -ForegroundColor Yellow
  Write-Host 'Reboot into BIOS and enable: Advanced -> CPU Configuration -> SVM Mode = Enabled'
  Write-Host '(ASUS boards: Advanced -> CPU Configuration -> SVM Mode). Save and exit.'
}
Write-Host ''
Write-Host 'After the BIOS change: reboot Windows, then run:  wsl --shutdown ; wsl -d Ubuntu -u root bash -c "nproc; free -g"'
Write-Host 'Expected: 16 and about 20 GB.'
