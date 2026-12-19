#!/usr/bin/env python3
"""Origin gate, private state file, and converter timeout."""
from __future__ import annotations

import asyncio
import os
import stat
import tempfile
from pathlib import Path

from bridge_guard import RateGate, origin_rejected, run_group, write_private_json


class Headers(dict):
    def get(self, key, default=None):
        return super().get(key, default)


def test_origin() -> None:
    assert origin_rejected(Headers()) == ""
    assert origin_rejected(Headers({"Origin": ""})) == ""
    assert origin_rejected(Headers({"Origin": "https://evil.example"}))
    assert origin_rejected(Headers({"Origin": "http://127.0.0.1:8765"}))


def test_state_symlink() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        target = root / "victim"
        target.write_text("keep", encoding="utf-8")
        link = root / "state.json"
        link.symlink_to(target)
        try:
            write_private_json(link, '{"hash": "x"}')
        except OSError:
            pass
        else:
            raise AssertionError("symlink state write was accepted")
        assert target.read_text(encoding="utf-8") == "keep"
        regular = root / "ok.json"
        write_private_json(regular, '{"hash": "x"}')
        mode = stat.S_IMODE(regular.stat().st_mode)
        assert mode == 0o600
        assert regular.read_text(encoding="utf-8") == '{"hash": "x"}'


def test_rate_gate() -> None:
    gate = RateGate(2)
    assert gate.allow(1.0) and gate.allow(1.1)
    assert gate.allow(1.2) is False
    assert gate.allow(2.2) is True


def test_kill_group() -> None:
    import subprocess
    try:
        run_group(["sleep", "30"], 0.2)
    except subprocess.TimeoutExpired:
        return
    raise AssertionError("sleep was not killed")


def test_handshake_sends_nothing() -> None:
    import websockets
    from websockets.asyncio.server import serve

    started = {"handler": False}

    async def handler(ws):
        started["handler"] = True
        await ws.send("secret")

    async def process(connection, request):
        reason = origin_rejected(request.headers)
        if reason:
            return connection.respond(403, reason)
        return None

    async def run():
        server = await serve(handler, "127.0.0.1", 0, process_request=process)
        port = server.sockets[0].getsockname()[1]
        try:
            try:
                await websockets.connect(
                    f"ws://127.0.0.1:{port}",
                    additional_headers={"Origin": "https://evil.example"})
            except Exception:
                pass
            assert started["handler"] is False
            async with websockets.connect(f"ws://127.0.0.1:{port}") as ws:
                assert await ws.recv() == "secret"
            assert started["handler"] is True
        finally:
            server.close()
            await server.wait_closed()

    asyncio.run(run())


def main() -> int:
    test_origin()
    test_state_symlink()
    test_rate_gate()
    test_kill_group()
    test_handshake_sends_nothing()
    print("bridge origin, private state, rate gate and process-group kill OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
