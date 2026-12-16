#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""vision_capture.py — 给 CUA 的“视力”：连续抓屏 + 落盘 + 接触表（参考实现）

用法:
    pip install pillow
    python vision_capture.py --interval 1.0 --duration 60 --out frames
    python vision_capture.py --interval 0.25 --duration 10 --out fine --region 100,200,800,600
    python vision_capture.py --ocr           # 可选: 需要 pytesseract

只读: 只截屏，不向任何窗口发送输入。
"""
import argparse
import csv
import os
import time

from PIL import Image, ImageGrab

try:
    import pytesseract
except Exception:
    pytesseract = None


def parse_region(s):
    if not s:
        return None
    x, y, w, h = (int(v) for v in s.split(","))
    return (x, y, x + w, y + h)


def capture(region=None):
    img = ImageGrab.grab(bbox=region) if region else ImageGrab.grab()
    return img.convert("RGB")


def make_sheet(frames, out_path, cols=4):
    """把若干帧拼成一张接触表（4 列）。"""
    if not frames:
        return
    w, h = frames[0].size
    rows = (len(frames) + cols - 1) // cols
    sheet = Image.new("RGB", (w * cols, h * rows), (0, 0, 0))
    for i, im in enumerate(frames):
        sheet.paste(im, ((i % cols) * w, (i // cols) * h))
    sheet.save(out_path)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--interval", type=float, default=1.0, help="秒/张；粗看 1.0，精读 0.25")
    ap.add_argument("--duration", type=float, default=60.0, help="总共抓多少秒")
    ap.add_argument("--out", default="frames", help="输出目录")
    ap.add_argument("--region", default="", help="x,y,w,h；不填=全屏")
    ap.add_argument("--ocr", action="store_true", help="对每帧做 OCR（需 pytesseract）")
    ap.add_argument("--sheet-every", type=int, default=20)
    args = ap.parse_args()

    out = args.out
    os.makedirs(out, exist_ok=True)
    region = parse_region(args.region)
    idx_path = os.path.join(out, "index.csv")
    buf, seq, sheets = [], 0, 0
    t0 = time.time()

    with open(idx_path, "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["seq", "t_rel", "timestamp", "file", "ocr"])
        while time.time() - t0 < args.duration:
            target = t0 + seq * args.interval
            now = time.time()
            if target > now:
                time.sleep(target - now)
            img = capture(region)
            name = "%05d.png" % seq
            path = os.path.join(out, name)
            img.save(path)
            text = ""
            if args.ocr and pytesseract is not None:
                text = pytesseract.image_to_string(img, lang="chi_sim+eng").replace("\n", " ").strip()
            w.writerow([seq, "%.2f" % (time.time() - t0), time.time(), name, text])
            buf.append(img)
            if len(buf) >= args.sheet_every:
                sheets += 1
                make_sheet(buf, os.path.join(out, "sheet_%04d.png" % sheets))
                buf = []
            seq += 1

    if buf:
        sheets += 1
        make_sheet(buf, os.path.join(out, "sheet_%04d.png" % sheets))
    print("抓了 %d 帧 → %s（%d 张接触表）" % (seq, out, sheets))


if __name__ == "__main__":
    main()
