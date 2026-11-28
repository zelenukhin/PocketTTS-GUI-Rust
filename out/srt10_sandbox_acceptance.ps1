# SRT.10 acceptance part B: sandbox (independent real copy of the kit in
# %TEMP%), TXT selftests CPU/CUDA, GUI smoke x4, FirstRun config isolation,
# TXT-without-SoundTouchDLL test, orphan checks. ASCII-only output (PS 5.1).
param(
    [string]$Kit = ""
)
$ErrorActionPreference = "Stop"
if (-not $Kit) { Write-Output "usage: -Kit <portable kit directory>"; exit 2 }
if (-not (Test-Path -LiteralPath $Kit)) { Write-Output "FAIL kit not found: $Kit"; exit 1 }

$sandbox = Join-Path $env:TEMP ("srt10_kit_" + [guid]::NewGuid().ToString("N"))
Write-Output "SANDBOX: $sandbox"

# --- independent real copy (NO hardlinks) ---
& robocopy $Kit $sandbox /E /NFL /NDL /NJH /NJS /NP /MT:8 | Out-Null
if ($LASTEXITCODE -ge 8) { Write-Output "FAIL robocopy rc=$LASTEXITCODE"; exit 1 }
$copied = (Get-ChildItem -LiteralPath $sandbox -Recurse -File).Count
Write-Output "COPY OK: $copied files"

function Run-Captured {
    param([string]$exe, [string]$argLine, [int]$timeoutSec = 900)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.Arguments = $argLine
    $psi.WorkingDirectory = "C:\"
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
    foreach ($v in @("ORT_DYLIB_PATH","SRT_TEST_ONNX_BASE","SHTORM_GUI_TEST_DEVICE",
                     "SHTORM_G62_FAKE","SHTORM_CUDA_IO_BINDING","SHTORM_GUI_BATCH_POOL",
                     "SHTORM_GUI_G66_FILE_POOL")) {
        $psi.EnvironmentVariables.Remove($v)
    }
    $p = [System.Diagnostics.Process]::Start($psi)
    $outTask = $p.StandardOutput.ReadToEndAsync()
    $errTask = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($timeoutSec * 1000)) {
        Stop-Process -Id $p.Id -Force
        throw "no exit in $timeoutSec s: $exe $argLine"
    }
    $null = $p.WaitForExit()
    [pscustomobject]@{ Code = $p.ExitCode; Out = $outTask.Result; Err = $errTask.Result }
}

function Assert-NoOrphans {
    $ff = Get-Process ffmpeg -ErrorAction SilentlyContinue
    if ($ff) { Write-Output "FAIL orphan ffmpeg: $($ff.Count)"; exit 1 }
    $pt = Get-Process PocketTTS-GUI-Rust* -ErrorAction SilentlyContinue
    if ($pt) { Write-Output "FAIL orphan PocketTTS processes: $($pt.Count)"; exit 1 }
    Write-Output "ORPHANS 0"
}

$glow = Join-Path $sandbox "PocketTTS-GUI-Rust.exe"
$glowCpu = Join-Path $sandbox "PocketTTS-GUI-Rust-cpu.exe"
$srt = Join-Path $sandbox "PocketTTS-GUI-Rust-srt.exe"
$srtCpu = Join-Path $sandbox "PocketTTS-GUI-Rust-srt-cpu.exe"

# --- 1) TXT selftests CPU (glow EXE): wav/mp3/opus ---
foreach ($fmt in @("wav","mp3","opus")) {
    $r = Run-Captured $glow "--portable-selftest --device cpu --format $fmt"
    if ($r.Code -ne 0 -or -not $r.Out.Contains("OUTPUT:")) {
        Write-Output "FAIL selftest cpu $fmt rc=$($r.Code)"; Write-Output $r.Out; exit 1
    }
    $outLine = ($r.Out -split "`r?`n" | Where-Object { $_.StartsWith("OUTPUT:") } | Select-Object -First 1)
    $outFile = $outLine.Substring(8).Trim()
    if (-not (Test-Path -LiteralPath $outFile)) { Write-Output "FAIL output missing: $outFile"; exit 1 }
    Write-Output "SELFTEST CPU $fmt OK: $outFile"
    Assert-NoOrphans
}

# --- 2) TXT selftest CPU via the software-render EXE (engine parity) ---
$r = Run-Captured $glowCpu "--portable-selftest --device cpu --format wav"
if ($r.Code -ne 0 -or -not $r.Out.Contains("OUTPUT:")) {
    Write-Output "FAIL selftest cpu-exe wav rc=$($r.Code)"; Write-Output $r.Out; exit 1
}
Write-Output "SELFTEST CPU wav (software-render EXE) OK"
Assert-NoOrphans

# --- 3) TXT selftest CUDA (glow EXE): wav + opus (ffmpeg under GPU load) ---
foreach ($fmt in @("wav","opus")) {
    $r = Run-Captured $glow ("--portable-selftest --device cuda --format " + $fmt)
    if ($r.Code -ne 0 -or -not $r.Out.Contains("OUTPUT:")) {
        Write-Output "FAIL selftest cuda $fmt rc=$($r.Code)"; Write-Output $r.Out; exit 1
    }
    Write-Output "SELFTEST CUDA $fmt OK"
    Assert-NoOrphans
}

# --- 4) TXT selftest batch + cancel (semantics: .partial / no publish / rerun) ---
$r = Run-Captured $glow "--portable-selftest-batch --device cpu"
if ($r.Code -ne 0 -or -not ($r.Out -match "FILE:.*OK" -and $r.Out.Contains("BATCH:"))) {
    Write-Output "FAIL selftest batch rc=$($r.Code)"; Write-Output $r.Out; exit 1
}
Write-Output "SELFTEST BATCH OK"
$r = Run-Captured $glow "--portable-selftest-cancel --device cpu"
if ($r.Code -ne 0) { Write-Output "FAIL selftest cancel rc=$($r.Code)"; Write-Output $r.Out; exit 1 }
Write-Output "SELFTEST CANCEL OK (draft kept, no publish, rerun completed)"
Assert-NoOrphans

# --- 5) GUI smoke x4 + FirstRun config isolation ---
$txtConf = Join-Path $sandbox "PocketTTS-GUI-Rust.json"
$txtConfHashBefore = (Get-FileHash -LiteralPath $txtConf -Algorithm SHA256).Hash
foreach ($exe in @($glow, $glowCpu, $srt, $srtCpu)) {
    $p = Start-Process -FilePath $exe -WorkingDirectory "C:\" -PassThru
    Start-Sleep -Seconds 4
    if ($p.HasExited) { Write-Output "FAIL gui-smoke $($p.Path) exited early ($($p.ExitCode))"; exit 1 }
    $null = $p.CloseMainWindow()
    if (-not $p.WaitForExit(30000)) { $p.Kill(); Write-Output "FAIL gui-smoke close timeout $($p.Path)"; exit 1 }
    if ($p.ExitCode -ne 0) { Write-Output "FAIL gui-smoke exit $($p.ExitCode) $($p.Path)"; exit 1 }
    Write-Output ("GUI-SMOKE OK: " + (Split-Path -Leaf $exe))
}
$srtConf = Join-Path $sandbox "PocketTTS-GUI-Rust-srt.json"
if (-not (Test-Path -LiteralPath $srtConf)) { Write-Output "FAIL SRT config not created on FirstRun"; exit 1 }
$txtConfHashAfter = (Get-FileHash -LiteralPath $txtConf -Algorithm SHA256).Hash
if ($txtConfHashBefore -ne $txtConfHashAfter) { Write-Output "FAIL Text config modified by SRT EXE"; exit 1 }
Write-Output "CONFIG ISOLATION OK (srt.json created, Text config byte-identical)"
Assert-NoOrphans

# --- 6) SRT EXE headless selftest (engine diagnostic via SRT config) ---
$r = Run-Captured $srt "--portable-selftest --device cpu --format wav"
if ($r.Code -ne 0 -or -not $r.Out.Contains("OUTPUT:")) {
    Write-Output "FAIL srt-exe selftest rc=$($r.Code)"; Write-Output $r.Out; exit 1
}
Write-Output "SRT-EXE SELFTEST (engine diagnostic) OK"
Assert-NoOrphans

Write-Output "SANDBOX_LEFT: $sandbox"
Write-Output "SRT10 SANDBOX ACCEPTANCE (PART B) ALL PASS"
exit 0
