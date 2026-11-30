param(
    [string]$Time = "02:00",
    [string]$TaskName = "Nordbyran Backup"
)

$scriptPath = Join-Path $PSScriptRoot "backup.ps1"

if (-not (Test-Path $scriptPath)) {
    throw "Hittar inte $scriptPath"
}

# Vad som körs
$action = New-ScheduledTaskAction `
    -Execute "powershell.exe" `
    -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`"" `
    -WorkingDirectory $PSScriptRoot

# När den körs
$trigger = New-ScheduledTaskTrigger -Daily -At $Time

# Körs i efterhand om datorn var avstängd, avbryts efter en timme
$settings = New-ScheduledTaskSettingsSet `
    -StartWhenAvailable `
    -ExecutionTimeLimit (New-TimeSpan -Hours 1)

# Körs som inloggad användare utan sparat lösenord och utan adminrättigheter
$principal = New-ScheduledTaskPrincipal `
    -UserId "$env:USERDOMAIN\$env:USERNAME" `
    -LogonType S4U `
    -RunLevel Limited

Register-ScheduledTask `
    -TaskName $TaskName `
    -Description "Nattlig backup av Nordbyrån till BACKUP01 (examensarbete Grupp 8)" `
    -Action $action `
    -Trigger $trigger `
    -Settings $settings `
    -Principal $principal `
    -Force | Out-Null

Write-Host "Schemalagd aktivitet '$TaskName' skapad. Körs varje dag kl $Time."
Write-Host "Testa direkt med:  Start-ScheduledTask -TaskName '$TaskName'"
