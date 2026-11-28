# SRT.10 acceptance part A: read-only diagnostics from the FINAL kit directory.
# --help and --portable-check for all four EXEs, CWD=C:\, project env vars
# stripped from the child environment. ASCII-only output (PS 5.1).
param(
    [string]$Kit = ""
)
$ErrorActionPreference = "Stop"
if (-not $Kit) { Write-Output "usage: -Kit <portable kit directory>"; exit 2 }
if (-not (Test-Path -LiteralPath $Kit)) { Write-Output "FAIL kit not found: $Kit"; exit 1 }

function Run-Captured {
    param([string]$exe, [string]$argLine)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.Arguments = $argLine
    $psi.WorkingDirectory = "C:\"
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
    # isolate the child from any project-specific environment
    foreach ($v in @("ORT_DYLIB_PATH","SRT_TEST_ONNX_BASE","SHTORM_GUI_TEST_DEVICE",
                     "SHTORM_G62_FAKE","SHTORM_CUDA_IO_BINDING","SHTORM_GUI_BATCH_POOL",
                     "SHTORM_GUI_G66_FILE_POOL")) {
        $psi.EnvironmentVariables.Remove($v)
    }
    $p = [System.Diagnostics.Process]::Start($psi)
    $outTask = $p.StandardOutput.ReadToEndAsync()
    $errTask = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit(120000)) { Stop-Process -Id $p.Id -Force; throw "no exit in 120 s: $exe" }
    $null = $p.WaitForExit()
    [pscustomobject]@{ Code = $p.ExitCode; Out = $outTask.Result; Err = $errTask.Result }
}

$exes = @("PocketTTS-GUI-Rust.exe","PocketTTS-GUI-Rust-cpu.exe",
          "PocketTTS-GUI-Rust-srt.exe","PocketTTS-GUI-Rust-srt-cpu.exe")

# 1) --help: exit 0, usage text, no window
foreach ($e in $exes) {
    $r = Run-Captured (Join-Path $Kit $e) "--help"
    if ($r.Code -ne 0 -or -not $r.Out.Contains("--portable-check")) {
        Write-Output "FAIL help $e (rc=$($r.Code))"; exit 1
    }
    Write-Output "HELP OK: $e"
}

# 2) --portable-check: all paths must be inside the kit
foreach ($e in $exes) {
    $r = Run-Captured (Join-Path $Kit $e) "--portable-check"
    if ($r.Code -ne 0 -or -not $r.Out.Contains("PORTABLE CHECK OK")) {
        Write-Output "FAIL check $e (rc=$($r.Code))"; Write-Output $r.Out; exit 1
    }
    $outside = @($r.Out -split "`r?`n" | Where-Object { $_ -match '^(MODEL|ORT DLL|FFMPEG|SETTINGS): (.+)$' } |
        ForEach-Object { $Matches[2] } | Where-Object { -not $_.StartsWith($Kit, [StringComparison]::OrdinalIgnoreCase) })
    if ($outside.Count -gt 0) {
        Write-Output "FAIL check $e resolves outside kit:"; $outside | ForEach-Object { Write-Output "  $_" }; exit 1
    }
    foreach ($line in ($r.Out -split "`r?`n")) {
        if ($line -match '^(EXE|SETTINGS|MODEL|ORT DLL|FFMPEG|DEVICE)') { Write-Output "CHECK[$e]: $line" }
    }
    Write-Output "PORTABLE-CHECK OK: $e (all paths inside kit)"
}

# 3) the kit must still contain no user configs created by these checks
foreach ($cfg in @("PocketTTS-GUI-Rust-srt.json")) {
    if (Test-Path -LiteralPath (Join-Path $Kit $cfg)) {
        Write-Output "FAIL unexpected config created: $cfg"; exit 1
    }
}

Write-Output "SRT10 EXE DIAGNOSTICS ALL PASS"
exit 0
