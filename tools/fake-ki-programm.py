#!/usr/bin/env python3
"""Ein Schein-KI-Programm wie Ollama, nur für den Selbsttest: antwortet auf 127.0.0.1 mit festen Daten.
Aufruf: python3 tools/fake-ki-programm.py <datei>: nimmt einen freien Anschluss und schreibt seine Nummer in <datei>."""
import json, sys
from http.server import BaseHTTPRequestHandler, HTTPServer

class Antwort(BaseHTTPRequestHandler):
    def log_message(self, *args): pass

    def do_GET(self):
        if self.path != "/api/tags":
            self.send_response(404); self.end_headers(); return
        self.send_response(200); self.send_header("Content-Type", "application/json"); self.end_headers()
        self.wfile.write(json.dumps({"models": [{"name": "probe:1b", "size": 1300000000}]}).encode())

    def do_POST(self):
        laenge = int(self.headers.get("Content-Length", 0))
        anfrage = json.loads(self.rfile.read(laenge) or b"{}")
        self.send_response(200); self.send_header("Content-Type", "application/x-ndjson"); self.end_headers()
        if anfrage.get("stream"):
            for wort in ["Hallo", " vom", " Programm."]:
                self.wfile.write((json.dumps({"message": {"content": wort}, "done": False}) + "\n").encode()); self.wfile.flush()
            self.wfile.write((json.dumps({"message": {"content": ""}, "done": True}) + "\n").encode())
        else:
            self.wfile.write(json.dumps({"message": {"content": "flowchart TD\n  A[Eins] --> B[Zwei]"}}).encode())

server = HTTPServer(("127.0.0.1", 0), Antwort)
with open(sys.argv[1], "w") as f:
    f.write(str(server.server_address[1]))
server.serve_forever()
