#!/usr/bin/env python3
"""Serve site/ locally and reload the browser whenever a file in it changes.

Usage: python3 scripts/site-dev.py [port]     (default 8000)
Then open http://localhost:<port>/. The README screenshots in docs/screenshots/ are served
at /screenshots/, as on GitHub Pages. Standard library only.
"""
import http.server
import os
import sys
import threading
import time

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SITE = os.path.join(ROOT, "site")
SHOTS = os.path.join(ROOT, "docs", "screenshots")
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8000

RELOAD_JS = b"""<script>
(() => { const es = new EventSource('/__reload');
  es.onmessage = () => location.reload(); })();
</script>"""

version = 0
changed = threading.Condition()


def snapshot():
    stamps = {}
    for base in (SITE, SHOTS):
        for dirpath, _, files in os.walk(base):
            for f in files:
                p = os.path.join(dirpath, f)
                try:
                    stamps[p] = os.stat(p).st_mtime
                except FileNotFoundError:
                    pass
    return stamps


def watch():
    global version
    last = snapshot()
    while True:
        time.sleep(0.3)
        now = snapshot()
        if now != last:
            last = now
            with changed:
                version += 1
                changed.notify_all()


class Handler(http.server.SimpleHTTPRequestHandler):
    def translate_path(self, path):
        path = path.split("?", 1)[0].split("#", 1)[0]
        if path.startswith("/screenshots/"):
            return os.path.join(SHOTS, path[len("/screenshots/"):])
        return os.path.join(SITE, path.lstrip("/"))

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def do_GET(self):
        if self.path == "/__reload":
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.end_headers()
            seen = version
            try:
                while True:
                    with changed:
                        changed.wait(timeout=15)
                    if version != seen:
                        self.wfile.write(b"data: reload\n\n")
                        self.wfile.flush()
                        return
                    self.wfile.write(b": ping\n\n")
                    self.wfile.flush()
            except (BrokenPipeError, ConnectionResetError):
                return
        target = self.translate_path(self.path)
        if os.path.isdir(target):
            target = os.path.join(target, "index.html")
        if target.endswith(".html") and os.path.isfile(target):
            with open(target, "rb") as fh:
                body = fh.read().replace(b"</body>", RELOAD_JS + b"</body>")
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        super().do_GET()

    def log_message(self, fmt, *args):
        pass


if __name__ == "__main__":
    threading.Thread(target=watch, daemon=True).start()
    server = http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    print(f"Serving site/ at http://localhost:{PORT}/ (reloads on save)", flush=True)
    server.serve_forever()
