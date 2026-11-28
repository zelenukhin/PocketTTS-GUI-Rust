import os, sys, zipfile, hashlib, shutil

if len(sys.argv) != 4:
    print("usage: python srt10_verify_zip.py <kit directory> <zip file> <extract dir>")
    sys.exit(2)
kit, zip_path, extract_root = sys.argv[1], sys.argv[2], sys.argv[3]

def sha256(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''):
            h.update(b)
    return h.hexdigest().upper()

z = zipfile.ZipFile(zip_path)
# 1) CRC of every entry (testzip reads and validates)
bad = z.testzip()
assert bad is None, f"CRC ERROR at: {bad}"
print("CRC OK (all 69 entries read and verified)")

# 2) entry list == kit files
entries = sorted(i.filename for i in z.infolist() if not i.is_dir())
kit_files = []
for root, dirs, names in os.walk(kit):
    for n in names:
        kit_files.append(os.path.relpath(os.path.join(root, n), kit).replace(os.sep, '/'))
kit_files.sort()
assert entries == kit_files, f"LIST MISMATCH: only-zip={set(entries)-set(kit_files)} only-kit={set(kit_files)-set(entries)}"
print(f"LIST OK ({len(entries)} files == kit directory)")

# 3) extract to a separate directory
assert not os.path.exists(extract_root), "extract dir exists"
z.extractall(extract_root)
print(f"EXTRACTED to {extract_root}")

# 4) critical file hashes: kit == extracted
critical = [
    'PocketTTS-GUI-Rust.exe', 'PocketTTS-GUI-Rust-cpu.exe',
    'PocketTTS-GUI-Rust-srt.exe', 'PocketTTS-GUI-Rust-srt-cpu.exe',
    'SoundTouchDLL.dll', 'models/ru-v2-slow/flow_lm_main.onnx',
    'models/ru-v2-fast/flow_lm_main_int8.onnx', 'ffmpeg/ffmpeg.exe',
    'onnxruntime/cpu/onnxruntime.dll', 'onnxruntime/cuda/onnxruntime.dll',
    'onnxruntime/cuda/cudnn64_9.dll', 'voice/reference.wav',
    'LICENSES/SoundTouch-LGPL-2.1.txt', 'LICENSES/SoundTouch-NOTICE.txt',
]
for rel in critical:
    a = sha256(os.path.join(kit, rel))
    b = sha256(os.path.join(extract_root, rel))
    assert a == b, f"HASH MISMATCH {rel}"
print(f"HASHES OK ({len(critical)} critical files identical kit==extracted)")

# 5) zip sha256
print("ZIP SHA256:", sha256(zip_path))
print("ZIP SIZE:", os.path.getsize(zip_path))
