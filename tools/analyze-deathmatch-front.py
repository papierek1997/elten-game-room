"""Measure native approach renders and prepare unnormalised before/after listening files."""
import argparse
import csv
import hashlib
import json
from pathlib import Path
import wave

import numpy as np

BANDS = [(250, 1000), (1000, 4000), (2000, 8000)]
DISTANCES = [6, 4, 3, 2, 1.5, 1]
MIX = 0.65 * 0.48


def energies(signal):
    size = max(131072, 1 << (len(signal) - 1).bit_length())
    spectrum = np.fft.rfft(signal, n=size, axis=0)
    frequencies = np.fft.rfftfreq(size, 1 / 48000)
    return np.array([np.square(np.abs(spectrum[(frequencies >= lo) & (frequencies < hi)])).sum()
                     for lo, hi in BANDS])


def read_pair(directory, case):
    dry = np.fromfile(directory / f"{case}-dry.f32", "<f4").reshape(-1, 2).astype(float)
    wet = np.fromfile(directory / f"{case}-wet.f32", "<f4").reshape(-1, 2).astype(float)
    dry = np.pad(dry, ((0, len(wet) - len(dry)), (0, 0)))
    return dry, wet


def measure(root):
    result = {}
    for directory in sorted(root.glob("deathmatch_step*")):
        rows = []
        for distance in DISTANCES:
            dry, wet = read_pair(directory, str(distance))
            echo = wet - dry
            rows.append({"distance": distance, "echo_energy": energies(echo).tolist(),
                         "dry_energy": energies(dry).tolist(), "wet_energy": energies(wet).tolist(),
                         "peak": float(np.abs(wet).max()) * MIX})
        reference = np.array(rows[0]["echo_energy"])
        for row in rows:
            row["contrast_db"] = (10 * np.log10(np.array(row["echo_energy"]) / reference)).tolist()
            row["echo_to_dry_db"] = (10 * np.log10(np.array(row["echo_energy"]) / row["dry_energy"])).tolist()
        result[directory.name] = rows
    return result


def listening(root, destination):
    buffer = np.zeros((int(22 * 48000), 2))
    events = []
    for section, (bank, scene) in enumerate(((12, "rtr_arena"), (6, "rtr_clocktower"), (36, "synthetic"))):
        for index, distance in enumerate(DISTANCES):
            asset = f"deathmatch_step_{bank}_{index % 2 + 1}"
            case = str(distance) if scene == "synthetic" else f"{scene}-{distance}"
            dry, wet = read_pair(root / asset, case)
            start = int((0.5 + section * 7.5 + index) * 48000)
            end = start + len(wet)
            if end > len(buffer) or (index < 5 and len(wet) > 48000):
                raise AssertionError("Listening event overlaps the next step")
            buffer[start:end] = wet * MIX
            events.append({"bank": bank, "asset": asset, "scene": scene, "distance": distance,
                           "start_sample": start, "end_sample": end,
                           "dry_energy": energies(dry).tolist(), "echo_energy": energies(wet - dry).tolist()})
    peak = float(np.abs(buffer).max())
    if peak >= 1:
        raise AssertionError("Listening buffer clips; never normalise it to hide the failure")
    expected = np.rint(buffer * 32767).astype("<i2").tobytes()
    with wave.open(str(destination), "wb") as stream:
        stream.setnchannels(2)
        stream.setsampwidth(2)
        stream.setframerate(48000)
        stream.writeframes(expected)
    with wave.open(str(destination), "rb") as stream:
        delivered = stream.readframes(stream.getnframes())
    if delivered != expected:
        raise AssertionError("WAV roundtrip differs")
    pcm = np.frombuffer(delivered, "<i2").reshape(-1, 2).astype(float) / 32767
    for event in events:
        event["delivered_band_energy"] = energies(pcm[event["start_sample"]:event["end_sample"]]).tolist()
    return {"peak": peak, "duration_seconds": len(buffer) / 48000, "events": events,
            "sha256": hashlib.sha256(destination.read_bytes()).hexdigest()}


def validate_peak_matrix(index):
    grid = json.loads((Path(__file__).parent / 'support/deathmatch_front_grid.json').read_text())['calibration']
    expected = {(d, h, s) for d in grid['distances'] for h in grid['headings'] for s in [3, 6, 9, 12]}
    if index['peaks'].keys() != index['sources'].keys():
        raise AssertionError('Missing native peak assets')
    for rows in index['peaks'].values():
        actual = {(r['distance'], r['heading'], r['strength_db']) for r in rows}
        if actual != expected or len(rows) != len(expected):
            raise AssertionError('Incomplete or duplicated native peak matrix')


def compare(before, after, output):
    output.mkdir(parents=True, exist_ok=True)
    old, new = measure(before), measure(after)
    bindex = json.loads((before / "index.json").read_text())
    aindex = json.loads((after / "index.json").read_text())
    for index in (bindex, aindex):
        validate_peak_matrix(index)
    if any(aindex[key] != bindex[key] for key in ('host', 'dll_root')):
        raise AssertionError('Native host mismatch')
    if old.keys() != new.keys() or aindex["sources"] != bindex["sources"]:
        raise AssertionError("Asset mismatch")
    controls = dry_count = 0
    for row in bindex["rows"] + aindex["rows"]:
        if abs(row["rendered"]["requested_gain"] - 10 ** (6 / 20)) > 1e-9:
            raise AssertionError("Approach was not rendered at +6 dB")
    for row in aindex["rows"]:
        asset, case = row["asset"], row["case"]
        for part in ("dry", "wet"):
            if part == "wet" and case not in ("left", "right", "corridor", "end", "open"):
                continue
            relative = Path(asset) / f"{case}-{part}.f32"
            if (before / relative).read_bytes() != (after / relative).read_bytes():
                raise AssertionError(f"Unchanged control differs: {relative}")
            dry_count += part == "dry"
            controls += part == "wet"
    arena = np.mean([new[f"deathmatch_step_12_{v}"][-1]["contrast_db"] for v in (1, 2)], axis=0)
    errors = {asset: float(np.abs(np.array(rows[-1]["contrast_db"]) - arena).max()) for asset, rows in new.items()}
    failures = []
    contrast_exceptions = {}
    for asset, error in errors.items():
        if error > 3:
            floor = aindex['frontal_profiles'][asset][round(6 / aindex['frontal_strength_step_db'])]
            if floor < -20:
                contrast_exceptions[asset] = dict(error_db=error, floor_at_6_db=floor)
            else:
                failures.append(f"{asset}: contrast differs from Arena by {error:.3f} dB")
    old_peaks = bindex["peaks"]
    changed_peaks = []
    existing_clips = []
    pose_count = 0
    for asset, rows in aindex["peaks"].items():
        for previous, row in zip(old_peaks[asset], rows, strict=True):
            strength = row['strength_db']
            if any(abs(p["requested_gain"] - 10 ** (strength / 20)) > 1e-9 for p in (previous, row)):
                raise AssertionError("Peak sweep strength differs")
            if (row["distance"], row["heading"], strength) != (previous["distance"], previous["heading"], previous['strength_db']):
                raise AssertionError("Peak poses differ")
            old_gains, new_gains = previous['effective_gains'], row['effective_gains']
            if len(old_gains) != len(new_gains) or any(b < a - 1e-9 or b > a * 10 ** (4 / 20) + 1e-9
                                                     for a, b in zip(old_gains, new_gains)):
                failures.append(f'{asset}: gain below physical floor or above +4 dB at {row}')
            pose_count += 1
            if row['peak'] > max(1, previous['peak']) + 1e-6:
                failures.append(f"{asset}: new/worsened clipping at {row}; baseline {previous['peak']}")
            if row['peak'] > 1:
                existing_clips.append(dict(asset=asset, before=previous['peak'], **row))
            if row["changed"]:
                changed_peaks.append(row["peak"])
            elif row["peak"] != previous["peak"]:
                failures.append(f"{asset}: unchanged peak changed at {row}")
    with (output / "approach-contrast.csv").open("w", newline="", encoding="utf-8") as stream:
        writer = csv.writer(stream)
        writer.writerow(["asset", "distance_cells"] + [f"{mode}_{lo}_{hi}_db" for mode in ("before", "after") for lo, hi in BANDS])
        for asset in old:
            for b, a in zip(old[asset], new[asset], strict=True):
                writer.writerow([asset, a["distance"], *b["contrast_db"], *a["contrast_db"]])
    report = {"before": old, "after": new, "arena_contrast_db": arena.tolist(), "max_error_db": max(errors.values()),
              "dry_identical": dry_count, "controls_identical": controls, "failures": failures,
              "contrast_exceptions": contrast_exceptions, "existing_clips": existing_clips,
              "native_peak_poses": pose_count, "changed_peak_poses": len(changed_peaks),
              "max_changed_peak": max(changed_peaks, default=None),
              "near_zero_before": [asset for asset, rows in old.items() if min(rows[-1]["contrast_db"]) < 1]}
    report["listening"] = {mode: listening(root, output / f"front-wall-{mode}.wav")
                           for mode, root in (("before", before), ("after", after))}
    (output / "approach-report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps({k: v for k, v in report.items() if k not in ("before", "after", "listening", "existing_clips")}, indent=2))
    if failures:
        raise SystemExit(1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--raw", type=Path)
    parser.add_argument("--before", type=Path)
    parser.add_argument("--after", type=Path)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    if args.raw:
        (args.raw / "contrast.json").write_text(json.dumps(measure(args.raw), indent=2), encoding="utf-8")
    else:
        if not all((args.before, args.after, args.output)):
            parser.error("Pass --raw or all of --before/--after/--output")
        compare(args.before, args.after, args.output)


if __name__ == "__main__":
    main()
