#!/bin/sh
# What tools.py decides, tested directly. The other tests run it in its container.
cd "$(dirname "$0")" && PYTHONDONTWRITEBYTECODE=1 exec python3 -m unittest -q tools_test
