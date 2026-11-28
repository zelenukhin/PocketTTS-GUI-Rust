# SRT.9D memory probe: run real CPU SRT tests while sampling private bytes
# of all test processes under target\. ASCII-only output.
# SRT.10.1: machine-specific paths removed — repository root is resolved
# relative to this script (out\..), ONNX base comes from -OnnxBase or the
# SRT_TEST_ONNX_BASE environment variable. Measurement algorithm unchanged.
param(
    # ONNX models base (parent of ru-v2-fast/ru-v2-slow)
    [string]$OnnxBase = $env:SRT_TEST_ONNX_BASE
)
$ErrorActionPreference = "Stop"
# repository root = parent of the out\ directory holding this script
$repo = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if (-not $OnnxBase) {
    Write-Output "FAIL: pass -OnnxBase <path> or set SRT_TEST_ONNX_BASE (parent of ru-v2-fast/ru-v2-slow)"
    exit 2
}
$env:SRT_TEST_ONNX_BASE = $OnnxBase
$env:Path = "$env:USERPROFILE\.cargo\bin;" + $env:Path

$p = Start-Process -FilePath "cargo" `
    -ArgumentList "test -p pockettts-gui-rust --release --lib srt_job::tests::real_ -- --ignored --test-threads=1" `
    -WorkingDirectory $repo -NoNewWindow -PassThru `
    -RedirectStandardOutput "$env:TEMP\srt9_mem_out.txt" -RedirectStandardError "$env:TEMP\srt9_mem_err.txt"

$peak = 0L
$peakName = ""
$samples = 0
while (-not $p.HasExited) {
    $targets = Get-Process | Where-Object { $_.Path -like "$repo\target\*" }
    foreach ($t in $targets) {
        $pm = $t.PrivateMemorySize64
        if ($pm -gt $peak) { $peak = $pm; $peakName = $t.ProcessName }
    }
    $samples++
    Start-Sleep -Milliseconds 300
}
$p.WaitForExit()
$out = Get-Content "$env:TEMP\srt9_mem_out.txt" -Raw
Write-Output ("RESULT: " + (($out -split "`n" | Where-Object { $_ -match "test result" }) -join " | "))
Write-Output "SAMPLES: $samples  PEAK PRIVATE BYTES: $peak ($([math]::Round($peak/1MB,1)) MB) on '$peakName'"
if (-not $out.Contains("test result: ok. 3 passed; 0 failed")) { throw "tests failed" }
Write-Output "SRT9 MEMORY PROBE PASS"
