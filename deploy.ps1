param(
    [switch]$NoRestart
)

$ErrorActionPreference = "Stop"

$uuid = "com.ms0.streamdeck-battery"
$source = $PSScriptRoot
$dest = Join-Path $env:APPDATA "Elgato\StreamDeck\Plugins\$uuid.sdPlugin"

if (-not (Test-Path $dest)) {
    New-Item -ItemType Directory -Force -Path $dest | Out-Null
}

robocopy $source $dest /E /XD tools /XF deploy.ps1 readme.md .gitignore /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) {
    throw "Robocopy falló con el código $LASTEXITCODE"
}

Write-Host "Plugin copiado a: $dest" -ForegroundColor Green

if (-not $NoRestart) {
    $streamDeck = Get-Process -Name StreamDeck -ErrorAction SilentlyContinue
    if ($streamDeck) {
        Write-Host "Reiniciando Stream Deck..." -ForegroundColor Yellow
        $streamDeck | Stop-Process -Force
        Start-Sleep -Seconds 2
    }
    Start-Process "C:\Program Files\Elgato\StreamDeck\StreamDeck.exe"
    Write-Host "Stream Deck iniciado." -ForegroundColor Green
}
