"""Render native stereo A/B: four original steps towards a front wall, then four compensated steps."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import wave

import numpy as np

from support.deathmatch_echo_analysis import ROOT, RATE, decode

BANKS = (6, 7, 36, 16, 9, 4, 12)
DISTANCES = (3.0, 7 / 3, 5 / 3, 1.0)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "tmp/echo-floors-ab")
    parser.add_argument("--ruby", default=os.environ.get("RUBY", "ruby"))
    args = parser.parse_args()
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    entries = []
    for bank in BANKS:
        for variant in (1, 2):
            asset = f"deathmatch_step_{bank}_{variant}"
            directory = output / "pcm" / asset
            directory.mkdir(parents=True, exist_ok=True)
            pcm = directory / "input.f32"
            decode(ROOT / "Audio" / f"{asset}.opus").tofile(pcm)
            entries.append({"asset": asset, "input": str(pcm), "source": str(ROOT / "Audio" / f"{asset}.opus"), "output": str(directory), "step": variant - 1,
                            "scenes": [[f"front{index}", 1, distance] for index, distance in enumerate(DISTANCES)]})
    request = output / "request.json"
    request.write_text(json.dumps({"assets": entries, "gain": 10 ** (6 / 20), "native": True}), encoding="utf-8")
    result = subprocess.run([args.ruby, str(ROOT / "tools/support/deathmatch_echo_probe.rb"), str(request)], capture_output=True, text=True)
    if result.returncode:
        raise RuntimeError(f"Native A/B rendering failed:\n{result.stdout}\n{result.stderr}")
    metadata = json.loads(result.stdout)
    manifest = {"engine": "production EchoGeometry/EchoEffect, BASS decoder, native Steam Audio", "strength_db": 6,
                "host": os.environ.get("ELTEN_HOST_SOURCE"),
                "own_step_volume": 0.65 * 0.48, "distances_cells": DISTANCES, "files": []}
    for bank in BANKS:
        segments = []
        for mode in ("before", "after"):
            footsteps = []
            for index in range(4):
                variant = index % 2 + 1
                pcm = output / "pcm" / f"deathmatch_step_{bank}_{variant}" / f"front{index}-{mode}.f32"
                footstep = np.fromfile(pcm, dtype="<f4").reshape(-1, 2).astype(float) * 0.65 * 0.48
                if len(footstep) > RATE:
                    raise ValueError("A/B spacing must not truncate or overlap a step")
                footsteps.append(np.pad(footstep, ((0, RATE - len(footstep)), (0, 0))))
            segments.append(np.concatenate(footsteps))
        audio = np.concatenate([segments[0], np.zeros((RATE, 2)), segments[1]])
        peak = float(np.max(np.abs(audio)))
        if peak > 1:
            raise ValueError(f"A/B would clip for bank {bank}: {peak}; refusing silent normalization")
        if bank == 12 and not np.array_equal(*segments):
            raise AssertionError("Arena A/B must be bit-identical")
        path = output / f"floor-{bank:02d}-before-after.wav"
        with wave.open(str(path), "wb") as wav:
            wav.setnchannels(2)
            wav.setsampwidth(2)
            wav.setframerate(RATE)
            wav.writeframes(np.rint(audio * 32767).astype("<i2").tobytes())
        manifest["files"].append({"path": str(path), "peak": peak, "duration_seconds": len(audio) / RATE,
                                  "amounts": [metadata["amounts"][f"deathmatch_step_{bank}_{variant}"] for variant in (1, 2)]})
        print(f"{path}: peak {peak:.6f}")
    (output / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    (output / "README.txt").write_text(
        "Każdy plik: 4 kroki przed zmianą, 1 sekunda przerwy, te same 4 kroki po zmianie.\n"
        "Podejście do ściany z przodu: 3, 2⅓, 1⅔ i 1 pole. Odstęp między krokami: 1 sekunda.\n"
        "Siła echa +6 dB, rzeczywiste Steam Audio, zwykła głośność własnych kroków.\n"
        "Bez wyrównywania głośności i bez innych odgłosów. Plik floor-12 to niezmieniony wzorzec Arena.\n"
        "WAV 48 kHz, stereo, PCM 16-bit. Pliki wyłącznie do odsłuchu, nie do paczki gry.\n", encoding="utf-8")


if __name__ == "__main__":
    main()
