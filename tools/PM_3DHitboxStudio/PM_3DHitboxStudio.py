import http.server, json, os, re, socketserver, threading, urllib.parse, webbrowser
from nif_loader import CREATURE_CATALOG, parse_nif_mesh

MOD_DIR = r"C:\Users\s9045\OneDrive\Desktop\Kinetic-Combat-OpenMW\Precision & Momentum Kinetic Combat"
STUDIO_DIR = r"C:\Users\s9045\OneDrive\Desktop\PM_3DHitboxStudio"

def read_mod_constants():
    cfg = {
        "HEAD_THRESHOLD": 0.84, "LEGS_THRESHOLD": 0.36,
        "ARM_MIN_RATIO": 0.38, "ARM_MAX_RATIO": 0.80, "ARM_LATERAL_MIN": 13.0,
        "BASE_REACH": 128.0, "PM_1H_CLEAVE_RANGE": 102.0,
        "PLAYER_HEIGHT": 124.0, "HALF_WIDTH": 24.0, "ARC_DEGREES": 115.0,
        "SWEET_SPOT_MIN": 0.65, "SWEET_SPOT_MAX": 0.92
    }
    patterns = {k: rf"{k}\s*=\s*([0-9.]+)" for k in cfg}
    for root, _, files in os.walk(MOD_DIR):
        for fn in files:
            if fn.endswith(".lua"):
                txt = open(os.path.join(root, fn), "r", encoding="utf-8", errors="ignore").read()
                for k, pat in patterns.items():
                    m = re.search(pat, txt)
                    if m: cfg[k] = float(m.group(1))
    return cfg

class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        parsed = urllib.parse.urlparse(self.path)
        if parsed.path in ("/three.min.js", "/OrbitControls.js"):
            fp = os.path.join(STUDIO_DIR, parsed.path.lstrip("/"))
            self.send_response(200)
            self.send_header("Content-Type", "application/javascript; charset=utf-8")
            self.end_headers()
            self.wfile.write(open(fp, "rb").read())
            return
        if parsed.path == "/api/mesh":
            qs = urllib.parse.parse_qs(parsed.query)
            nif_path = qs.get("path", ["meshes\\base_anim.nif"])[0]
            mesh = parse_nif_mesh(nif_path)
            self.send_response(200)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.end_headers()
            self.wfile.write(json.dumps(mesh or {"error": "not_found"}).encode("utf-8"))
            return

        html = open(os.path.join(STUDIO_DIR, "index.html"), "r", encoding="utf-8").read()
        html = html.replace("__CFG_JSON__", json.dumps(read_mod_constants()))
        html = html.replace("__CATALOG_JSON__", json.dumps(CREATURE_CATALOG))
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.end_headers()
        self.wfile.write(html.encode("utf-8"))
    def log_message(self, *args): pass

if __name__ == "__main__":
    with socketserver.TCPServer(("127.0.0.1", 8765), Handler) as httpd:
        url = f"http://127.0.0.1:{httpd.server_address[1]}/"
        print(f"PM 3D Hitbox Studio (Real NIF Loader) running at {url}")
        threading.Timer(0.4, lambda: webbrowser.open(url)).start()
        httpd.serve_forever()