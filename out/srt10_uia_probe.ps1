# UIA probe: launch the SRT EXE with the acceptance config and dump all
# automation elements (name/control/enabled) to see why the start button
# is disabled. ASCII-safe except the UTF-8 BOM.
param(
    [Parameter(Mandatory = $true)][string]$Sandbox,
    [string]$SrtFile = "",
    [int]$WaitSec = 12
)
$ErrorActionPreference = "Stop"
foreach ($v in @("ORT_DYLIB_PATH","SRT_TEST_ONNX_BASE","SHTORM_GUI_TEST_DEVICE",
                 "SHTORM_G62_FAKE","SHTORM_CUDA_IO_BINDING","SHTORM_GUI_BATCH_POOL",
                 "SHTORM_GUI_G66_FILE_POOL")) {
    Remove-Item -Path ("Env:" + $v) -ErrorAction SilentlyContinue
}
if (-not $SrtFile) { $SrtFile = Join-Path $env:TEMP "srt10_probe_accept.srt" }
if (-not (Test-Path -LiteralPath $SrtFile)) {
    [System.IO.File]::WriteAllText($SrtFile, "1`r`n00:00:00,000 --> 00:00:05,000`r`nТестовая реплика для пробы.`r`n", (New-Object System.Text.UTF8Encoding($false)))
}
$outDir = Join-Path $env:TEMP ("srt10_probe_out_" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $outDir | Out-Null

$cfg = [ordered]@{
    text_file = $SrtFile
    batch = $false
    voice_wav = "voice/reference.wav"
    model = "Slow"
    model_dir = ""
    onnx_base = "models"
    device = "Cpu"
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
    out_dir = $outDir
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
$cfgPath = Join-Path $Sandbox "PocketTTS-GUI-Rust-srt.json"
[System.IO.File]::WriteAllText($cfgPath, ($cfg | ConvertTo-Json -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
Write-Output "OUTDIR: $outDir"

Add-Type -AssemblyName UIAutomationClient
$exe = Join-Path $Sandbox "PocketTTS-GUI-Rust-srt.exe"
$p = Start-Process -FilePath $exe -WorkingDirectory "C:\" -PassThru
$root = [System.Windows.Automation.AutomationElement]::RootElement
$win = $null
for ($i = 0; $i -lt 40 -and -not $win; $i++) {
    Start-Sleep -Milliseconds 500
    $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ProcessIdProperty, $p.Id)
    $win = $root.FindFirst([System.Windows.Automation.TreeScope]::Children, $cond)
}
if (-not $win) { Stop-Process -Id $p.Id -Force; Write-Output "FAIL no window"; exit 1 }
Start-Sleep -Seconds $WaitSec

$all = $win.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
Write-Output ("ELEMENTS: " + $all.Count)
foreach ($el in $all) {
    $name = $el.Current.Name
    $type = $el.Current.ControlType.ProgrammaticName
    $en = $el.Current.IsEnabled
    if ($name) { Write-Output ("[" + $type + "] enabled=" + $en + " | " + ($name -replace "`r|`n", " / ")) }
}
Stop-Process -Id $p.Id -Force
Write-Output "PROBE DONE"
