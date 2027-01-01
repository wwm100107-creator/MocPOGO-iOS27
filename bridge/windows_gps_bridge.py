#!/usr/bin/env python3
"""Windows Wi-Fi Bridge for MocPOGO iOS 27.

Receives live coordinates from the MocPOGO SwiftUI app running on iPhone over Wi-Fi
and applies them system-wide to iOS via Apple Developer Mode (pymobiledevice3).
"""

from __future__ import annotations

import json
import logging
import socket
import subprocess
import sys
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = 8765
logging.basicConfig(level=logging.INFO, format="[%(asctime)s] %(message)s", datefmt="%H:%M:%S")
logger = logging.getLogger("MocPOGO-Bridge")

_lock = threading.Lock()
_latest_coord: tuple[float, float] | None = None
_worker_event = threading.Event()


def get_local_ip() -> str:
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
            s.connect(("8.8.8.8", 80))
            return s.getsockname()[0]
    except OSError:
        return "127.0.0.1"


def apply_ios_location(lat: float, lon: float) -> bool:
    cmd = [
        sys.executable,
        "-m",
        "pymobiledevice3",
        "developer",
        "dvt",
        "simulate-location",
        "set",
        "--",
        f"{lat:.6f}",
        f"{lon:.6f}",
    ]
    res = subprocess.run(cmd, capture_output=True, text=True, timeout=8, check=False)
    if res.returncode != 0:
        logger.warning("pymobiledevice3 warning: %s", (res.stderr or res.stdout).strip())
        return False
    logger.info("System GPS updated -> %.6f, %.6f", lat, lon)
    return True


def clear_ios_location() -> bool:
    cmd = [
        sys.executable,
        "-m",
        "pymobiledevice3",
        "developer",
        "dvt",
        "simulate-location",
        "clear",
    ]
    res = subprocess.run(cmd, capture_output=True, text=True, timeout=8, check=False)
    logger.info("Restored real iPhone GPS")
    return res.returncode == 0


def location_worker() -> None:
    last_sent: tuple[float, float] | None = None
    while True:
        _worker_event.wait()
        _worker_event.clear()
        with _lock:
            target = _latest_coord
        if target and target != last_sent:
            apply_ios_location(target[0], target[1])
            last_sent = target


class BridgeHandler(BaseHTTPRequestHandler):
    def _send_json(self, status: int, payload: dict) -> None:
        body = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self) -> None:
        if self.path == "/api/ping":
            self._send_json(200, {"ok": True, "service": "MocPOGO-iOS27-Bridge"})
            return
        self._send_json(404, {"ok": False})

    def do_POST(self) -> None:
        global _latest_coord
        length = int(self.headers.get("Content-Length", "0"))
        raw = self.rfile.read(length) if length > 0 else b"{}"
        try:
            data = json.loads(raw.decode("utf-8"))
        except json.JSONDecodeError:
            self._send_json(400, {"ok": False, "error": "invalid_json"})
            return

        if self.path == "/api/location":
            lat = float(data["lat"])
            lon = float(data["lon"])
            with _lock:
                _latest_coord = (lat, lon)
            _worker_event.set()
            self._send_json(200, {"ok": True, "lat": lat, "lon": lon})
            return

        if self.path == "/api/clear":
            clear_ios_location()
            self._send_json(200, {"ok": True, "cleared": True})
            return

        self._send_json(404, {"ok": False})

    def log_message(self, format: str, *args) -> None:
        return


def main() -> None:
    ip = get_local_ip()
    print("=" * 62)
    print("  MocPOGO iOS 27 - Windows Wi-Fi GPS Bridge")
    print(f"  Nhập địa chỉ này vào mục Cầu nối Wi-Fi trên App iPhone:")
    print(f"  👉  {ip}:{PORT}")
    print("=" * 62)

    threading.Thread(target=location_worker, daemon=True).start()
    server = ThreadingHTTPServer(("0.0.0.0", PORT), BridgeHandler)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nĐã dừng Bridge Server.")


if __name__ == "__main__":
    main()
