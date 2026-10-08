"""Render production EchoEffect with identity HRTF; measure spectral cue energy, not perception."""
import argparse
import json
import os
from pathlib import Path
import subprocess

import numpy as np

from support.deathmatch_echo_analysis import (
    ROOT, NEUTRAL_TOLERANCE_DB, REFERENCE_ASSETS, band_ratio, decode, metric, spectrum,
)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "tmp/echo-floors")
    parser.add_argument("--ruby", default=os.environ.get("RUBY", "ruby"))
    parser.add_argument("--native", action="store_true", help="Use actual Steam Audio; requires ELTEN_ROOT and ELTEN_HOST_SOURCE")
    parser.add_argument("--strength", type=float, choices=(0, 3, 6, 9, 12), default=6)
    parser.add_argument("--calibration", type=Path, default=ROOT / "tmp/echo-floors/calibration.json")
    args = parser.parse_args()
    args.output = args.output.resolve()
    args.output.mkdir(parents=True, exist_ok=True)
    entries, spectra = [], {}
    gain = 10 ** (args.strength / 20)
    scenes = [["side1", 0, 1], ["side2", 0, 2], ["side4", 0, 4], ["front1", 1, 1], ["front3", 1, 3]]
    if args.native:
        scenes.extend([["front5_3", 1, 5 / 3], ["front7_3", 1, 7 / 3]])
    for path in sorted((ROOT / "Audio").glob("deathmatch_step*.opus")):
        samples = decode(path)
        directory = args.output / path.stem
        directory.mkdir(exist_ok=True)
        pcm = directory / "input.f32"
        samples.tofile(pcm)
        entries.append({"asset": path.stem, "input": str(pcm), "source": str(path), "output": str(directory), "step": int(path.stem[-1]) - 1, "scenes": scenes})
        frequencies, power = spectrum(samples)
        spectra[path.stem] = {
            "centroid_hz": float((frequencies * power).sum() / power.sum()),
            "above_2khz_percent": float(100 * power[frequencies >= 2000].sum() / power.sum()),
            "cue_band_percent": 100 * band_ratio(samples),
            "broad_band_percent": 100 * band_ratio(samples, (500, 6000)),
        }
    request = args.output / "request.json"
    request.write_text(json.dumps({"assets": entries, "gain": gain, "native": args.native}), encoding="utf-8")
    result = subprocess.run([args.ruby, str(ROOT / "tools/support/deathmatch_echo_probe.rb"), str(request)], check=True, capture_output=True, text=True)
    metadata = json.loads(result.stdout)
    configurations = metadata["scenes"]
    calibration = json.loads(args.calibration.read_text(encoding="utf-8"))["assets"]
    reference_ratio = float(np.mean([spectra[asset]["cue_band_percent"] / 100 for asset in REFERENCE_ASSETS]))
    report = {"metric": "echo energy at 2000-6000 Hz / full-band dry energy, dB", "native": args.native, "strength_db": args.strength,
              "decoder": "BASS" if args.native else "ffmpeg", "host": os.environ.get("ELTEN_HOST_SOURCE") if args.native else None,
              "reference_ratio": reference_ratio, "neutral_tolerance_db": NEUTRAL_TOLERANCE_DB,
              "render_tolerance_db": 0.1, "assets": {}, "failures": []}
    print(report["metric"])
    print("asset: before / after in " + ", ".join(scene[0] for scene in scenes))
    for entry in entries:
        asset, directory = entry["asset"], Path(entry["output"])
        if calibration[asset]["amount"] != metadata["amounts"][asset]:
            raise AssertionError(f"Stale calibration report: {asset}")
        row = dict(spectra[asset], scenes={})
        row["calibration"] = calibration[asset]
        limited = calibration[asset]["limiting_factor"] != "target reached"
        for scene, configuration in configurations[asset].items():
            dry_stereo = np.fromfile(directory / f"{scene}-dry.f32", dtype="<f4").reshape(-1, 2).astype(float)
            before_stereo = np.fromfile(directory / f"{scene}-before.f32", dtype="<f4").reshape(-1, 2).astype(float)
            after_stereo = np.fromfile(directory / f"{scene}-after.f32", dtype="<f4").reshape(-1, 2).astype(float)
            dry, before, after = dry_stereo[:, 0], before_stereo[:, 0], after_stereo[:, 0]
            taps = configuration["taps"]
            if len(taps) != 1:
                raise AssertionError(f"{scene}: expected one production reflection, got {taps}")
            target_db = 10 * np.log10(reference_ratio) + 20 * np.log10(gain * taps[0]["gain"])
            values = {"before_db": metric(dry, before), "after_db": metric(dry, after),
                      "before_broad_db": metric(dry, before, (500, 6000)),
                      "after_broad_db": metric(dry, after, (500, 6000)),
                      "target_db": float(target_db), "taps": taps,
                      "before_peak_at_own_volume": float(np.max(np.abs(before_stereo)) * 0.65 * 0.48),
                      "after_peak_at_own_volume": float(np.max(np.abs(after_stereo)) * 0.65 * 0.48)}
            row["scenes"][scene] = values
            if not args.native and not limited and values["after_db"] < target_db - NEUTRAL_TOLERANCE_DB - 0.1:
                report["failures"].append(f"{asset}/{scene}: below cue floor")
            if not args.native and not limited and values["before_db"] < target_db - NEUTRAL_TOLERANCE_DB - 0.1 and abs(values["after_db"] - target_db) > 0.1:
                report["failures"].append(f"{asset}/{scene}: compensated cue misses target")
            if metadata["amounts"][asset] == 0 and (directory / f"{scene}-before.f32").read_bytes() != (directory / f"{scene}-after.f32").read_bytes():
                report["failures"].append(f"{asset}/{scene}: neutral reference changed")
        if args.native and args.strength == 12 and metadata["amounts"][asset] > 0:
            peak = max(scene["after_peak_at_own_volume"] for scene in row["scenes"].values())
            limit = max(1.0, max(scene["before_peak_at_own_volume"] for scene in row["scenes"].values()))
            if peak > limit:
                report["failures"].append(f"{asset}: peak guard {peak:.6f} > {limit:.6f}")
        if metadata["amounts"][asset] > 0 and calibration[asset]["noise_after_db"] < 12:
            report["failures"].append(f"{asset}: body/noise margin below 12 dB")
        report["assets"][asset] = row
        values = "  ".join(f"{scene['before_db']:7.2f} / {scene['after_db']:7.2f}" for scene in row["scenes"].values())
        print(f"{asset:30s} {values}")
    scene_values = [scene for row in report["assets"].values() for scene in row["scenes"].values()]
    report["max_before_peak"] = max(scene["before_peak_at_own_volume"] for scene in scene_values)
    report["max_after_peak"] = max(scene["after_peak_at_own_volume"] for scene in scene_values)
    report["peak_guard"] = "Each compensated asset <= max(1, own baseline peak); neutral assets byte-identical"
    (args.output / "report.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    if report["failures"]:
        raise SystemExit("\n".join(report["failures"]))
    print(f"PASS {len(entries)} assets x {len(scenes)} scenes; reference PCM unchanged; identity cue floor or native peak guard checked")


if __name__ == "__main__":
    main()
