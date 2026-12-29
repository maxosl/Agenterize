"""Calls a service of the sample and prints what happens: ok, unknown, refused, timeout."""

import socket
import sys
import urllib.error
import urllib.request
import xmlrpc.client

name, address = sys.argv[1:]
socket.setdefaulttimeout(1.5)
try:
    if name == "rpc":
        print("ok" if xmlrpc.client.ServerProxy(address).add(2, 3) == 5 else "wrong")
    else:
        with urllib.request.urlopen(address + "/", timeout=1.5) as answer:
            print("ok" if answer.status == 200 else "wrong")
except (urllib.error.URLError, OSError) as error:
    reason = getattr(error, "reason", error)
    if isinstance(reason, socket.gaierror):
        print("unknown")
    elif isinstance(reason, TimeoutError):
        print("timeout")
    else:
        print("refused")
