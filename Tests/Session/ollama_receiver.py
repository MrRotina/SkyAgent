"""Local-only fake Ollama API. No real model, files or external requests."""
import base64
import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import struct
import subprocess
import sys
import threading
import time

modes = iter(["first", "second", "missing", "remote", "wrong", "expired", "invalid", "redirect", "cancel"])
received = []
images = []

class Receiver(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, data):
        payload = json.dumps(data).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        try:
            self.wfile.write(payload)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def do_GET(self):
        if self.path == "/api/tags":
            self.server.mode = next(modes)
        mode = self.server.mode
        received.append((mode, self.path))
        assert self.path in ("/api/tags", "/api/ps")
        item = dict(name="fixture:local", digest="a"*64, size=1024, expires_at="2099-01-01T00:00:00Z")
        if mode == "remote":
            item["remote_host"] = "remote.invalid"
        if self.path == "/api/ps":
            if mode == "missing":
                return self.reply({"models":[]})
            if mode == "wrong":
                item["digest"] = "b"*64
            if mode == "expired":
                item["expires_at"] = "2000-01-01T00:00:00Z"
        self.reply({"models":[item]})

    def do_POST(self):
        mode = self.server.mode
        received.append((mode, self.path))
        assert self.path == "/api/generate"
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        assert body["model"] == "fixture:local" and not body["stream"] and not body["think"]
        assert len(body["images"]) == 1 and "SEARCH" not in body["prompt"]
        png = base64.b64decode(body["images"][0], validate=True)
        assert png.startswith(b"\x89PNG") and struct.unpack(">II", png[16:24]) == (960,540)
        if mode in ("first", "second"):
            images.append(png)
        if mode == "redirect":
            self.send_response(307)
            self.send_header("Location", "/unexpected")
            self.end_headers()
            return
        if mode == "cancel":
            time.sleep(0.5)
        choice = body["format"]["properties"]["review"]["enum"][0]
        assert choice.endswith("-propose")
        answer = {"review":choice}
        if mode == "invalid":
            answer["extra"] = 1
        self.reply(dict(model="fixture:local", done=True, done_reason="stop", response=json.dumps(answer)))

with ThreadingHTTPServer(("127.0.0.1", 0), Receiver) as server:
    assert server.server_port >= 49152
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        subprocess.run([sys.argv[1], str(server.server_port)], timeout=30, check=True)
    finally:
        server.shutdown()
assert len(images) == 2 and images[0] != images[1]
assert [m for m, path in received if path == "/api/generate"] == ["first","second","invalid","redirect","cancel"]
assert all(path in ("/api/tags","/api/ps","/api/generate") for _, path in received)
print("PASS distinct PNG payloads, no POST on rejected metadata, no redirect forwarding or retry")
