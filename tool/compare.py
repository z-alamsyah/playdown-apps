#!/usr/bin/env python3
"""Compare a golden PNG with its design reference.

    python3 tool/compare.py <golden.png> <reference.png> [--out DIR] [--tol N]
                            [--top N] [--no-align] [--summary] [--json]

Writes <out>/<golden-name>-side.png = golden | reference | diff heatmap, and
prints:
  * similarity scores = % of pixels whose max channel difference is <= tol
      full    whole image
      screen  inside the device bezel (phone 8px, tablet 10px)
      app     screen minus the status bar (30px) and phone gesture bar (18px)
    (frame-less images, e.g. T0, only get "full")
  * the largest differing regions as x,y,w,h boxes in golden coordinates.

The references were captured from a browser and are sometimes 1px taller or
offset by 1px; the tool searches a small shift (+-3px) that best aligns the
two before scoring (disable with --no-align). Rows that exist in only one
image are ignored.

Requires python3 with Pillow + numpy.
"""
import argparse
import json
import os
import sys
from collections import deque

import numpy as np
from PIL import Image, ImageDraw

PHONE = (360, 760)
TABLET = (1180, 720)


def load(path):
    return np.asarray(Image.open(path).convert('RGB')).astype(np.int16)


def overlap(g, r, dx, dy):
    """Slices of g and r for the shift where r[y+dy, x+dx] ~ g[y, x]."""
    gh, gw = g.shape[:2]
    rh, rw = r.shape[:2]
    gy0 = max(0, -dy)
    gx0 = max(0, -dx)
    gy1 = min(gh, rh - dy)
    gx1 = min(gw, rw - dx)
    if gy1 <= gy0 or gx1 <= gx0:
        return None
    return (slice(gy0, gy1), slice(gx0, gx1)), (slice(gy0 + dy, gy1 + dy), slice(gx0 + dx, gx1 + dx))


def best_shift(g, r, tol, radius=3):
    best = (-1.0, 0, 0)
    zero = 0.0
    # Score on a downsampled grey version for speed.
    for dy in range(-radius, radius + 1):
        for dx in range(-radius, radius + 1):
            sl = overlap(g, r, dx, dy)
            if sl is None:
                continue
            (gy, gx), (ry, rx) = sl
            a = g[gy, gx].mean(axis=2)[::2, ::2]
            b = r[ry, rx].mean(axis=2)[::2, ::2]
            score = float((np.abs(a - b) <= tol).mean())
            if dx == 0 and dy == 0:
                zero = score
            if score > best[0]:
                best = (score, dx, dy)
    # Prefer no shift unless a shift is clearly better: in references where
    # only the bezel edge moved by a row, the screen content is not shifted.
    if best[0] - zero < 0.005:
        return 0, 0
    return best[1], best[2]


def frame_kind(size):
    if size == PHONE:
        return 'phone'
    if size == TABLET:
        return 'tablet'
    return None


def regions(mask, cell=8, top=8):
    """Connected groups of cells that contain mismatches -> bounding boxes."""
    h, w = mask.shape
    ch, cw = (h + cell - 1) // cell, (w + cell - 1) // cell
    pad = np.zeros((ch * cell, cw * cell), bool)
    pad[:h, :w] = mask
    counts = pad.reshape(ch, cell, cw, cell).sum(axis=(1, 3))
    hot = counts >= 2
    seen = np.zeros_like(hot)
    out = []
    for cy in range(ch):
        for cx in range(cw):
            if not hot[cy, cx] or seen[cy, cx]:
                continue
            q = deque([(cy, cx)])
            seen[cy, cx] = True
            y0 = y1 = cy
            x0 = x1 = cx
            n = 0
            while q:
                y, x = q.popleft()
                n += int(counts[y, x])
                y0, y1, x0, x1 = min(y0, y), max(y1, y), min(x0, x), max(x1, x)
                for ny in (y - 1, y, y + 1):
                    for nx in (x - 1, x, x + 1):
                        if 0 <= ny < ch and 0 <= nx < cw and hot[ny, nx] and not seen[ny, nx]:
                            seen[ny, nx] = True
                            q.append((ny, nx))
            bx, by = x0 * cell, y0 * cell
            bw = min(w, (x1 + 1) * cell) - bx
            bh = min(h, (y1 + 1) * cell) - by
            out.append({'x': bx, 'y': by, 'w': bw, 'h': bh, 'pixels': n})
    out.sort(key=lambda r: -r['pixels'])
    return out[:top]


def heatmap(diff, base):
    """Dimmed grey golden with differences in red (small) to yellow (large)."""
    grey = base.mean(axis=2, keepdims=True).repeat(3, axis=2) * 0.35
    d = np.clip(diff / 128.0, 0, 1)
    color = np.stack([np.full_like(d, 255), 255 * d, np.zeros_like(d)], axis=2)
    a = np.clip(diff / 24.0, 0, 1)[..., None]
    return (grey * (1 - a) + color * a).astype(np.uint8)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('golden')
    ap.add_argument('reference')
    ap.add_argument('--out', default='build/compare', help='output dir (default build/compare)')
    ap.add_argument('--tol', type=int, default=16, help='max per-channel difference counted as equal (default 16)')
    ap.add_argument('--top', type=int, default=8, help='number of regions to list (default 8)')
    ap.add_argument('--no-align', action='store_true', help='do not search a +-3px shift')
    ap.add_argument('--summary', action='store_true', help='one tab-separated line: name full screen app regions')
    ap.add_argument('--json', action='store_true', help='print a JSON object')
    args = ap.parse_args()

    g = load(args.golden)
    r = load(args.reference)
    gh, gw = g.shape[:2]
    dx, dy = (0, 0) if args.no_align else best_shift(g, r, args.tol)
    sl = overlap(g, r, dx, dy)
    if sl is None:
        sys.exit('images do not overlap')
    (gy, gx), (ry, rx) = sl

    # Reference aligned into golden coordinates (missing pixels = magenta).
    ref_al = np.zeros_like(g)
    ref_al[..., 0] = 255
    ref_al[..., 2] = 255
    ref_al[gy, gx] = r[ry, rx]
    valid = np.zeros((gh, gw), bool)
    valid[gy, gx] = True

    diff = np.abs(g - ref_al).max(axis=2).astype(np.float32)
    diff[~valid] = 0
    match = (diff <= args.tol) & valid

    def score(y0, y1, x0, x1):
        v = valid[y0:y1, x0:x1]
        if v.sum() == 0:
            return None
        return round(100.0 * match[y0:y1, x0:x1].sum() / v.sum(), 2)

    kind = frame_kind((gw, gh))
    scores = {'full': score(0, gh, 0, gw)}
    if kind:
        b = 8 if kind == 'phone' else 10
        scores['screen'] = score(b, gh - b, b, gw - b)
        bottom = 18 if kind == 'phone' else 0
        scores['app'] = score(b + 30, gh - b - bottom, b, gw - b)

    mism = (~match) & valid
    regs = regions(mism, top=args.top)

    os.makedirs(args.out, exist_ok=True)
    name = os.path.splitext(os.path.basename(args.golden))[0]
    side_path = os.path.join(args.out, '%s-side.png' % name)
    gap = 12
    head = 22
    canvas = Image.new('RGB', (gw * 3 + gap * 2, gh + head), (40, 40, 40))
    canvas.paste(Image.fromarray(g.astype(np.uint8)), (0, head))
    canvas.paste(Image.fromarray(ref_al.astype(np.uint8)), (gw + gap, head))
    canvas.paste(Image.fromarray(heatmap(diff, g)), (2 * (gw + gap), head))
    draw = ImageDraw.Draw(canvas)
    draw.text((4, 5), 'golden %s' % name, fill=(230, 230, 230))
    draw.text((gw + gap + 4, 5), 'reference %s (shift %d,%d)' % (os.path.basename(args.reference), dx, dy),
              fill=(230, 230, 230))
    label = 'diff  ' + '  '.join('%s %.2f%%' % (k, v) for k, v in scores.items() if v is not None)
    draw.text((2 * (gw + gap) + 4, 5), label, fill=(230, 230, 230))
    ox = 2 * (gw + gap)
    for i, rg in enumerate(regs):
        draw.rectangle([ox + rg['x'], head + rg['y'], ox + rg['x'] + rg['w'] - 1, head + rg['y'] + rg['h'] - 1],
                       outline=(0, 200, 255))
        draw.text((ox + rg['x'] + 2, head + rg['y'] + 1), str(i + 1), fill=(0, 200, 255))
    canvas.save(side_path)

    result = {'golden': args.golden, 'reference': args.reference, 'shift': [dx, dy],
              'tol': args.tol, 'scores': scores, 'regions': regs, 'side': side_path}
    if args.json:
        print(json.dumps(result))
        return
    if args.summary:
        top = ' '.join('%d,%d,%dx%d' % (x['x'], x['y'], x['w'], x['h']) for x in regs[:3])
        fmt = lambda v: '-' if v is None else '%.2f' % v
        print('%s\t%s\t%s\t%s\t%s' % (name, fmt(scores.get('full')), fmt(scores.get('screen')),
                                      fmt(scores.get('app')), top))
        return
    print('golden    %s (%dx%d)' % (args.golden, gw, gh))
    print('reference %s (%dx%d), aligned with shift dx=%d dy=%d' % (args.reference, r.shape[1], r.shape[0], dx, dy))
    print('tolerance %d per channel' % args.tol)
    for k, v in scores.items():
        if v is not None:
            print('similarity %-6s %6.2f%%' % (k, v))
    print('largest differing regions (x,y,w,h in golden px; mismatched pixels):')
    for i, rg in enumerate(regs):
        print('  %d. %d,%d %dx%d  %d px' % (i + 1, rg['x'], rg['y'], rg['w'], rg['h'], rg['pixels']))
    if not regs:
        print('  none')
    print('side-by-side: %s' % side_path)


if __name__ == '__main__':
    main()
