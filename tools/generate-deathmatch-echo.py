"""Regenerate asset-keyed wall-echo calibration. Requires Python/numpy and ffmpeg on PATH."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess

import numpy as np

from support.deathmatch_echo_analysis import (
    ROOT, CUTOFF_HZ, MAX_BOOST_DB, NEUTRAL_TOLERANCE_DB, REFERENCE_ASSETS,
    band_ratio, calibration, decode, noise_profile, noise_snr, peak_limited_amount,
)


def constrain_peaks(assets, samples, rows, directory, ruby):
    entries = []
    scenes = [["side1", 0, 1], ["side2", 0, 2], ["side4", 0, 4],
              ["front1", 1, 1], ["front3", 1, 3], ["front5_3", 1, 5 / 3], ["front7_3", 1, 7 / 3]]
    for asset, values in samples.items():
        output = directory / asset
        output.mkdir(parents=True, exist_ok=True)
        pcm = output / "input.f32"
        values.tofile(pcm)
        entries.append({"asset": asset, "input": str(pcm), "source": str(assets[asset].resolve()), "output": str(output),
                        "step": int(asset[-1]) - 1, "brightness": rows[asset]["amount"], "scenes": scenes})
    request = directory / "request.json"
    request.write_text(json.dumps({"assets": entries, "gain": 10 ** (12 / 20), "native": True}), encoding="utf-8")
    result = subprocess.run([ruby, str(ROOT / "tools/support/deathmatch_echo_probe.rb"), str(request)], capture_output=True, text=True)
    if result.returncode:
        raise RuntimeError(f"Native peak calibration failed:\n{result.stdout}\n{result.stderr}")
    configurations = json.loads(result.stdout)["scenes"]
    for asset in assets:
        row = rows[asset]
        amount = row["amount"]
        frames = []
        for scene in configurations[asset]:
            output = directory / asset
            dry = np.fromfile(output / f"{scene}-dry.f32", dtype="<f4").astype(float) * 0.65 * 0.48
            before = np.fromfile(output / f"{scene}-before.f32", dtype="<f4").astype(float) * 0.65 * 0.48
            after = np.fromfile(output / f"{scene}-after.f32", dtype="<f4").astype(float) * 0.65 * 0.48
            frames.append((np.pad(dry, (0, len(before) - len(dry))), before, after))
        baseline_peak = max(float(np.max(np.abs(before))) for _, before, _ in frames)
        limit = max(1.0, baseline_peak)
        allowed = min(peak_limited_amount(before, after, amount, limit) for _, before, after in frames)
        if allowed < amount:
            row["amount"] = max(0.0, np.floor((allowed - 1e-6) * 1e8) / 1e8)
            row["limiting_factor"] = "peak guard"
        row["requested_amount"] = amount
        ratio = row["amount"] / amount if amount else 0.0
        final = [before + (after - before) * ratio for _, before, after in frames]
        row["baseline_peak_12"] = baseline_peak
        row["peak_limit_12"] = limit
        row["peak_12"] = max(float(np.max(np.abs(values))) for values in final)
        row["peak_6"] = max(float(np.max(np.abs(dry + (values - dry) * 10 ** (-6 / 20)))) for (dry, _, _), values in zip(frames, final))
        row["noise_after_db"] = noise_snr(noise_profile(samples[asset]), row["amount"])
        frequencies = np.fft.rfftfreq(len(samples[asset]) + 4800, 1 / 48000)
        alpha = 1 - np.exp(-2 * np.pi * CUTOFF_HZ / 48000)
        response = 1 + row["amount"] * (1 - alpha / (1 - (1 - alpha) * np.exp(-2j * np.pi * frequencies / 48000))) ** 2
        filtered = np.fft.irfft(np.fft.rfft(samples[asset], n=len(samples[asset]) + 4800) * response, n=len(samples[asset]) + 4800)
        row["after"] = band_ratio(filtered) * float(np.square(filtered).sum() / np.square(samples[asset].astype(float)).sum())


def generate(audio, directory, ruby):
    assets = {path.stem: path for path in sorted(audio.glob("deathmatch_step*.opus"))}
    samples = {asset: decode(path) for asset, path in assets.items()}
    target = float(np.mean([band_ratio(samples[asset]) for asset in REFERENCE_ASSETS]))
    rows = {asset: calibration(values, target) for asset, values in samples.items()}
    constrain_peaks(assets, samples, rows, directory, ruby)
    lines = [
        "module GameRoomDeathmatch", "  module EchoCompensation",
        f"    CUTOFF_HZ = {CUTOFF_HZ}", f"    MAX_BOOST_DB = {MAX_BOOST_DB}",
        f"    NEUTRAL_TOLERANCE_DB = {NEUTRAL_TOLERANCE_DB}",
        f"    REFERENCE_BAND_RATIO = {target:.12f}", "    AMOUNTS = {",
    ]
    lines.extend(f"      '{asset}' => {row['amount']:.8f}," for asset, row in rows.items())
    lines.extend(["    }.freeze", "    SOURCE_SHA256 = {"])
    lines.extend(f"      '{asset}' => '{hashlib.sha256(path.read_bytes()).hexdigest()}'," for asset, path in assets.items())
    lines.extend(["    }.freeze", "  end", "end", ""])
    return "\n".join(lines), rows, target


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--audio", type=Path, default=ROOT / "Audio")
    parser.add_argument("--output", type=Path, default=ROOT / "lib/deathmatch/echo_compensation_data.rb")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--report", type=Path, default=ROOT / "tmp/echo-floors/calibration.json")
    parser.add_argument("--ruby", default=os.environ.get("RUBY", "ruby"))
    parser.add_argument("--native-output", type=Path, default=ROOT / "tmp/echo-floors/calibration-native")
    args = parser.parse_args()
    text, rows, target = generate(args.audio, args.native_output.resolve(), args.ruby)
    data = text.encode("utf-8")
    if args.check:
        if not args.output.is_file() or args.output.read_bytes() != data:
            raise SystemExit(f"Stale echo calibration: {args.output}; run py tools/generate-deathmatch-echo.py")
    else:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_bytes(data)
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps({"target_ratio": target, "assets": rows}, indent=2) + "\n", encoding="utf-8")
    for asset, row in rows.items():
        print(f"{asset:30s} bound {20*np.log10(1+row['amount']):5.2f} dB; cue {10*np.log10(row['before']):6.2f} -> {10*np.log10(row['after']):6.2f} dB; noise {row['noise_after_db']:.2f} dB; peak12 {row['peak_12']:.6f}; peak6 {row['peak_6']:.6f}; {row['limiting_factor']}")
    print(f"{'Verified' if args.check else 'Generated'} {len(rows)} assets; target {10*np.log10(target):.2f} dB, neutral tolerance {NEUTRAL_TOLERANCE_DB} dB")


if __name__ == "__main__":
    main()
