"""Serves the lab report corpus to the emulator and saves the OCR text it
sends back (see integration_test/lab_ocr_accuracy_test.dart).

    python tool/lab_ocr/corpus_server.py <corpus_dir> <fixture_dir> [port]

GET  /<file>          a corpus file (truth.json, the images, the PDFs)
POST /result/<file>   OCR lines of <file>; saved as <fixture_dir>/<file>.json,
                      and truth.json is copied next to it.
"""
import json
import shutil
import sys
from http.server import HTTPServer, SimpleHTTPRequestHandler
from pathlib import Path
from urllib.parse import unquote

corpus = Path(sys.argv[1]).resolve()
fixtures = Path(sys.argv[2]).resolve()
port = int(sys.argv[3]) if len(sys.argv) > 3 else 8099
fixtures.mkdir(parents=True, exist_ok=True)
shutil.copy(corpus / "truth.json", fixtures / "truth.json")
timings = {}


class Handler(SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(corpus), **kwargs)

    def do_POST(self):
        if not self.path.startswith("/result/"):
            self.send_error(404)
            return
        name = Path(unquote(self.path[len("/result/"):])).name
        body = self.rfile.read(int(self.headers["Content-Length"]))
        (fixtures / f"{name}.json").write_bytes(body)
        timings[name] = int(self.headers.get("X-Elapsed-Ms", "0"))
        (corpus / "timings.json").write_text(
            json.dumps(timings, indent=1), encoding="utf-8")
        self.send_response(204)
        self.end_headers()


print(f"serving {corpus} on 127.0.0.1:{port}, fixtures -> {fixtures}")
HTTPServer(("127.0.0.1", port), Handler).serve_forever()
