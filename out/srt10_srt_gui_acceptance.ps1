# SRT.10 real SRT acceptance through the kit GUI (UIA, AccessKit):
# launches the kit's glow SRT EXE, presses the "start synthesis" button,
# waits for the published result, verifies the timing log (SoundTouch
# tempo > 1, honest lateness, voiced/skipped cues) and the output format.
# param Device: cpu|cuda, Format: wav|mp3|opus, Mode: single|batch
param(
    [Parameter(Mandatory = $true)][string]$Sandbox,
    [string]$Device = "cpu",
    [string]$Format = "wav",
    [string]$Mode = "single",
    [int]$TimeoutSec = 900,
    [string]$WorkRoot = "C:\SRT10_gui_work"
)
$ErrorActionPreference = "Stop"

# payload guard: refuse to run if the sandbox lost its files (see SRT.10
# report: %TEMP% copies were externally cleaned mid-session)
foreach ($n in @("PocketTTS-GUI-Rust-srt.exe","SoundTouchDLL.dll",
                 "models\ru-v2-slow\flow_lm_main.onnx","voice\reference.wav",
                 "ffmpeg\ffmpeg.exe","onnxruntime\cpu\onnxruntime.dll")) {
    if (-not (Test-Path -LiteralPath (Join-Path $Sandbox $n))) {
        Write-Output "FAIL sandbox incomplete: $n"; exit 1
    }
}

# isolate GUI child from project env vars
foreach ($v in @("ORT_DYLIB_PATH","SRT_TEST_ONNX_BASE","SHTORM_GUI_TEST_DEVICE",
                 "SHTORM_G62_FAKE","SHTORM_CUDA_IO_BINDING","SHTORM_GUI_BATCH_POOL",
                 "SHTORM_GUI_G66_FILE_POOL")) {
    Remove-Item -Path ("Env:" + $v) -ErrorAction SilentlyContinue
}

$work = Join-Path $WorkRoot ("run_" + [guid]::NewGuid().ToString("N").Substring(0,10))
$inDir = Join-Path $work "in"
$outDir = Join-Path $work "out"
New-Item -ItemType Directory -Path $inDir | Out-Null
New-Item -ItemType Directory -Path $outDir | Out-Null
Write-Output "WORK: $work"

# --- test material -------------------------------------------------------
# cue 1: short, fits its window
# cue 2: long multi-chunk text, big window
# cue 3: overlong text vs a ~7.8 s window -> SoundTouch acceleration
# cue 4: short text with a large margin
# cue 5: impossible cue (long text, ~1.1 s window, no borrow) -> tempo capped
#        at the GUI maximum, speech NOT cut, honest lateness in the log
# cue 6: empty after markup cleaning -> skipped from voicing
$short = "Короткая реплика, которая точно уложится в своё окно."
$longTxt = ("Длинная реплика для проверки многочанкового синтеза: " +
    "движок разбивает её на несколько чанков, собирает подряд с внутренними паузами, " +
    "обрезает края и укладывает в большое окно таймкода. ") * 6
$overlong = ("Ускоряемая реплика: текст заметно длиннее окна, конвейер обязан " +
    "применить ускорение SoundTouch без изменения высоты голоса, чтобы речь " +
    "уложилась к следующей реплике. ") * 7
$margin = "Реплика с запасом времени до следующей."
$impossible = ("Невозможная реплика, которую не спасти даже максимальным ускорением: " +
    "слова не обрезаются, реплика честно опаздывает, и это фиксируется в журнале. ") * 5

$srtContent = @"
1
00:00:00,000 --> 00:00:06,000
$short

2
00:00:06,500 --> 00:00:35,000
$longTxt

3
00:00:35,200 --> 00:00:43,000
$overlong

4
00:00:43,100 --> 00:01:05,000
$margin

5
00:01:05,100 --> 00:01:06,200
$impossible

6
00:01:06,200 --> 00:01:12,000
<i></i>

"@
$singleSrt = Join-Path $inDir "accept.srt"
[System.IO.File]::WriteAllText($singleSrt, $srtContent, (New-Object System.Text.UTF8Encoding($false)))

# batch material: nested dirs, an ignored note.txt
$batchDir = Join-Path $inDir "batch"
New-Item -ItemType Directory -Path (Join-Path $batchDir "sub2") | Out-Null
[System.IO.File]::WriteAllText((Join-Path $batchDir "one.srt"), $srtContent, (New-Object System.Text.UTF8Encoding($false)))
[System.IO.File]::WriteAllText((Join-Path $batchDir "sub2\two.srt"), $srtContent, (New-Object System.Text.UTF8Encoding($false)))
[System.IO.File]::WriteAllText((Join-Path $batchDir "note.txt"), "not a subtitle file", (New-Object System.Text.UTF8Encoding($false)))

# --- config ---------------------------------------------------------------
$cfg = [ordered]@{
    text_file = ""
    batch = ($Mode -eq "batch")
    voice_wav = "voice/reference.wav"
    model = "Slow"
    model_dir = ""
    onnx_base = "models"
    device = "Cuda"
    device_id = 0
    ort_cpu_dll = "onnxruntime/cpu/onnxruntime.dll"
    ort_gpu_dll = "onnxruntime/cuda/onnxruntime.dll"
    threads = 4
    temperature = 0.3
    decode_steps = 1
    eos_threshold = -4.0
    eos_tail_short = 5
    eos_tail_long = 3
    seed = 42
    brightness_db = 8.0
    denoise = $false
    anti_repeat = $true
    pause_scale = 1.0
    paragraph_pause_s = 0.9
    max_tokens = 40
    workers = $null
    format = "Wav"
    mp3_preset = "-V2 (Высокое)"
    opus_preset = "opus 64k"
    out_dir = ""
    chunk_log = $true
    ffmpeg_path = "ffmpeg/ffmpeg.exe"
    source_open = $true
    model_open = $true
    gen_open = $true
    pauses_open = $true
    out_open = $true
    srt_max_tempo = 2.0
    srt_min_pause_ms = 100
    srt_internal_pause_ms = 500
    srt_comma_pause_ms = 100
}
if ($Device -eq "cuda") { $cfg.device = "Cuda" } else { $cfg.device = "Cpu" }
$cfg.format = switch ($Format) { "mp3" { "Mp3" } "opus" { "Opus" } default { "Wav" } }
if ($Mode -eq "batch") { $cfg.text_file = $batchDir } else { $cfg.text_file = $singleSrt }
$cfg.out_dir = $outDir
$cfgPath = Join-Path $Sandbox "PocketTTS-GUI-Rust-srt.json"
[System.IO.File]::WriteAllText($cfgPath, ($cfg | ConvertTo-Json -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
Write-Output "CONFIG: device=$($cfg.device) format=$($cfg.format) mode=$Mode"

# --- launch + UIA ----------------------------------------------------------
Add-Type -AssemblyName UIAutomationClient
$exe = Join-Path $Sandbox "PocketTTS-GUI-Rust-srt.exe"
$p = Start-Process -FilePath $exe -WorkingDirectory "C:\" -PassThru

$root = [System.Windows.Automation.AutomationElement]::RootElement
$win = $null
for ($i = 0; $i -lt 60 -and -not $win; $i++) {
    Start-Sleep -Milliseconds 500
    if ($p.HasExited) { Write-Output "FAIL EXE exited before window ($($p.ExitCode))"; exit 1 }
    $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $p.Id)
    $win = $root.FindFirst([System.Windows.Automation.TreeScope]::Children, $cond)
}
if (-not $win) { Stop-Process -Id $p.Id -Force; Write-Output "FAIL window not found"; exit 1 }
Write-Output ("WINDOW: " + $win.Current.Name)

$btn = $null
for ($i = 0; $i -lt 60 -and -not $btn; $i++) {
    Start-Sleep -Milliseconds 500
    $btnCond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, "Запустить синтез")
    $btn = $win.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $btnCond)
}
if (-not $btn) { Stop-Process -Id $p.Id -Force; Write-Output "FAIL start button not found"; exit 1 }
$enabled = $false
for ($i = 0; $i -lt 60; $i++) {
    if ($btn.Current.IsEnabled) { $enabled = $true; break }
    Start-Sleep -Milliseconds 500
    $btnCond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::NameProperty, "Запустить синтез")
    $btn = $win.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $btnCond)
    if (-not $btn) { Stop-Process -Id $p.Id -Force; Write-Output "FAIL start button disappeared"; exit 1 }
}
if (-not $enabled) {
    $texts = $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
    foreach ($el in $texts) {
        $n = $el.Current.Name
        if ($n) { Write-Output ("UI: " + ($n -replace "`r|`n", " / ")) }
    }
    Stop-Process -Id $p.Id -Force
    Write-Output "FAIL start button stayed disabled for 30 s (see UI dump above)"; exit 1
}
$invoke = $btn.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern)
$invoke.Invoke()
Write-Output "STARTED via UIA"

# CUDA evidence: process must show up in nvidia-smi compute apps
$cudaSeen = $false
if ($Device -eq "cuda") {
    for ($i = 0; $i -lt 120; $i++) {
        Start-Sleep -Milliseconds 1000
        $apps = & nvidia-smi --query-compute-apps=pid --format=csv,noheader 2>$null
        if ($apps -contains "$($p.Id)") { $cudaSeen = $true; break }
    }
}

# --- wait for the published result ----------------------------------------
$ext = switch ($Format) { "mp3" { "mp3" } "opus" { "opus" } default { "wav" } }
$deadline = (Get-Date).AddSeconds($TimeoutSec)
$done = $false
while ((Get-Date) -lt $deadline) {
    if ($p.HasExited) { Write-Output "FAIL EXE exited during job ($($p.ExitCode))"; exit 1 }
    Start-Sleep -Milliseconds 1500
    if ($Mode -eq "batch") {
        $want = @(
            (Join-Path $outDir "one.$ext"),
            (Join-Path $outDir "sub2\two.$ext")
        )
        $missing = @($want | Where-Object { -not (Test-Path -LiteralPath $_) })
        $partials = @(Get-ChildItem -LiteralPath $outDir -Filter "*.partial*" -Recurse -File -ErrorAction SilentlyContinue)
        if ($missing.Count -eq 0 -and $partials.Count -eq 0) { $done = $true; break }
    } else {
        $outFile = Join-Path $outDir ("accept." + $ext)
        if (Test-Path -LiteralPath $outFile) {
            $partials = @(Get-ChildItem -LiteralPath $outDir -Filter "*.partial*" -File -ErrorAction SilentlyContinue)
            if ($partials.Count -eq 0) { $done = $true; break }
        }
    }
}
if (-not $done) {
    Stop-Process -Id $p.Id -Force
    Write-Output "FAIL result not published in $TimeoutSec s"; exit 1
}
Write-Output "PUBLISHED"
if ($Device -eq "cuda" -and -not $cudaSeen) {
    Stop-Process -Id $p.Id -Force
    Write-Output "FAIL CUDA: process never appeared in nvidia-smi compute apps"; exit 1
}
if ($Device -eq "cuda") { Write-Output "CUDA EP: process seen in nvidia-smi compute apps" }

# close the window normally (autosave path), require exit 0
Start-Sleep -Seconds 2
$null = $p.CloseMainWindow()
if (-not $p.WaitForExit(60000)) { Stop-Process -Id $p.Id -Force; Write-Output "FAIL close timeout"; exit 1 }
if ($p.ExitCode -ne 0) { Write-Output "FAIL exit code $($p.ExitCode)"; exit 1 }
Write-Output "CLOSED exit 0"

# --- verification -----------------------------------------------------------
$ff = Get-Process ffmpeg -ErrorAction SilentlyContinue
if ($ff) { Write-Output "FAIL orphan ffmpeg"; exit 1 }

if ($Mode -eq "batch") {
    $wavLeak = @(Get-ChildItem -LiteralPath $outDir -Filter "*.wav" -Recurse -File -ErrorAction SilentlyContinue)
    if ($Format -ne "wav" -and $wavLeak.Count -gt 0) { Write-Output "FAIL batch leaked wav files"; exit 1 }
    $noteOut = @(Get-ChildItem -LiteralPath $outDir -Recurse -File | Where-Object { $_.Name -like "note*" })
    if ($noteOut.Count -gt 0) { Write-Output "FAIL note.txt was voiced"; exit 1 }
    $logs = @(Get-ChildItem -LiteralPath $outDir -Filter "*_log.txt" -Recurse -File)
    Write-Output "BATCH OK: 2 srt voiced (subdir preserved), note.txt ignored, logs=$($logs.Count)"
    foreach ($l in $logs) { Write-Output ("LOG: " + $l.FullName) }
    Write-Output "SRT10 SRT GUI ACCEPTANCE (BATCH) PASS"
    exit 0
}

$outFile = Join-Path $outDir ("accept." + $ext)
$logFile = Join-Path $outDir "accept_log.txt"
if (-not (Test-Path -LiteralPath $logFile)) { Write-Output "FAIL timing log missing"; exit 1 }
$log = [System.IO.File]::ReadAllText($logFile, [Text.Encoding]::UTF8)
Write-Output "--- timing log ---"
Write-Output $log
Write-Output "--- end log ---"

# voiced counts: 5 of 6 (cue 6 empty -> skipped)
if ($log -notmatch "Озвучено реплик: 5 из 6") { Write-Output "FAIL voiced count"; exit 1 }

# SoundTouch acceleration really applied for at least one cue
$tempoMatches = [regex]::Matches($log, "ускорение ×([0-9]+[.,][0-9]{2})")
$tempos = @($tempoMatches | ForEach-Object { [double]($_.Groups[1].Value -replace ",", ".") })
if ($tempos.Count -eq 0) { Write-Output "FAIL no tempo applied"; exit 1 }
$maxApplied = ($tempos | Measure-Object -Maximum).Maximum
if ($maxApplied -le 1.0) { Write-Output "FAIL max tempo $maxApplied <= 1.0"; exit 1 }
if ($maxApplied -gt 2.0 + 0.001) { Write-Output "FAIL tempo $maxApplied exceeds GUI cap 2.0"; exit 1 }
Write-Output "SOUNDTOUCH: applied tempos = [$($tempos -join ', ')] (cap x2.0)"

# cue 3 must be compressed: final < synthesis in its log row
if ($log -notmatch "\[3\][^\r\n]*синтез ([0-9]+) мс -> финал ([0-9]+) мс") { Write-Output "FAIL cue3 row"; exit 1 }
if ([double]$Matches[2] -ge [double]$Matches[1]) { Write-Output "FAIL cue3 not compressed ($($Matches[1]) -> $($Matches[2]))"; exit 1 }
Write-Output "CUE3 COMPRESSED: $($Matches[1]) ms -> $($Matches[2]) ms"

# cue 5: honest lateness (impossible cue), speech not cut silently
# (the detail lives on the second line of the cue-5 block)
if ($log -notmatch "(?s)\[5\][^\r\n]*\r?\n\s*->.*опоздание \d+ мс") {
    Write-Output "FAIL cue5 has no lateness record"; exit 1
}
Write-Output "CUE5 HONEST LATENESS: present (speech not cut at the tempo cap)"

# log must match the actual PCM timeline: simulate the planner
# (silence to start when ahead >20 ms, then the FINAL sample counts)
$rows = [regex]::Matches($log, "\[(\d+)\] (\d+)[-–](\d+) мс \| синтез (\d+) мс -> финал (\d+) мс")
if ($rows.Count -lt 5) { Write-Output "FAIL cannot parse timing rows"; exit 1 }
$track = [double]0
foreach ($r in $rows) {
    $startMs = [double]$r.Groups[2].Value
    $finalMs = [double]$r.Groups[5].Value
    if ($startMs - $track -gt 20) { $track = $startMs }
    $track += $finalMs
}
Write-Output ("EXPECTED PCM END FROM LOG: {0:N0} ms" -f $track)

# no temporary WAVs for mp3/opus (streaming sink, by construction)
if ($Format -ne "wav") {
    $wavLeak = @(Get-ChildItem -LiteralPath $outDir -Filter "*.wav" -File)
    if ($wavLeak.Count -gt 0) { Write-Output "FAIL temporary wav leaked"; exit 1 }
    Write-Output "NO INTERMEDIATE WAV (streaming $Format sink)"
}

# probe duration with the KIT ffmpeg (the kit has no ffprobe; ffmpeg -i
# prints "Duration: HH:MM:SS.ms" on stderr and exits non-zero without an
# output specification — the text is all we need)
$ffexe = Join-Path $Sandbox "ffmpeg\ffmpeg.exe"
# cmd wrapper: PS 5.1 turns native stderr into a terminating error record
# under ErrorActionPreference=Stop; cmd merges the streams as plain text
$probe = & cmd.exe /c ('"' + $ffexe + '" -i "' + $outFile + '" 2>&1')
$probeText = ($probe | Out-String)
if (-not ($probeText -match "Duration:\s*(\d+):(\d+):(\d+)\.(\d+)")) { Write-Output "FAIL probe duration"; Write-Output $probeText; exit 1 }
$durMs = ([double]$Matches[1] * 3600 + [double]$Matches[2] * 60 + [double]$Matches[3]) * 1000 + [double]$Matches[4].PadRight(3, "0").Substring(0, 3)
if ($Format -eq "wav" -and $probeText -notmatch "Stream #.*: Audio: pcm_s16le") { Write-Output "FAIL wav stream"; Write-Output $probeText; exit 1 }
if ($Format -eq "mp3" -and $probeText -notmatch "Stream #.*: Audio: mp3") { Write-Output "FAIL mp3 stream"; Write-Output $probeText; exit 1 }
if ($Format -eq "opus" -and $probeText -notmatch "Stream #.*: Audio: opus") { Write-Output "FAIL opus stream"; Write-Output $probeText; exit 1 }
if ([math]::Abs($durMs - $track) -gt 2000) {
    Write-Output "FAIL duration $durMs ms vs log-implied $track ms (tolerance 2000)"; exit 1
}
Write-Output ("DURATION MATCHES LOG: {0:N1} s vs expected {1:N1} s (codec padding included)" -f ($durMs/1000.0), ($track/1000.0))
Write-Output "SRT10 SRT GUI ACCEPTANCE ($Device/$Format/$Mode) PASS"
exit 0
