#!/usr/bin/env python3
"""Generate an original static AVM1 mask scene for pixel comparisons."""
import pathlib
import struct
import argparse

class Bits:
    def __init__(self): self.data = ''
    def put(self, value, size): self.data += format(value & ((1 << size) - 1), f'0{size}b')
    def finish(self):
        data = self.data + '0' * (-len(self.data) % 8)
        return int(data, 2).to_bytes(len(data) // 8, 'big') if data else b''

def width(*values): return max(1, max(abs(v).bit_length() + 1 for v in values))
def rect(x0, x1, y0, y1):
    b = Bits(); n = width(x0, x1, y0, y1); b.put(n, 5)
    for v in (x0, x1, y0, y1): b.put(v, n)
    return b.finish()
def tag(code, data=b''):
    return struct.pack('<HI', code << 6 | 63, len(data)) + data

def shape_layers(ident, layers):
    b = Bits(); fill_bits = max(1, len(layers).bit_length())
    b.put(fill_bits, 4); b.put(0, 4)
    for index, (points, color) in enumerate(layers, 1):
        b.put(0, 1); b.put(5, 5)  # move + fillStyle1
        n = width(*points[0]); b.put(n, 5)
        for v in points[0]: b.put(v, n)
        b.put(index, fill_bits)
        for (x, y), (xx, yy) in zip(points, points[1:] + points[:1]):
            dx, dy = xx - x, yy - y; n = max(2, width(dx, dy))
            b.put(1, 1); b.put(1, 1); b.put(n - 2, 4)
            if dx and dy:
                b.put(1, 1); b.put(dx, n); b.put(dy, n)
            else:
                b.put(0, 1); b.put(bool(dy), 1); b.put(dy if dy else dx, n)
    b.put(0, 6)
    all_points = [point for points, color in layers for point in points]
    bounds = rect(min(x for x,y in all_points), max(x for x,y in all_points),
                  min(y for x,y in all_points), max(y for x,y in all_points))
    fills = bytes([len(layers)]) + b''.join(bytes([0, *color]) for points,color in layers) + b'\x00'
    return tag(32, struct.pack('<H', ident) + bounds + fills + b.finish())

def shape(ident, points, color):
    return shape_layers(ident, [(points, color)])

def place(ident, depth, x, y, end=None, rotate=False):
    b = Bits()
    b.put(rotate, 1)
    if rotate:
        b.put(17, 5); b.put(46341, 17); b.put(46341, 17)
    b.put(rotate, 1)
    if rotate:
        b.put(17, 5); b.put(46341, 17); b.put(-46341, 17)
    n = width(x, y); b.put(n, 5); b.put(x, n); b.put(y, n)
    data = bytes([6 | (64 if end is not None else 0)]) + struct.pack('<HH', depth, ident) + b.finish()
    if end is not None: data += struct.pack('<H', end)
    return tag(26, data)

square = [(0,0), (1400,0), (1400,1400), (0,1400)]
wide = [(0,0), (2000,0), (2000,2000), (0,2000)]
triangle = [(0,0), (1400,0), (700,1400)]
body = rect(0, 9000, 0, 2400) + struct.pack('<HH', 40 << 8, 1)
body += tag(69, struct.pack('<I', 0)) + tag(9, bytes([20,20,20]))
body += shape(1, square, (255,255,255,255))
body += shape(2, wide, (30,160,240,192))
body += shape(3, triangle, (255,255,255,255))
concave = [(400,300),(1200,300),(1200,600),(700,600),(700,1000),(400,1000)]
overlap = [(500,500),(1600,500),(1600,800),(500,800)]
body += shape_layers(4, [(wide, (30,160,240,192)),
                         (concave, (240,80,40,170)),
                         (overlap, (50,220,80,128)),
                         ([(200,200),(1800,200),(1800,350),(200,350)], (220,180,40,160)),
                         ([(800,0),(950,0),(950,1800),(800,1800)], (120,40,200,128))])
# Intersecting rectangles, an arbitrary triangle, a rotated rectangle, and
# an empty rectangular intersection. Each must preserve the same pixels.
body += place(1,1,200,200,3) + place(1,2,600,0,3) + place(4,3,0,0)
body += place(3,5,2400,200,6) + place(2,6,2400,200)
body += place(1,8,5200,200,9,True) + place(2,9,4400,0)
body += place(1,11,7000,200,13) + place(1,12,8600,200,13) + place(2,13,7000,200)
body += tag(12, b'\x07\x00') + tag(1) + tag(0)
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('output', type=pathlib.Path)
args = parser.parse_args()
args.output.write_bytes(b'FWS\x08' + struct.pack('<I', len(body)+8) + body)
