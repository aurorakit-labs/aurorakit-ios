#!/usr/bin/env python3
"""Giả lập máy in nhiệt ESC/POS tối giản cho Quầy Tạp Hóa (dự phòng khi không dùng CrossEscPos).

Nghe TCP 9100, lưu mỗi job in thành:
- job-XXXX.bin  : dữ liệu ESC/POS gốc
- job-XXXX.txt  : phần chữ đọc được (bỏ lệnh điều khiển)
- job-XXXX.pbm  : ảnh raster GS v 0 nếu job in bitmap (xem bằng trình xem ảnh)

Chạy:  python3 tools/escpos_emulator.py --port 9100 --out /tmp/escpos-jobs
Trong app: Cài đặt -> Máy in của tôi -> Thêm giả lập máy in (dev), nhập IP của máy này, cổng 9100.
Simulator iOS dùng 127.0.0.1. Chỉ dùng cho dev; không ảnh hưởng bản TestFlight.
"""

import argparse
import os
import socket
import sys
import threading
import time


def extract_text(data: bytes) -> str:
    """Lấy phần chữ UTF-8, bỏ các lệnh ESC/GS phổ biến."""
    out = bytearray()
    i = 0
    n = len(data)
    while i < n:
        b = data[i]
        if b == 0x1B:  # ESC
            if i + 1 < n and data[i + 1] in (0x40,):  # ESC @
                i += 2
            elif i + 1 < n and data[i + 1] in (0x61, 0x64, 0x45, 0x21):  # ESC a/d/E/! + 1 byte
                i += 3
            else:
                i += 2
        elif b == 0x1D:  # GS
            if i + 2 < n and data[i + 1] == 0x56:  # GS V (cắt giấy)
                i += 3
                if i <= n and data[i - 1] == 0x42:  # GS V B n
                    i += 1
            elif i + 3 < n and data[i + 1] == 0x76 and data[i + 2] == 0x30:  # GS v 0 raster
                if i + 7 < n:
                    x_bytes = data[i + 4] + (data[i + 5] << 8)
                    y_dots = data[i + 6] + (data[i + 7] << 8)
                    i += 8 + x_bytes * y_dots
                else:
                    break
            elif i + 2 < n and data[i + 1] == 0x28 and data[i + 2] == 0x6B:  # GS ( k QR
                if i + 4 < n:
                    length = data[i + 3] + (data[i + 4] << 8)
                    payload = data[i + 5 : i + 5 + length]
                    if len(payload) >= 3 and payload[0] == 0x31 and payload[1] == 0x50:
                        out.extend(b"\n[QR: " + payload[2:] + b"]\n")
                    i += 5 + length
                else:
                    break
            else:
                i += 2
        else:
            out.append(b)
            i += 1
    return out.decode("utf-8", errors="replace")


def extract_raster_pbm(data: bytes):
    """Trả về (width, height, bytes) của raster GS v 0 đầu tiên, hoặc None."""
    marker = bytes([0x1D, 0x76, 0x30])
    idx = data.find(marker)
    if idx < 0 or idx + 8 > len(data):
        return None
    x_bytes = data[idx + 4] + (data[idx + 5] << 8)
    y_dots = data[idx + 6] + (data[idx + 7] << 8)
    start = idx + 8
    end = start + x_bytes * y_dots
    if end > len(data):
        return None
    return x_bytes * 8, y_dots, data[start:end]


def save_job(out_dir: str, counter: int, data: bytes) -> None:
    base = os.path.join(out_dir, f"job-{counter:04d}")
    with open(base + ".bin", "wb") as f:
        f.write(data)
    text = extract_text(data)
    with open(base + ".txt", "w", encoding="utf-8") as f:
        f.write(text)
    raster = extract_raster_pbm(data)
    if raster:
        width, height, pixels = raster
        with open(base + ".pbm", "wb") as f:
            f.write(f"P4\n{width} {height}\n".encode())
            f.write(pixels)
    print(f"[{time.strftime('%H:%M:%S')}] Job #{counter}: {len(data)} byte -> {base}.bin/.txt" + (" + .pbm" if raster else ""))
    print("-" * 48)
    print(text.rstrip())
    print("-" * 48, flush=True)


def handle_client(conn: socket.socket, addr, out_dir: str, counter_ref: list) -> None:
    chunks = []
    conn.settimeout(5)
    try:
        while True:
            chunk = conn.recv(65536)
            if not chunk:
                break
            chunks.append(chunk)
    except socket.timeout:
        pass
    finally:
        conn.close()
    data = b"".join(chunks)
    if not data:
        return
    with counter_ref[1]:
        counter_ref[0] += 1
        counter = counter_ref[0]
    save_job(out_dir, counter, data)


def main() -> int:
    parser = argparse.ArgumentParser(description="Giả lập máy in ESC/POS cổng 9100")
    parser.add_argument("--host", default="0.0.0.0")
    parser.add_argument("--port", type=int, default=9100)
    parser.add_argument("--out", default="/tmp/escpos-jobs")
    args = parser.parse_args()

    os.makedirs(args.out, exist_ok=True)
    server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    server.bind((args.host, args.port))
    server.listen(5)
    print(f"Giả lập ESC/POS đang nghe {args.host}:{args.port}, lưu job vào {args.out}")
    print("Trong app chọn máy in LAN/giả lập với IP của máy này. Ctrl+C để dừng.", flush=True)
    counter_ref = [0, threading.Lock()]
    try:
        while True:
            conn, addr = server.accept()
            threading.Thread(target=handle_client, args=(conn, addr, args.out, counter_ref), daemon=True).start()
    except KeyboardInterrupt:
        print("\nĐã dừng giả lập.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
