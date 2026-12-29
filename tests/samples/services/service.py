"""One small service per role: http, rpc, queue, db, worker and idle."""

import http.server
import json
import sys
import time
import urllib.request
import xmlrpc.server

ROLE = sys.argv[1]
state = {"jobs": [], "effects": [], "requests": 0}


class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def answer(self, value):
        body = json.dumps(value).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = self.path.strip("/").split("/")
        if path == ["next"]:
            # A job is handed out again if it isn't confirmed within 2 seconds.
            now = time.time()
            for job in state["jobs"]:
                if job["until"] < now:
                    job["until"] = now + 2
                    return self.answer(job["id"])
            return self.answer(None)
        if path[0] == "push":
            state["jobs"].append({"id": path[1], "until": 0})
        if path[0] == "ack":
            state["jobs"] = [job for job in state["jobs"] if job["id"] != path[1]]
        if path[0] == "store":
            # The effect happens once per job, however often the request comes.
            state["requests"] += 1
            if path[1] not in state["effects"]:
                state["effects"].append(path[1])
        self.answer(state)


def call(url):
    with urllib.request.urlopen(url, timeout=30) as answer:
        return json.load(answer)


def work():
    while True:
        try:
            job = call("http://queue:8000/next")
            if job:
                print("job started", job)
                call(f"http://db:8000/store/{job}")
                call(f"http://queue:8000/ack/{job}")
                print("job done", job)
        except OSError as error:
            print("trying again:", error)
        time.sleep(0.1)


if ROLE == "worker":
    work()
elif ROLE == "idle":
    time.sleep(1e6)
elif ROLE == "rpc":
    server = xmlrpc.server.SimpleXMLRPCServer(("", 8000), logRequests=False)
    server.register_function(lambda a, b: a + b, "add")
    server.serve_forever()
else:
    http.server.ThreadingHTTPServer(("", 8000), Handler).serve_forever()
