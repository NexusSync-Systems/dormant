"""Napodobenina Ollamy pro testy: /api/tags a /api/generate. Port = 1. argument."""
import json
import sys
import http.server


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def _send(self, obj):
        body = json.dumps(obj).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        gb = 1024 ** 3
        self._send({"models": [{"name": "nomic-embed-text", "size": gb // 2},
                               {"name": "bge-m3:latest", "size": gb, "details": {"families": ["bert"]}},
                               {"name": "velky:70b", "size": 40 * gb},
                               {"name": "testmodel:1b", "size": gb},
                               {"name": "llama3.2:3b", "size": 2 * gb}]})

    def do_POST(self):
        req = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if len(sys.argv) > 2:                      # poslední dotaz pro kontrolu v testu
            with open(sys.argv[2], "w") as f:
                json.dump(req, f, ensure_ascii=False)
        has_ctx = "Poslední commity" in req["prompt"] and "TASKS.md" in req["prompt"]
        text = ("<think>interní úvaha</think>Dobře, tady je poznámka:\n\n**Stav:** Testovací projekt.\n\n"
                "**Poslední práce**\n" + "".join("* commit %d\n" % i for i in range(1, 8)) + "\n"
                "**Rozdělané a další kroky**\n- dopsat testy")
        if not has_ctx:
            text += "\nCHYBI_KONTEXT"
        # Model, který narazil na num_predict, skončí uprostřed řádku.
        self._send({"response": text + "\n\n**Prázdná část:**\n- useknutý řád", "done_reason": "length"})


http.server.HTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()
