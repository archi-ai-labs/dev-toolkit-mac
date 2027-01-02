"""GitHub, made up: the list of releases and its downloads, for the trial app only. Ends with the app."""
import http.server, json, os, sys, threading, time
folder, app = sys.argv[1], int(sys.argv[2])
def say(name, other):
    try: return open(os.path.join(folder, name)).read().strip() or other
    except OSError: return other
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        net, build = say('net', 'ok'), say('build', 'good')
        if net == 'off': self.close_connection = True; self.connection.close(); return
        if net == 'limit' or net == 'busy' and self.path == '/list':
            self.send_response(403); self.send_header('x-ratelimit-remaining', '0'); self.send_header('x-ratelimit-reset', str(int(time.time()) + 1500)); self.end_headers(); return
        made = os.path.join(folder, '..', 'releases', 'crash' if build == 'crash' else 'good')
        name = 'Dev-Buddy-1.39.0.zip'
        if self.path == '/list':
            time.sleep(.8)   # long enough to see that it asks
            here = f'http://127.0.0.1:{self.server.server_port}/devtools--v'
            def one(v, news): return {'tag_name': 'devtools--v' + v, 'body': news, 'assets': [{'name': f'Dev-Buddy-{v}.zip', 'size': os.path.getsize(f'{made}/{name}'), 'browser_download_url': f'{here}{v}/Dev-Buddy-{v}.zip'}]}
            news = '<!-- summary en: One button tells whether there is a new version. --><!-- summary vi: Bấm một nút là biết có bản mới, rồi bấm để tải và cài. -->'
            body = json.dumps(([] if build == 'none' else [one('1.39.0', news)]) + [one('1.38.0', '')]).encode()
        elif self.path == '/releases.atom': body = b'<link rel="alternate" href="https://github.com/a/b/releases/tag/devtools--v1.39.0"/>'
        elif self.path.endswith('.sha256') and build == 'sum': body = b'0000  x\n'
        else:
            try: body = open(os.path.join(made, os.path.basename(self.path)), 'rb').read()
            except OSError: self.send_response(404); self.end_headers(); return
        self.send_response(200); self.send_header('Content-Length', str(len(body))); self.end_headers()
        try:
            for i in range(0, len(body), 1 << 19): self.wfile.write(body[i:i + (1 << 19)]); time.sleep(.08 if len(body) > 1 << 20 else 0)
        except OSError: pass
    def log_message(self, *a): pass
def watch():
    while True:
        try: os.kill(app, 0)
        except OSError: os._exit(0)
        time.sleep(1)
threading.Thread(target=watch, daemon=True).start()
s = http.server.ThreadingHTTPServer(('127.0.0.1', 0), H); print(s.server_port, flush=True); s.serve_forever()
