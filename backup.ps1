# backup.ps1 - Automatiserad och verifierad backup till BACKUP01
#
# Flöde:
#   1. Läser config.json (skapad av Terraform)
#   2. Packar källmappen till en zip-fil och kontrollerar att alla filer kom med
#   3. Skickar zip-filen till backupservern med scp (krypterat via SSH)
#   4. Jämför SHA256-checksumma lokalt och på servern
#   5. Rensar gamla backuper lokalt och på servern
#   6. Loggar allt med tidsstämpel
#
# Körs så här:   .\backup.ps1
# Annan config:  .\backup.ps1 -ConfigPath .\annan.json

param(
    [string]$ConfigPath = "$PSScriptRoot\config.json"
)

$LogFile = $null

# --- Skriver ett meddelande till skärmen och till loggfilen ---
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

# --- Läser config.json och gör om den till ett objekt ---
function Read-Config {
    param([string]$Path)

    if (-not (Test-Path $Path)) {
        throw "Hittar inte $Path. Kör 'terraform apply' först."
    }

    return Get-Content -Path $Path -Raw | ConvertFrom-Json
}

# --- Packar källmappen till en zip-fil med datum och tid i namnet ---
function New-Backup {
    param(
        [string]$SourceDir,
        [string]$BackupDir,
        [string]$ProjectName
    )

    if (-not (Test-Path $SourceDir)) {
        throw "Källmappen $SourceDir finns inte."
    }

    $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $zipPath = Join-Path $BackupDir "$ProjectName-$stamp.zip"

    Compress-Archive -Path "$SourceDir\*" -DestinationPath $zipPath -ErrorAction Stop
    return $zipPath
}

# --- Kontrollerar att zip-filen innehåller lika många filer som källmappen ---
function Test-LocalBackup {
    param(
        [string]$ZipPath,
        [string]$SourceDir
    )

    $tempDir = Join-Path ([System.IO.Path]::GetTempPath()) "backup-test-$(Get-Random)"
    Expand-Archive -Path $ZipPath -DestinationPath $tempDir -ErrorAction Stop

    $sourceCount = @(Get-ChildItem -Path $SourceDir -File -Recurse).Count
    $backupCount = @(Get-ChildItem -Path $tempDir -File -Recurse).Count

    Remove-Item -Path $tempDir -Recurse -Force

    if ($sourceCount -ne $backupCount) {
        throw "Lokal verifiering misslyckades: $backupCount av $sourceCount filer finns i backupen."
    }

    Write-Log "Lokal verifiering OK: $backupCount av $sourceCount filer finns i backupen"
}

# --- Skickar zip-filen till backupservern med scp ---
function Send-Backup {
    param(
        [string]$ZipPath,
        $Config
    )

    $target = "$($Config.remote_user)@$($Config.remote_host):$($Config.remote_dir)/"

    # BatchMode=yes: frågar aldrig efter lösenord, misslyckas hellre direkt.
    # StrictHostKeyChecking=yes: vägrar ansluta om serverns fingeravtryck ändrats.
    scp -P $Config.remote_port -i $Config.ssh_key_path `
        -o BatchMode=yes -o StrictHostKeyChecking=yes `
        $ZipPath $target

    if ($LASTEXITCODE -ne 0) {
        throw "scp misslyckades (felkod $LASTEXITCODE). Kontrollera att servern är igång."
    }

    Write-Log "Backup skickad till $target"
}

# --- Kör ett kommando på backupservern via ssh och returnerar svaret ---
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

# --- Jämför SHA256-checksumma lokalt och på servern ---
function Test-RemoteBackup {
    param(
        [string]$ZipPath,
        $Config
    )

    $fileName = Split-Path $ZipPath -Leaf
    $localHash = (Get-FileHash -Path $ZipPath -Algorithm SHA256).Hash.ToLower()

    # sha256sum svarar med "<checksumma>  <filnamn>", vi vill bara ha första delen
    $remoteOutput = Invoke-Remote -Config $Config -Command "sha256sum '$($Config.remote_dir)/$fileName'"
    $remoteHash = ($remoteOutput -split '\s+')[0].ToLower()

    if ($localHash -ne $remoteHash) {
        throw "Checksumman stämmer inte! Lokal: $localHash, server: $remoteHash"
    }

    Write-Log "Serververifiering OK: SHA256 $localHash"
}

# --- Tar bort de äldsta lokala backuperna om det finns för många ---
function Remove-OldLocalBackups {
    param(
        [string]$BackupDir,
        [string]$ProjectName,
        [int]$MaxBackups
    )

    $backups = @(Get-ChildItem -Path $BackupDir -Filter "$ProjectName-*.zip" | Sort-Object Name -Descending)
    $removed = 0

    foreach ($old in ($backups | Select-Object -Skip $MaxBackups)) {
        Remove-Item -Path $old.FullName
        Write-Log "Tog bort gammal lokal backup: $($old.Name)"
        $removed++
    }

    Write-Log "Lokalt sparas $([Math]::Min($backups.Count, $MaxBackups)) av max $MaxBackups backuper"
    return $removed
}

# --- Tar bort de äldsta backuperna på servern om det finns för många ---
function Remove-OldRemoteBackups {
    param($Config)

    $keepFrom = [int]$Config.max_backups_remote + 1

    # Listar backuperna nyast först, hoppar över de N nyaste och tar bort resten.
    # Skriver ut namnet på varje fil som tas bort så att vi kan logga det.
    $command = "cd '$($Config.remote_dir)' && ls -1t $($Config.project_name)-*.zip 2>/dev/null | tail -n +$keepFrom | while read f; do rm -f -- `"`$f`" && echo `"`$f`"; done"

    $removedFiles = @(Invoke-Remote -Config $Config -Command $command) | Where-Object { $_ }

    foreach ($file in $removedFiles) {
        Write-Log "Tog bort gammal backup på servern: $file"
    }

    Write-Log "På servern sparas max $($Config.max_backups_remote) backuper"
    return $removedFiles.Count
}

# --- Huvudprogrammet ---
try {
    $config = Read-Config -Path $ConfigPath

    # Sökvägarna i config.json är relativa till projektmappen
    $sourceDir = Join-Path $PSScriptRoot $config.source_dir
    $backupDir = Join-Path $PSScriptRoot $config.local_backup_dir
    $logDir    = Join-Path $PSScriptRoot $config.log_dir
    $LogFile   = Join-Path $logDir "backup.log"

    Write-Log "===== Startar backup för $($config.project_name) ====="

    $zipPath = New-Backup -SourceDir $sourceDir -BackupDir $backupDir -ProjectName $config.project_name
    Write-Log "Backup skapad: $(Split-Path $zipPath -Leaf)"

    Test-LocalBackup -ZipPath $zipPath -SourceDir $sourceDir
    Send-Backup -ZipPath $zipPath -Config $config
    Test-RemoteBackup -ZipPath $zipPath -Config $config

    $removedLocal  = Remove-OldLocalBackups -BackupDir $backupDir -ProjectName $config.project_name -MaxBackups $config.max_backups_local
    $removedRemote = Remove-OldRemoteBackups -Config $config

    Write-Log "Klart. Borttagna gamla backuper: $removedLocal lokalt, $removedRemote på servern."
    exit 0
}
catch {
    Write-Log "Något gick fel: $($_.Exception.Message)" "ERROR"
    exit 1
}
