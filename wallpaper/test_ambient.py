#!/usr/bin/env python3
"""Ambient audio gate and capture activation without MusicReactive."""
from __future__ import annotations

import asyncio
import test_audio_reactive  # offline bridge dependency stubs
from asciiwake_bridge import (
    AMBIENT_CLIENTS, MUSIC_CLIENTS, AmbientGate, apply_ambient_interest,
    audio_relevant, broadcast, cava_config,
)
from asciiwake_settings import DEFAULTS, _plasma_script


def main() -> int:
    for slot in range(1, 4):
        assert DEFAULTS[f"Ambient{slot}Effect"] == 0
        assert DEFAULTS[f"Ambient{slot}Amount"] < 0.2
    script = _plasma_script({"Ambient1Effect": 5, "Ambient1Amount": .2})
    assert 'd.writeConfig("Ambient1Effect",5);' in script

    MUSIC_CLIENTS.clear(); AMBIENT_CLIENTS.clear()
    try:
        assert not audio_relevant()
        ws = object()
        assert apply_ambient_interest(ws, True)
        assert audio_relevant(), "ambient must capture even with music disabled"
        assert apply_ambient_interest(ws, False) is True
        assert not audio_relevant()
    finally:
        MUSIC_CLIENTS.clear(); AMBIENT_CLIENTS.clear()
    assert "source={monitor}" in cava_config("{monitor}")
    assert "microphone" not in cava_config("sink.monitor")

    class FakeClient:
        def __init__(self) -> None:
            self.messages = []
        async def send(self, message: str) -> None:
            self.messages.append(message)

    am = FakeClient()
    AMBIENT_CLIENTS.clear(); MUSIC_CLIENTS.clear()
    AMBIENT_CLIENTS.add(am)
    try:
        asyncio.run(broadcast({"audio": {"ambientGate": 0.25}}, "music"))
        assert am.messages and '"ambientGate": 0.25' in am.messages[0], \
            "ambient-only clients must receive the audio gate"
    finally:
        AMBIENT_CLIENTS.clear(); MUSIC_CLIENTS.clear()

    gate = AmbientGate()
    assert gate.update(0.0, 0.0) > 0.9
    suppressed = gate.update(0.2, 0.033)
    assert suppressed < 0.4, "sound must rapidly fade ambient out"
    for i in range(1, 20):
        suppressed = gate.update(0.2, 0.033 + i / 30)
    assert suppressed == 0.0
    held = gate.update(0.0, 1.5)
    assert held < 0.05, "short silence must not immediately restore ambient"
    restored = held
    for i in range(150):
        restored = gate.update(0.0, 1.5 + i / 30)
    assert restored > 0.9, "sustained silence must smoothly restore ambient"
    print("ambient gate fades on sound/silence and activates capture without music OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
