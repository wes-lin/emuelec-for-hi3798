#!/usr/bin/env python3
"""Compare static mask fixture framebuffer captures from two target builds."""
import argparse
import pathlib

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('reference', type=pathlib.Path)
parser.add_argument('candidate', type=pathlib.Path)
parser.add_argument('--width', type=int, default=960)
parser.add_argument('--height', type=int, default=540)
args = parser.parse_args()
if args.width <= 0 or args.height <= 0:
    parser.error('dimensions must be positive')
size = args.width * args.height * 4
reference = args.reference.read_bytes()
candidate = args.candidate.read_bytes()
if min(len(reference), len(candidate)) < size:
    parser.error('capture is shorter than one 32-bit framebuffer image')
# HiFB can pad the end of a buffer to a page boundary. Ignore only that tail.
reference, candidate = reference[:size], candidate[:size]
colors = len({reference[i:i+4] for i in range(0, size, 4)})
if colors < 4:
    parser.error('reference is blank or does not contain the mask fixture')
different = [i for i in range(0, size, 4) if reference[i:i+4] != candidate[i:i+4]]
print(f'mask image: {len(different)} / {args.width * args.height} pixels differ ({colors} reference colors)')
for i in different[:10]:
    print(f'  ({i // 4 % args.width}, {i // 4 // args.width}): '
          f'{reference[i:i+4].hex()} != {candidate[i:i+4].hex()}')
raise SystemExit(bool(different))
