"""Send a Python file to the running Blender (Blender Lab MCP add-on, port 9876).

WARNING: with Blender 5.4.0 alpha, running the model builders this way crashed
the live Blender (a depsgraph crash during export). Build models headless
(`Blender -b --factory-startup -P script.py -- args`) and use this only for
small, read-only queries or for importing finished GLBs to look at them.

Usage: python3 tool/blender/bl.py script.py [--arg value ...]
The script runs inside Blender with `ARGS` (list of strings) defined and may set
`result = {...}` to return JSON. Prints the add-on's JSON response.
Headless alternative: Blender -b -P script.py -- [args]
"""
import json
import os
import socket
import sys

HOST, PORT = "127.0.0.1", 9876


def run(code: str, timeout: float = 600) -> dict:
    with socket.create_connection((HOST, PORT), timeout=timeout) as s:
        s.sendall((json.dumps({"type": "execute", "code": code, "strict_json": False}) + "\0").encode())
        buf = b""
        while not buf.endswith(b"\0"):
            chunk = s.recv(65536)
            if not chunk:
                break
            buf += chunk
    return json.loads(buf.rstrip(b"\0").decode())


if __name__ == "__main__":
    path, args = sys.argv[1], sys.argv[2:]
    with open(path, encoding="utf-8") as f:
        source = f.read()
    code = f"ARGS = {args!r}\n__file__ = {os.path.abspath(path)!r}\n" + source
    out = run(code)
    print(json.dumps(out, indent=2, ensure_ascii=False))
    sys.exit(0 if out.get("status") == "ok" else 1)
