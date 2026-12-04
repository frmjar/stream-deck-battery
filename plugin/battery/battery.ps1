# Lee la bateria del HyperX Cloud Alpha Wireless (dongle 03F0:098D) y del
# Razer Basilisk V3 Pro (dongle HyperSpeed 1532:00AB) por HID y saca JSON.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File battery.ps1 [-Device all|headset|mouse]
#
# Salida (una sola linea JSON en stdout):
#   { "headset": { "ok": true, "connected": true, "level": 95, "charging": false },
#     "mouse":   { "ok": true, "level": 76, "charging": false, "asleep": false },
#     "ts": 1730000000000 }
param(
    [ValidateSet('all', 'headset', 'mouse')]
    [string]$Device = 'all',
    [int]$Retries = 3
)

$ErrorActionPreference = 'Stop'

Add-Type -Path (Join-Path $PSScriptRoot 'Hid.cs')
Add-Type -Path (Join-Path $PSScriptRoot 'Hid2.cs')

$GENERIC_READ  = [uint32]([int64]2147483648)  # 0x80000000
$GENERIC_WRITE = [uint32]([int64]1073741824)  # 0x40000000

function Find-HyperXInterface {
    [Hid]::Enumerate() |
        Where-Object { $_.Vid -eq 0x03F0 -and $_.Pid -eq 0x098D -and $_.UsagePage -eq 0xFF43 -and $_.Usage -eq 0x0202 } |
        Select-Object -First 1
}

function Find-RazerInterface {
    $candidates = [Hid]::Enumerate() |
        Where-Object { $_.Vid -eq 0x1532 -and ($_.Pid -eq 0x00AA -or $_.Pid -eq 0x00AB) -and $_.FeatLen -eq 91 }
    # 0x00AA = raton por cable (cargando/conectado por USB); 0x00AB = dongle.
    # Si esta cableado, el dongle no le llega y hay que leer el de cable.
    $wired = $candidates | Where-Object { $_.Pid -eq 0x00AA } | Select-Object -First 1
    if ($wired) { return $wired }
    return $candidates | Where-Object { $_.Pid -eq 0x00AB } | Select-Object -First 1
}

# ---------------------------------------------------------------- HyperX ----
# Protocolo: informes de 31 bytes "21 BB <cmd>"; respuesta 21 BB <cmd> <valor>.
#   0x03 conexion (2 = conectado), 0x0B bateria (%), 0x0C cargando (0/1).
function Read-HyperX {
    param([int]$Attempt = 1)

    $iface = Find-HyperXInterface
    if (-not $iface) {
        return @{ ok = $false; connected = $false; level = $null; charging = $false;
                  error = 'dongle HyperX no encontrado (03F0:098D)' }
    }

    $hw = [Hid2]::OpenSync($iface.Path, $GENERIC_WRITE)
    if ($hw.ToInt64() -eq -1) {
        return @{ ok = $false; connected = $false; level = $null; charging = $false;
                  error = 'no se pudo abrir el interfaz del dongle HyperX' }
    }
    $hr = [Hid]::Open($iface.Path)
    $rv = New-Object Hid2+PollingReader
    $rv.Start($hr, 31)
    try {
        Start-Sleep -Milliseconds 200

        # 1) estado de conexion
        $b = New-Object byte[] 31; $b[0] = 0x21; $b[1] = 0xBB; $b[2] = 0x03
        $null = [Hid2]::WriteSync($hw, $b)
        $r = [Hid2]::WaitFor($rv, { param($x) $x.Length -ge 4 -and $x[2] -eq 0x03 }, 2500)
        if (-not $r) {
            if ($Attempt -lt $Retries) {
                Start-Sleep -Milliseconds 1200
                return Read-HyperX -Attempt ($Attempt + 1)
            }
            # El dongle esta colgado: no contesta nada ni emite eventos.
            # Casi siempre se arregla desenchufando y volviendo a enchufar.
            return @{ ok = $false; connected = $false; level = $null; charging = $false;
                      error = 'dongle mudo: desenchufa y vuelve a enchufar el USB' }
        }
        $connected = ($r[3] -eq 2)

        if (-not $connected) {
            return @{ ok = $true; connected = $false; level = $null; charging = $false }
        }

        # 2) nivel de bateria
        $b[2] = 0x0B
        $null = [Hid2]::WriteSync($hw, $b)
        $r = [Hid2]::WaitFor($rv, { param($x) $x.Length -ge 4 -and $x[2] -eq 0x0B }, 2500)
        if (-not $r -or $r[3] -gt 100) {
            if ($Attempt -lt $Retries) {
                Start-Sleep -Milliseconds 1200
                return Read-HyperX -Attempt ($Attempt + 1)
            }
            return @{ ok = $false; connected = $true; level = $null; charging = $false;
                      error = 'sin respuesta de bateria' }
        }
        $level = [int]$r[3]

        # 3) estado de carga
        $b[2] = 0x0C
        $null = [Hid2]::WriteSync($hw, $b)
        $r = [Hid2]::WaitFor($rv, { param($x) $x.Length -ge 4 -and $x[2] -eq 0x0C }, 2000)
        $charging = ($r -and $r[3] -eq 1)

        return @{ ok = $true; connected = $true; level = $level; charging = [bool]$charging }
    }
    finally {
        $rv.Stop()
        $null = [Hid2]::CloseHandle($hr)
        $null = [Hid2]::CloseHandle($hw)
    }
}

# ----------------------------------------------------------------- Razer ----
# Feature report de 91 bytes (id 0x00 + 90). Checksum: XOR simple de los bytes
# 3..88 del informe, guardado en el byte 89. Nivel en args[1] (byte 10), 0-255.
#   bateria: clase 0x07 id 0x80 | carga: clase 0x07 id 0x84
#
# OJO: si Razer Synapse esta en marcha compite por el mismo informe HID y puede
# robarnos la respuesta o responder 0x01 (busy). Por eso la captura es en bucle
# apretado y se acepta cualquier respuesta de clase batería con eco de clase/id:
# el formato de respuesta es el mismo, asi que la de Synapse vale igual.
function Send-Razer {
    param([IntPtr]$Handle, [byte]$Id, [byte[]]$Args, [int]$MaxTries = 12)

    $b = New-Object byte[] 91
    $b[1] = 0x00   # status
    $b[2] = 0x1F   # transaction id
    $b[6] = $Args.Length   # data size
    $b[7] = 0x07   # command class
    $b[8] = $Id
    for ($i = 0; $i -lt $Args.Length; $i++) { $b[9 + $i] = $Args[$i] }

    $crc = 0
    for ($i = 3; $i -le 88; $i++) { $crc = $crc -bxor $b[$i] }
    $b[89] = [byte]$crc

    for ($try = 1; $try -le $MaxTries; $try++) {
        $null = [Hid]::SendFeature($Handle, $b, 91)

        # Captura apretada (sin esperas): nos llevamos la respuesta antes de
        # que un paquete del dongle la pise.
        for ($get = 0; $get -lt 50; $get++) {
            $o = [Hid]::GetFeature($Handle, 91)
            if ($o -and $o[7] -eq 0x07 -and $o[8] -eq $Id) {
                if ($o[1] -eq 0x01) { break }   # busy: reenviar
                return $o
            }
        }
    }
    return $null
}

function Read-Razer {
    param([int]$Attempt = 1)

    $iface = Find-RazerInterface
    if (-not $iface) {
        return @{ ok = $false; level = $null; charging = $false; asleep = $false;
                  error = 'raton Razer no encontrado (1532:00AA/00AB)' }
    }

    $h = [Hid]::OpenSync($iface.Path, $GENERIC_WRITE)
    if ($h.ToInt64() -eq -1) {
        return @{ ok = $false; level = $null; charging = $false; asleep = $false;
                  error = 'no se pudo abrir el interfaz del raton' }
    }
    try {
        # Ventana de reintentos: con el ratón en marcha el buzón del feature
        # report se inunda de notificaciones del dongle y las respuestas se
        # pierden en milisegundos; hay que insistir hasta cazar la nuestra.
        # Si el raton esta dormido, el dongle responde 0x04 rapido y limpio.
        $deadline = [DateTime]::UtcNow.AddMilliseconds(6000)
        $response = $null
        $asleep = $false
        while ($true) {
            $o = Send-Razer $h 0x80 @([byte]0x00, [byte]0x00)
            if ($o) {
                if ($o[1] -eq 0x02) { $response = $o; break }
                if ($o[1] -eq 0x04) {
                    # Confirmar con una segunda pasada antes de darlo por dormido.
                    $o2 = Send-Razer $h 0x80 @([byte]0x00, [byte]0x00)
                    if ($o2 -and $o2[1] -eq 0x04) { $asleep = $true; break }
                    if ($o2 -and $o2[1] -eq 0x02) { $response = $o2; break }
                }
            }
            if ([DateTime]::UtcNow -gt $deadline) { break }
            Start-Sleep -Milliseconds 120
        }

        if ($asleep) {
            return @{ ok = $true; level = $null; charging = $false; asleep = $true }
        }
        if (-not $response) {
            return @{ ok = $false; level = $null; charging = $false; asleep = $false;
                      error = 'sin respuesta (buzon ocupado por Synapse o dongle mudo)' }
        }

        $raw = [int]$response[10]
        # Nivel 0 = el raton esta dormido (el dongle devuelve el byte a cero);
        # no es una bateria real de 0 %, asi que lo tratamos como "sin lectura".
        $asleep = ($raw -eq 0)
        $level = if ($asleep) { $null } else { [int][Math]::Round($raw * 100 / 255) }

        $c = Send-Razer $h 0x84 @([byte]0x00, [byte]0x00)
        $charging = ($c -and $c[1] -eq 0x02 -and $c[10] -eq 1)

        return @{ ok = $true; level = $level; charging = [bool]$charging; asleep = $asleep }
    }
    finally { $null = [Hid2]::CloseHandle($h) }
}

# ------------------------------------------------------------------ main ----
$out = [ordered]@{}

if ($Device -eq 'all' -or $Device -eq 'headset') { $out.headset = Read-HyperX }
if ($Device -eq 'all' -or $Device -eq 'mouse')   { $out.mouse   = Read-Razer }

$out.ts = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()

ConvertTo-Json -InputObject ([pscustomobject]$out) -Compress -Depth 5
