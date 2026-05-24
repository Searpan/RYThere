import os
import zlib
import struct

os.makedirs('assets', exist_ok=True)

def png_bytes(width, height, pixels):
    def chunk(chunk_type, data):
        return struct.pack('>I', len(data)) + chunk_type + data + struct.pack('>I', zlib.crc32(chunk_type + data) & 0xffffffff)

    png = b'\x89PNG\r\n\x1a\n'
    ihdr = struct.pack('>IIBBBBB', width, height, 8, 6, 0, 0, 0)
    png += chunk(b'IHDR', ihdr)
    raw = b''
    for y in range(height):
        raw += b'\x00' + pixels[y]
    png += chunk(b'IDAT', zlib.compress(raw, 9))
    png += chunk(b'IEND', b'')
    return png

# app_image
w, h = 128, 128
pixels = []
for y in range(h):
    row = bytearray()
    for x in range(w):
        cx, cy = w/2, h/2
        dx = x - cx
        dy = y - cy
        if dx*dx + dy*dy < (w*0.35)**2:
            row.extend((255, 140, 0, 255))
        else:
            row.extend((15, 70, 130, 255))
    pixels.append(bytes(row))
with open('assets/app_image.png', 'wb') as f:
    f.write(png_bytes(w, h, pixels))

# offline_tile
w, h = 256, 256
pixels = []
for y in range(h):
    row = bytearray()
    for x in range(w):
        if ((x // 32) + (y // 32)) % 2 == 0:
            row.extend((200, 200, 200, 255))
        else:
            row.extend((180, 180, 180, 255))
    pixels.append(bytes(row))
for y in range(96, 120):
    row = bytearray(pixels[y])
    for x in range(32, w-32):
        row[4*x:4*x+4] = bytes((80, 80, 80, 255))
    pixels[y] = bytes(row)
for y in range(120, 144):
    row = bytearray(pixels[y])
    for x in range(32, w-32):
        row[4*x:4*x+4] = bytes((100, 100, 100, 255))
    pixels[y] = bytes(row)
for y in range(128, 136):
    row = bytearray(pixels[y])
    for x in range(80, w-80):
        row[4*x:4*x+4] = bytes((240, 240, 240, 255))
    pixels[y] = bytes(row)
with open('assets/offline_tile.png', 'wb') as f:
    f.write(png_bytes(w, h, pixels))

# generate Android mipmap launcher icons
res_base = 'android/app/src/main/res'
sizes = {
    'mipmap-mdpi': 48,
    'mipmap-hdpi': 72,
    'mipmap-xhdpi': 96,
    'mipmap-xxhdpi': 144,
    'mipmap-xxxhdpi': 192,
}
for folder, size in sizes.items():
    path = os.path.join(res_base, folder)
    os.makedirs(path, exist_ok=True)
    w = h = size
    pixels = []
    for y in range(h):
        row = bytearray()
        for x in range(w):
            cx, cy = w/2, h/2
            dx = x - cx
            dy = y - cy
            # circular orange icon on blue background
            if dx*dx + dy*dy < (w*0.35)**2:
                row.extend((255, 140, 0, 255))
            else:
                row.extend((18, 85, 150, 255))
        pixels.append(bytes(row))
    out = os.path.join(path, 'ic_launcher.png')
    with open(out, 'wb') as f:
        f.write(png_bytes(w, h, pixels))

print('Generated assets and launcher icons.')
