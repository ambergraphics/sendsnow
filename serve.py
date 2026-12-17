"""Serve only the local SendSnow site, with room for parallel browser requests."""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


class Preview(ThreadingHTTPServer):
    request_queue_size = 64


if __name__ == "__main__":
    handler = partial(SimpleHTTPRequestHandler, directory=Path(__file__).parent / "web")
    with Preview(("127.0.0.1", 8809), handler) as server:
        server.serve_forever()
