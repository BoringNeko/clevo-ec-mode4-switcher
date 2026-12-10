param(
    [switch]$Mode4,
    [switch]$RestorePerf,
    [switch]$StatusOnly,
    [switch]$SilentAuto,
    [int]$RecheckSeconds = 15,
    [string]$LogPath = ""
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($LogPath)) {
    $LogPath = Join-Path $PSScriptRoot "mode4_autostart.log"
}

function Write-Log([string]$Msg) {
    $line = "[{0}] {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Msg
    if (-not $SilentAuto) {
        Write-Host $Msg
    }
    if ($SilentAuto -and $LogPath) {
        try {
            $lines = @()
            if (Test-Path $LogPath) {
                $lines = @(Get-Content -Path $LogPath -Encoding UTF8 -ErrorAction SilentlyContinue)
            }
            $lines += $line
            if ($lines.Count -gt 120) {
                $lines = $lines[-120..-1]
            }
            Set-Content -Path $LogPath -Value $lines -Encoding UTF8
        } catch {
            # Ignore log write errors so mode switch still succeeds
        }
    }
}

function Find-InsydeDchuDll {
    $candidates = @(
        Get-ChildItem "C:\Windows\System32\DriverStore\FileRepository\acpibridge*" -Recurse -Filter "InsydeDCHU.dll" -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending |
            Select-Object -ExpandProperty FullName
    )
    if ($candidates.Count -gt 0) {
        return $candidates[0]
    }
    $fallbacks = @(
        "C:\Windows\System32\InsydeDCHU.dll",
        "C:\Program Files\OEM\Control Center\InsydeDCHU.dll"
    )
    foreach ($p in $fallbacks) {
        if (Test-Path $p) { return $p }
    }
    return $null
}

$dll = Find-InsydeDchuDll
if (-not $dll) {
    Write-Log "ERROR: InsydeDCHU.dll not found. Please ensure Clevo Control Center / AcpiBridge driver is installed."
    exit 2
}

$dllEsc = $dll.Replace('\', '\\')
$code = @"
using System;
using System.Runtime.InteropServices;

public static class ClevoDchu {
    [DllImport("$dllEsc", CallingConvention = CallingConvention.Cdecl)]
    public static extern int GetDCHU_Data_Integer(int command, byte[] outBuf);

    [DllImport("$dllEsc", CallingConvention = CallingConvention.Cdecl)]
    public static extern int GetDCHU_Data_Buffer(int command, byte[] outBuf);

    [DllImport("$dllEsc", CallingConvention = CallingConvention.Cdecl)]
    public static extern int SetDCHU_Data(int command, byte[] inBuf, int length);
}
"@

Add-Type -TypeDefinition $code -Language CSharp

function Get-DchuInt([int]$cmd) {
    $buf = New-Object byte[] 256
    $rc = [ClevoDchu]::GetDCHU_Data_Integer($cmd, $buf)
    if ($rc -eq 0) { throw ("GetDCHU_Data_Integer(0x{0:X}) failed (rc=0)" -f $cmd) }
    return [BitConverter]::ToUInt32($buf, 0)
}

function Get-DchuBuf([int]$cmd) {
    $buf = New-Object byte[] 256
    $rc = [ClevoDchu]::GetDCHU_Data_Buffer($cmd, $buf)
    if ($rc -eq 0) { throw ("GetDCHU_Data_Buffer(0x{0:X}) failed (rc=0)" -f $cmd) }
    return $buf
}

function Set-DchuU32([int]$cmd, [uint32]$val) {
    $buf = [BitConverter]::GetBytes($val)
    $rc = [ClevoDchu]::SetDCHU_Data($cmd, $buf, $buf.Length)
    if ($rc -eq 0) { throw ("SetDCHU_Data(0x{0:X}, 0x{1:X8}) failed (rc=0)" -f $cmd, $val) }
    return $rc
}

function Read-EcH2RamByte([byte]$off) {
    $null = Set-DchuU32 0x6B ([uint32]$off)
    $b = Get-DchuBuf 0x73
    return $b[0]
}

function Get-StatusObj {
    $psf1 = Get-DchuInt 0x52
    $psf4 = Get-DchuInt 0x60
    $d9   = Read-EcH2RamByte 0xD9
    $modeMask = $d9 -band 0x0D
    $modeName = switch ($modeMask) {
        0x00 { "Entertainment (0x00, _Q6C bypassed)" }
        0x01 { "Mode 4 Perf+Boost (0x01, _Q6C bypassed!)" }
        0x04 { "Performance (0x04, _Q6C 180W trap ACTIVE)" }
        0x08 { "Quiet (0x08)" }
        0x0C { "PowerSaving (0x0C)" }
        default { "Unknown (0x{0:X2})" -f $modeMask }
    }
    return [pscustomobject]@{
        PSF1     = $psf1
        PSF4     = $psf4
        D9       = $d9
        ModeMask = $modeMask
        Text     = ("PSF1=0x{0:X8} PSF4=0x{1:X8} (bit2={2}) EC[0x01D9]=0x{3:X2} -> {4}" -f `
            $psf1, $psf4, (($psf4 -band 4) -ne 0), $d9, $modeName)
    }
}

function Show-Status([string]$Label) {
    $st = Get-StatusObj
    Write-Log ("[{0}] {1}" -f $Label, $st.Text)
    return $st
}

if ($SilentAuto) {
    # Retry until AcpiBridge/DCHU responds (up to ~30s on cold boot)
    for ($attempt = 1; $attempt -le 10; $attempt++) {
        try {
            $before = Show-Status "AUTO-BEFORE"
            break
        } catch {
            if ($attempt -eq 10) {
                Write-Log ("ERROR: DCHU not ready after 10 attempts: {0}" -f $_.Exception.Message)
                exit 3
            }
            Start-Sleep -Seconds 3
        }
    }

    if ($before.ModeMask -ne 0x01) {
        $rc = Set-DchuU32 0x79 0x19000042
        Write-Log ("Applied Mode 4 (0x19000042) rc={0}" -f $rc)
        Start-Sleep -Milliseconds 600
        $after = Show-Status "AUTO-AFTER"
    } else {
        Write-Log "Already in Mode 4 (EC[0x01D9] mask=0x01), no write needed."
        $after = $before
    }

    # Re-check after Control Center finishes late startup initialization
    if ($RecheckSeconds -gt 0) {
        Start-Sleep -Seconds $RecheckSeconds
        $recheck = Get-StatusObj
        if ($recheck.ModeMask -ne 0x01) {
            Write-Log ("Control Center overrode EC[0x01D9] to 0x{0:X2}; re-applying Mode 4..." -f $recheck.D9)
            $null = Set-DchuU32 0x79 0x19000042
            Start-Sleep -Milliseconds 600
            $recheck = Show-Status "AUTO-REAPPLIED"
        } else {
            Write-Log ("[AUTO-VERIFIED +{0}s] {1}" -f $RecheckSeconds, $recheck.Text)
        }
        if ($recheck.ModeMask -ne 0x01) {
            Write-Log "ERROR: Mode 4 did not stick after re-apply."
            exit 4
        }
    } elseif ($after.ModeMask -ne 0x01) {
        Write-Log "ERROR: Mode 4 switch did not take effect."
        exit 4
    }
    exit 0
}

$null = Show-Status "BEFORE"

if ($Mode4) {
    Write-Log "Switching to EC Mode 4 (0x19000042: Performance BIOS/CPU/GPU + EC Boost Fan, bypassing 180W _Q6C)..."
    $rc = Set-DchuU32 0x79 0x19000042
    Write-Log ("  SetDCHU_Data(0x79, 0x19000042) rc={0}" -f $rc)
    Start-Sleep -Milliseconds 600
    $null = Show-Status "AFTER"
} elseif ($RestorePerf) {
    Write-Log "Restoring standard Performance mode (0x19000002)..."
    $rc = Set-DchuU32 0x79 0x19000002
    Write-Log ("  SetDCHU_Data(0x79, 0x19000002) rc={0}" -f $rc)
    Start-Sleep -Milliseconds 600
    $null = Show-Status "AFTER"
}
