import os, sys, time, zipfile

if len(sys.argv) != 3:
    print("usage: python srt10_make_zip.py <kit directory> <zip file to create>")
    sys.exit(2)
kit, zip_path = sys.argv[1], sys.argv[2]
assert not os.path.exists(zip_path), "zip already exists"

files = []
for root, dirs, names in os.walk(kit):
    for n in names:
        p = os.path.join(root, n)
        rel = os.path.relpath(p, kit).replace(os.sep, '/')
        files.append((p, rel))
files.sort(key=lambda x: x[1])

t0 = time.time()
with zipfile.ZipFile(zip_path, 'w', zipfile.ZIP_DEFLATED, compresslevel=6) as z:
    for p, rel in files:
        z.write(p, rel)

size = os.path.getsize(zip_path)
print(f"ZIP OK: {len(files)} entries, {size/1024/1024:.1f} MiB, {time.time()-t0:.0f}s")
