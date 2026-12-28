import io
import sys
import tarfile
import gzip

src = sys.argv[1]
dst = sys.argv[2]

raw = open(src, "rb").read()

def unpack_inner(data, outdir):
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as tf:
        tf.extractall(outdir)

if raw[:8] == b"!<arch>\n":
    pos = 8
    while pos + 60 <= len(raw):
        hdr = raw[pos:pos + 60]
        name = hdr[:16].decode().strip().rstrip("/")
        size = int(hdr[48:58].decode().strip())
        pos += 60
        data = raw[pos:pos + size]
        pos += size + (size % 2)
        if name.startswith(("data.tar", "control.tar")):
            unpack_inner(data, f"{dst}/{name.split('.')[0]}")
            print("ar member", name, len(data))
else:
    # opkg 21.02: outer gzip -> tar with control.tar.gz + data.tar.gz
    with tarfile.open(fileobj=io.BytesIO(gzip.decompress(raw)), mode="r:") as tf:
        for m in tf.getmembers():
            if m.isfile() and ("control.tar" in m.name or "data.tar" in m.name):
                data = tf.extractfile(m).read()
                key = "control" if "control" in m.name else "data"
                unpack_inner(data, f"{dst}/{key}")
                print("gz member", m.name, len(data))
