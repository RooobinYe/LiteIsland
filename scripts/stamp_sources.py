"""Gives every tracked file a modification time derived from its content (run by GitHub Actions).

A checkout stamps all files with the current time, so a restored build folder would look outdated
and be rebuilt. With these times, exactly the files that differ from the cached build do.
"""

import os
import subprocess

for entry in subprocess.check_output(["git", "ls-files", "-sz"]).split(b"\0")[:-1]:
    info, path = entry.split(b"\t", 1)
    blob = info.split()[1]
    seconds = 1_000_000_000 + int(blob[:7], 16)
    os.utime(path, (seconds, seconds), follow_symlinks=False)
