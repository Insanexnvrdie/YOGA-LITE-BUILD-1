#!/usr/bin/env python3
"""YogaLite store helper.

Serves the shell on http://127.0.0.1:8765/ and exposes a tiny local API:
  GET  /api/status   -> {"installed": [...], "progress": {id: pct}}
  POST /api/install  {"id": "vlc"}
  POST /api/launch   {"id": "vlc"}
Only apps in the whitelist below can be installed. Binds to localhost only.
"""
import json, os, subprocess, threading, shlex
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler

ROOT = "/usr/share/yogalite/shell"
USER = os.environ.get("YOGALITE_USER", "user")
PORT = 8765

# id -> (apt package, launch command)
APPS = {
    "firefox": ("firefox-esr", "firefox-esr"),
    "telegram": ("telegram-desktop", "telegram-desktop"),
    "transmission": ("transmission-gtk", "transmission-gtk"),
    "thunderbird": ("thunderbird", "thunderbird"),
    "libreoffice": ("libreoffice-gtk3", "libreoffice"),
    "evince": ("evince", "evince"),
    "mousepad": ("mousepad", "mousepad"),
    "vlc": ("vlc", "vlc"),
    "audacity": ("audacity", "audacity"),
    "gimp": ("gimp", "gimp"),
    "inkscape": ("inkscape", "inkscape"),
    "obs": ("obs-studio", "obs"),
    "kdenlive": ("kdenlive", "kdenlive"),
    "supertuxkart": ("supertuxkart", "supertuxkart"),
    "luanti": ("luanti", "luanti"),
    "gnuchess": ("gnome-chess", "gnome-chess"),
    "bubbles": ("frozen-bubble", "frozen-bubble"),
    "terminal": ("xfce4-terminal", "xfce4-terminal"),
    "fileroller": ("file-roller", "file-roller"),
    "disks": ("gnome-disk-utility", "gnome-disks"),
    "htop": ("htop", "xfce4-terminal -e htop"),
}

progress = {}
lock = threading.Lock()


def is_installed(pkg):
    return subprocess.run(["dpkg", "-s", pkg], capture_output=True).returncode == 0


def install(app_id):
    pkg = APPS[app_id][0]
    env = dict(os.environ, DEBIAN_FRONTEND="noninteractive")
    try:
        with lock:
            progress[app_id] = 5
        subprocess.run(["apt-get", "update", "-qq"], env=env, capture_output=True)
        with lock:
            progress[app_id] = 20
        p = subprocess.Popen(
            ["apt-get", "install", "-y", "--no-install-recommends", pkg],
            env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        n = 0
        for _ in p.stdout:
            n += 1
            with lock:
                progress[app_id] = min(95, 20 + n // 3)
        p.wait()
    finally:
        with lock:
            progress.pop(app_id, None)


class H(SimpleHTTPRequestHandler):
    def __init__(self, *a, **k):
        super().__init__(*a, directory=ROOT, **k)

    def log_message(self, *a):
        pass

    def _json(self, obj, code=200):
        b = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(b)))
        self.end_headers()
        self.wfile.write(b)

    def do_GET(self):
        if self.path == "/api/status":
            with lock:
                prog = dict(progress)
            inst = [i for i, (pkg, _) in APPS.items() if is_installed(pkg)]
            return self._json({"installed": inst, "progress": prog})
        return super().do_GET()

    def do_POST(self):
        n = int(self.headers.get("Content-Length") or 0)
        try:
            data = json.loads(self.rfile.read(n) or b"{}")
        except ValueError:
            return self._json({"ok": False, "error": "bad request"}, 400)
        app_id = data.get("id")
        if app_id not in APPS:
            return self._json({"ok": False, "error": "unknown app"}, 400)
        if self.path == "/api/install":
            with lock:
                busy = app_id in progress or bool(progress)
            if busy:
                return self._json({"ok": False, "error": "Another install is running"})
            threading.Thread(target=install, args=(app_id,), daemon=True).start()
            return self._json({"ok": True})
        if self.path == "/api/launch":
            cmd = APPS[app_id][1]
            env = "DISPLAY=:0 XAUTHORITY=/home/%s/.Xauthority" % USER
            subprocess.Popen(
                ["runuser", "-u", USER, "--", "sh", "-c", "env %s %s" % (env, cmd)],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            return self._json({"ok": True})
        return self._json({"ok": False}, 404)


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
