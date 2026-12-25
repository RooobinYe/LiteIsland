"""Edge-case and latency checks for the built liteisland-bridge binary (run by verify.sh)."""

import json
import os
import socket
import subprocess
import sys
import tempfile
import time

BUDGET_MS = 50.0
# Callers that never close stdin hit the bridge's 250 ms safety net instead.
HELD_OPEN_STDIN_MS = 350.0

bridge = sys.argv[1]


def run(name, agent, event, payload, socket_path, quiet=False):
    # Always pass --socket, so verification never feeds events to a running LiteIsland.
    command = [bridge, "--agent", agent, "--event", event, "--socket", socket_path]
    start = time.perf_counter()
    result = subprocess.run(command, input=payload, capture_output=True, timeout=2)
    ms = (time.perf_counter() - start) * 1000.0
    assert result.returncode == 0, f"{name}: expected exit 0, got {result.returncode}"
    assert not result.stdout and not result.stderr, f"{name}: bridge must not print anything"
    assert ms < BUDGET_MS, f"{name}: latency {ms:.1f}ms exceeded {BUDGET_MS:.0f}ms budget"
    if not quiet:
        print(f"  PASS {name:26s} exit=0  {ms:5.1f} ms")
    return ms


def listen(path, backlog):
    server = socket.socket(socket.AF_UNIX)
    server.bind(path)
    server.listen(backlog)
    server.settimeout(2)
    return server


def check_unreachable(missing):
    # Warm one invocation to exclude first-exec dyld cache cold hit from the per-call budget.
    subprocess.run([bridge, "--socket", missing], input=b"{}", check=True, timeout=2)
    run("missing-socket-valid-json", "codex", "Stop", b'{"session_id":"s1"}', missing)
    run("empty-stdin", "claude", "Stop", b"", missing)
    run("malformed-json", "antigravity", "Stop", b"{not-json", missing)
    run("oversized-512kb", "pi", "turn_end", b"x" * (512 * 1024), missing)
    run("unknown-agent", "unknown", "Stop", b"{}", missing)


def check_hung_server(path):
    """A server that listens but never accepts, i.e. a hung app."""
    server = listen(path, 1)
    payload = json.dumps({"text": "x" * (200 * 1024)}).encode()
    for attempt in range(1, 5):  # Fills the backlog, then overflows it.
        run(f"hung-server-200kb-{attempt}", "claude", "Stop", payload, path)
    server.close()


def check_rapid_sequence(path, count=50):
    """Rapid sequential hooks arrive complete, in order, and within budget."""
    server = listen(path, 128)
    expected = [f"E{index}" for index in range(count)]
    worst = max(run(event, "claude", event, b"{}", path, quiet=True) for event in expected)
    received = []
    for _ in expected:
        connection, _ = server.accept()
        with connection, connection.makefile("rb") as stream:
            received.append(json.loads(stream.read())["eventName"])
    server.close()
    assert received == expected, f"rapid-sequence: lost or reordered events: {received}"
    print(f"  PASS {f'rapid-sequence-x{count}':26s} exit=0  {worst:5.1f} ms (worst)")


def check_held_open_stdin(missing):
    start = time.perf_counter()
    process = subprocess.Popen(
        [bridge, "--agent", "claude", "--event", "Stop", "--socket", missing],
        stdin=subprocess.PIPE,
    )
    code = process.wait(timeout=2)
    ms = (time.perf_counter() - start) * 1000.0
    process.stdin.close()
    assert code == 0, f"held-open-stdin: expected exit 0, got {code}"
    assert ms < HELD_OPEN_STDIN_MS, f"held-open-stdin: took {ms:.1f}ms"
    print(f"  PASS {'held-open-stdin':26s} exit=0  {ms:5.1f} ms (safety net)")


with tempfile.TemporaryDirectory(prefix="li-") as directory:
    missing_path = os.path.join(directory, "missing.sock")
    check_unreachable(missing_path)
    check_hung_server(os.path.join(directory, "hung.sock"))
    check_rapid_sequence(os.path.join(directory, "live.sock"))
    check_held_open_stdin(missing_path)
