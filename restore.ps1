param(
    [string]$ConfigPath = "$PSScriptRoot\config.json",
    [string]$BackupName,
    [switch]$List
)

$LogFile = $null

# Skriver ett meddelande till skärmen och till loggfilen
function Write-Log {
    param(
        [string]$Message,
        [string]$Level = "INFO"
    )

    $time = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $line = "[$time] [$Level] $Message"

    if ($Level -eq "ERROR") {
        Write-Host $line -ForegroundColor Red
    }
    else {
        Write-Host $line
    }

    if ($LogFile) {
        Add-Content -Path $LogFile -Value $line -Encoding UTF8
    }
}

# Läser config.json och gör om den till ett objekt
function Read-Config {
    param([string]$Path)

    if (-not (Test-Path $Path)) {
        throw "Hittar inte $Path. Kör 'terraform apply' först."
    }

    return Get-Content -Path $Path -Raw | ConvertFrom-Json
}

# Kör ett kommando på backupservern via ssh och returnerar svaret
function Invoke-Remote {
    param(
        [string]$Command,
        $Config
    )

    $result = ssh -p $Config.remote_port -i $Config.ssh_key_path `
        -o BatchMode=yes -o StrictHostKeyChecking=yes `
        "$($Config.remote_user)@$($Config.remote_host)" $Command

    if ($LASTEXITCODE -ne 0) {
        throw "Kommandot på servern misslyckades (felkod $LASTEXITCODE): $Command"
    }

    return $result
}

# Hämtar listan över backuper på servern, nyast först
function Get-RemoteBackups {
    param($Config)

    $command = "cd '$($Config.remote_dir)' && ls -1t $($Config.project_name)-*.zip 2>/dev/null || true"
    return @(Invoke-Remote -Config $Config -Command $command) | Where-Object { $_ }
}

# Hämtar en backup från servern med scp
function Get-Backup {
    param(
        [string]$Name,
        [string]$RestoreDir,
        $Config
    )

    $source = "$($Config.remote_user)@$($Config.remote_host):$($Config.remote_dir)/$Name"
    $localZip = Join-Path $RestoreDir $Name

    scp -P $Config.remote_port -i $Config.ssh_key_path `
        -o BatchMode=yes -o StrictHostKeyChecking=yes `
        $source $localZip

    if ($LASTEXITCODE -ne 0) {
        throw "scp misslyckades (felkod $LASTEXITCODE). Kontrollera att servern är igång."
    }

    Write-Log "Backup hämtad: $Name"
    return $localZip
}

# Jämför SHA256 på servern och på den hämtade filen
function Test-DownloadedBackup {
    param(
        [string]$LocalZip,
        [string]$Name,
        $Config
    )

    $localHash = (Get-FileHash -Path $LocalZip -Algorithm SHA256).Hash.ToLower()
    $remoteOutput = Invoke-Remote -Config $Config -Command "sha256sum '$($Config.remote_dir)/$Name'"
    $remoteHash = ($remoteOutput -split '\s+')[0].ToLower()

    if ($localHash -ne $remoteHash) {
        throw "Checksumman stämmer inte! Server: $remoteHash, hämtad: $localHash"
    }

    Write-Log "Verifiering OK: SHA256 $localHash"
}

# Huvudprogrammet
try {
    $config = Read-Config -Path $ConfigPath

    $logDir     = Join-Path $PSScriptRoot $config.log_dir
    $LogFile    = Join-Path $logDir "restore.log"
    $restoreDir = Join-Path $PSScriptRoot "restore"

    $backups = Get-RemoteBackups -Config $config

    if ($backups.Count -eq 0) {
        throw "Det finns inga backuper på servern."
    }

    if ($List) {
        Write-Host "Backuper på $($config.remote_host) (nyast först):"
        foreach ($b in $backups) { Write-Host "  $b" }
        exit 0
    }

    if (-not $BackupName) {
        $BackupName = $backups[0]
    }
    elseif ($backups -notcontains $BackupName) {
        throw "Backupen $BackupName finns inte på servern. Kör .\restore.ps1 -List för att se vilka som finns."
    }

    Write-Log "===== Startar återställning av $BackupName ====="

    if (-not (Test-Path $restoreDir)) {
        New-Item -Path $restoreDir -ItemType Directory | Out-Null
    }

    $localZip = Get-Backup -Name $BackupName -RestoreDir $restoreDir -Config $config
    Test-DownloadedBackup -LocalZip $localZip -Name $BackupName -Config $config

    $targetDir = Join-Path $restoreDir ([System.IO.Path]::GetFileNameWithoutExtension($BackupName))
    Expand-Archive -Path $localZip -DestinationPath $targetDir -Force -ErrorAction Stop
    Remove-Item -Path $localZip

    $fileCount = @(Get-ChildItem -Path $targetDir -File -Recurse).Count
    Write-Log "Klart. $fileCount filer återställda till $targetDir"
    exit 0
}
catch {
    Write-Log "Något gick fel: $($_.Exception.Message)" "ERROR"
    exit 1
}
