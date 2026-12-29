"""Prints how many milliseconds an ordinary action takes in the repo it is given."""

import json, statistics, subprocess, sys, time
payload = json.dumps({"session_id": "fast", "cwd": sys.argv[1], "tool_name": "Bash",
                      "tool_input": {"command": "cd src && git add -A && git commit -m \"$(cat <<'EOF'\nIt's done\nEOF\n)\" && git push -u origin work"}})
times = []
for _ in range(15):
    start = time.perf_counter()
    subprocess.run([sys.argv[1] + "/.agentize/guard", "hook", "claude", "action"], input=payload, text=True, capture_output=True, cwd=sys.argv[1])
    times.append((time.perf_counter() - start) * 1000)
print(round(statistics.median(times)))
