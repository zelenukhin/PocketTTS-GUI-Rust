# SRT.10 acceptance part B2: continue on the existing sandbox from part B
# (batch re-check with correct pattern, cancel, GUI smoke x4, FirstRun
# isolation, SRT-EXE engine selftest, no-DLL TXT test). ASCII-only (PS 5.1).
param(
    [string]$Sandbox = ""
)
$ErrorActionPreference = "Stop"
if (-not $Sandbox) { Write-Output "usage: -Sandbox <path from part B>"; exit 2 }
if (-not (Test-Path -LiteralPath $Sandbox)) { Write-Output "FAIL sandbox not found: $Sandbox"; exit 1 }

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

$glow = Join-Path $Sandbox "PocketTTS-GUI-Rust.exe"
$glowCpu = Join-Path $Sandbox "PocketTTS-GUI-Rust-cpu.exe"
$srt = Join-Path $Sandbox "PocketTTS-GUI-Rust-srt.exe"
$srtCpu = Join-Path $Sandbox "PocketTTS-GUI-Rust-srt-cpu.exe"

# --- batch (correct check: rc 0, BATCH summary, >= 2 FILE lines) ---
$r = Run-Captured $glow "--portable-selftest-batch --device cpu"
$fileLines = @($r.Out -split "`r?`n" | Where-Object { $_.StartsWith("FILE:") })
if ($r.Code -ne 0 -or -not $r.Out.Contains("BATCH:") -or $fileLines.Count -lt 2) {
    Write-Output "FAIL selftest batch rc=$($r.Code) files=$($fileLines.Count)"; Write-Output $r.Out; exit 1
}
Write-Output "SELFTEST BATCH OK (2 files, subdirectory preserved)"
Assert-NoOrphans

# --- cancel + rerun semantics ---
$r = Run-Captured $glow "--portable-selftest-cancel --device cpu"
if ($r.Code -ne 0) { Write-Output "FAIL selftest cancel rc=$($r.Code)"; Write-Output $r.Out; exit 1 }
Write-Output "SELFTEST CANCEL OK (draft kept, nothing published, rerun completed)"
Assert-NoOrphans

# --- GUI smoke x4 + FirstRun config isolation ---
$txtConf = Join-Path $Sandbox "PocketTTS-GUI-Rust.json"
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
$srtConf = Join-Path $Sandbox "PocketTTS-GUI-Rust-srt.json"
if (-not (Test-Path -LiteralPath $srtConf)) { Write-Output "FAIL SRT config not created on FirstRun"; exit 1 }
$txtConfHashAfter = (Get-FileHash -LiteralPath $txtConf -Algorithm SHA256).Hash
if ($txtConfHashBefore -ne $txtConfHashAfter) { Write-Output "FAIL Text config modified by SRT EXE"; exit 1 }
Write-Output "CONFIG ISOLATION OK (srt.json created, Text config byte-identical)"
Assert-NoOrphans

# --- SRT EXE headless engine selftest (uses the SRT config created above) ---
$r = Run-Captured $srt "--portable-selftest --device cpu --format wav"
if ($r.Code -ne 0 -or -not $r.Out.Contains("OUTPUT:")) {
    Write-Output "FAIL srt-exe selftest rc=$($r.Code)"; Write-Output $r.Out; exit 1
}
Write-Output "SRT-EXE SELFTEST (engine diagnostic) OK"
Assert-NoOrphans

# --- TXT without SoundTouchDLL: independent copy without the DLL ---
$nodll = Join-Path $env:TEMP ("srt10_nodll_" + [guid]::NewGuid().ToString("N"))
& robocopy $Sandbox $nodll /E /XF SoundTouchDLL.dll /NFL /NDL /NJH /NJS /NP /MT:8 | Out-Null
if ($LASTEXITCODE -ge 8) { Write-Output "FAIL robocopy nodll rc=$LASTEXITCODE"; exit 1 }
if (Test-Path -LiteralPath (Join-Path $nodll "SoundTouchDLL.dll")) { Write-Output "FAIL nodll sandbox has the DLL"; exit 1 }
Write-Output "NODLL SANDBOX: $nodll"
foreach ($exe in @("PocketTTS-GUI-Rust.exe","PocketTTS-GUI-Rust-cpu.exe")) {
    $r = Run-Captured (Join-Path $nodll $exe) "--portable-check"
    if ($r.Code -ne 0 -or -not $r.Out.Contains("PORTABLE CHECK OK")) {
        Write-Output "FAIL nodll check $exe rc=$($r.Code)"; exit 1
    }
    Write-Output "NODLL CHECK OK: $exe"
}
$r = Run-Captured (Join-Path $nodll "PocketTTS-GUI-Rust.exe") "--portable-selftest --device cpu --format wav"
if ($r.Code -ne 0 -or -not $r.Out.Contains("OUTPUT:")) {
    Write-Output "FAIL nodll selftest rc=$($r.Code)"; Write-Output $r.Out; exit 1
}
Write-Output "NODLL SELFTEST OK (real CPU TXT synthesis without SoundTouchDLL)"
Assert-NoOrphans

Write-Output "SRT10 SANDBOX ACCEPTANCE (PART B2) ALL PASS"
exit 0
