# SRT.10 full sandbox battery (selftests CPU/CUDA, batch, cancel, GUI smoke,
# config isolation, SRT-EXE engine selftest, TXT-without-SoundTouchDLL).
# Runs against an EXISTING sandbox directory (outside %TEMP% — see SRT.10
# report: %TEMP% payload copies were externally cleaned mid-session).
param(
    [Parameter(Mandatory = $true)][string]$Sandbox
)
$ErrorActionPreference = "Stop"
if (-not (Test-Path -LiteralPath $Sandbox)) { Write-Output "FAIL sandbox not found: $Sandbox"; exit 1 }
$needed = @("PocketTTS-GUI-Rust.exe","PocketTTS-GUI-Rust-cpu.exe",
            "PocketTTS-GUI-Rust-srt.exe","PocketTTS-GUI-Rust-srt-cpu.exe",
            "SoundTouchDLL.dll","models\ru-v2-slow\flow_lm_main.onnx",
            "voice\reference.wav","ffmpeg\ffmpeg.exe",
            "onnxruntime\cpu\onnxruntime.dll")
foreach ($n in $needed) {
    if (-not (Test-Path -LiteralPath (Join-Path $Sandbox $n))) {
        Write-Output "FAIL sandbox incomplete, missing: $n"; exit 1
    }
}
Write-Output "SANDBOX OK (payload present): $Sandbox"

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

# --- TXT selftests CPU: wav/mp3/opus ---
foreach ($fmt in @("wav","mp3","opus")) {
    $r = Run-Captured $glow "--portable-selftest --device cpu --format $fmt"
    if ($r.Code -ne 0 -or -not $r.Out.Contains("OUTPUT:")) {
        Write-Output "FAIL selftest cpu $fmt rc=$($r.Code)"; Write-Output $r.Out; exit 1
    }
    Write-Output "SELFTEST CPU $fmt OK"
    Assert-NoOrphans
}
# --- software-render EXE engine parity ---
$r = Run-Captured $glowCpu "--portable-selftest --device cpu --format wav"
if ($r.Code -ne 0 -or -not $r.Out.Contains("OUTPUT:")) {
    Write-Output "FAIL selftest cpu-exe wav rc=$($r.Code)"; Write-Output $r.Out; exit 1
}
Write-Output "SELFTEST CPU wav (software-render EXE) OK"
Assert-NoOrphans
# --- CUDA: wav + opus ---
foreach ($fmt in @("wav","opus")) {
    $r = Run-Captured $glow ("--portable-selftest --device cuda --format " + $fmt)
    if ($r.Code -ne 0 -or -not $r.Out.Contains("OUTPUT:")) {
        Write-Output "FAIL selftest cuda $fmt rc=$($r.Code)"; Write-Output $r.Out; exit 1
    }
    Write-Output "SELFTEST CUDA $fmt OK"
    Assert-NoOrphans
}
# --- batch + cancel ---
$r = Run-Captured $glow "--portable-selftest-batch --device cpu"
$fileLines = @($r.Out -split "`r?`n" | Where-Object { $_.StartsWith("FILE:") })
if ($r.Code -ne 0 -or -not $r.Out.Contains("BATCH:") -or $fileLines.Count -lt 2) {
    Write-Output "FAIL selftest batch rc=$($r.Code)"; Write-Output $r.Out; exit 1
}
Write-Output "SELFTEST BATCH OK (2 files, subdirectory preserved)"
Assert-NoOrphans
$r = Run-Captured $glow "--portable-selftest-cancel --device cpu"
if ($r.Code -ne 0) { Write-Output "FAIL selftest cancel rc=$($r.Code)"; Write-Output $r.Out; exit 1 }
Write-Output "SELFTEST CANCEL OK (draft kept, nothing published, rerun completed)"
Assert-NoOrphans

# --- GUI smoke x4 + FirstRun isolation ---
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

# --- SRT EXE engine selftest: needs a voice in the SRT config ---
$cfgRaw = [System.IO.File]::ReadAllText($srtConf, [Text.Encoding]::UTF8)
$cfgRaw = $cfgRaw -replace '"voice_wav"\s*:\s*"[^"]*"', '"voice_wav": "voice/reference.wav"'
[System.IO.File]::WriteAllText($srtConf, $cfgRaw, (New-Object System.Text.UTF8Encoding($false)))
$r = Run-Captured $srt "--portable-selftest --device cpu --format wav"
if ($r.Code -ne 0 -or -not $r.Out.Contains("OUTPUT:")) {
    Write-Output "FAIL srt-exe selftest rc=$($r.Code)"; Write-Output $r.Out; exit 1
}
Write-Output "SRT-EXE SELFTEST (engine diagnostic) OK"
Assert-NoOrphans

# --- TXT without SoundTouchDLL ---
$nodll = "C:\SRT10_nodll_" + [guid]::NewGuid().ToString("N").Substring(0,10)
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

# --- final sandbox payload integrity guard (detect the TEMP-style cleanup) ---
$still = (Get-ChildItem -LiteralPath $Sandbox -Recurse -File).Count
Write-Output "SANDBOX FILES AT END: $still"
if ($still -lt 68) { Write-Output "FAIL sandbox lost files during the battery"; exit 1 }

Write-Output "SRT10 FULL SANDBOX BATTERY ALL PASS"
exit 0
