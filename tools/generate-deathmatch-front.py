"""Calibrate frontal elevation without attenuating the physical tap or strength setting."""
import argparse
from concurrent.futures import ProcessPoolExecutor
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess

from support.deathmatch_front_analysis import NativeMix, KNOTS

ROOT = Path(__file__).resolve().parents[1]

def verify_native(model, rows, raised):
    positions = {(p['distance'], p['heading']): i for i, p in enumerate(model.poses) if p['step'] == model.source_step}
    strengths = [12] if raised else [3, 6, 9, 12]
    expected = {(distance, heading, db) for distance, heading in positions for db in strengths}
    actual = {(r['distance'], r['heading'], r.get('strength_db', 12)) for r in rows}
    if actual != expected or len(rows) != len(expected):
        raise ValueError('Incomplete or duplicated native pose matrix')
    error = 0.0
    for row in rows:
        index = positions[row['distance'], row['heading']]
        db = row.get('strength_db', 12)
        if abs(row['requested_gain'] - 10 ** (db / 20)) > 1e-9:
            raise ValueError('Native strength mismatch')
        pose = model.poses[index]
        if pose['physical']:
            response = pose['floors'][-1] if raised else pose['physical']
            peak = model.peak(index, response, int(round(db * 8)))
        else:
            peak = abs(model.signal(pose['dry'], 0)[:model.length]).max()
        error = max(error, abs(float(peak) - row['peak']))
    if error > 0.00003:
        raise ValueError(f'Convolution disagrees with actual production native mix: {error}')
    return error


def calibrate(arguments):
    directory, asset, amount, expected_hash, baseline, raw = arguments
    if expected_hash != hashlib.sha256((ROOT / "Audio" / f"{asset}.opus").read_bytes()).hexdigest():
        raise ValueError(f"Stale source: {asset}")
    model = NativeMix(directory, asset, amount)
    errors = [verify_native(model, baseline, False), verify_native(model, raw, True)]
    profile, rejected, repairs = model.profile()
    row = dict(elevation_degrees=profile, source_sha256=expected_hash,
               native_peak_max_error=max(errors), rejected=rejected, interpolation_repairs=repairs,
               verification_cases=model.verification_cases(profile))
    print(f'{asset}: {profile}; native peak error {max(errors):.8f}', flush=True)
    return asset, row


def generate(directory, raw, baseline, workers=1):
    source = (ROOT / "lib/deathmatch/echo_compensation_data.rb").read_text(encoding="utf-8")
    amounts = {a: float(b) for a, b in re.findall(r"'([^']+)' => ([0-9.]+)", source)}

    hashes = json.loads((directory / "sources.json").read_text())
    raw_index = json.loads((raw / "index.json").read_text())
    base_index = json.loads((baseline / "index.json").read_text())
    if raw_index["sources"] != hashes or raw_index["options"]["mode"] != "raw":
        raise ValueError("Raw contrast must use the same sources and uncalibrated raised directions")
    if base_index['sources'] != hashes:
        raise ValueError('Baseline sources differ')
    lines = ["module GameRoomDeathmatch", "  module EchoFront", "    PROFILES = {"]
    rows = {}
    arguments = [(directory, asset, amount, hashes[asset], base_index['peaks'][asset], raw_index['peaks'][asset])
                 for asset, amount in amounts.items()]
    if workers == 1:
        results = map(calibrate, arguments)
    else:
        with ProcessPoolExecutor(max_workers=workers) as pool:
            results = list(pool.map(calibrate, arguments))
    for asset, row in results:
        lines.append(f"      '{asset}' => {row['elevation_degrees']}.freeze,")
        rows[asset] = row
    lines.extend(["    }.freeze", "  end", "end", ""])
    return "\n".join(lines), rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--directory", type=Path, required=True)
    parser.add_argument("--raw", type=Path, required=True)
    parser.add_argument("--baseline", type=Path, required=True)
    parser.add_argument("--ruby", default=os.environ.get("RUBY", "ruby"))
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--reuse-native", action="store_true")
    parser.add_argument("--workers", type=int, choices=range(1, 7), default=1)
    args = parser.parse_args()
    if not args.reuse_native:
        subprocess.run([args.ruby, str(ROOT / "tools/support/deathmatch_front_hrir.rb"), str(args.directory.resolve())], check=True, cwd=ROOT)
    text, rows = generate(args.directory, args.raw, args.baseline, args.workers)
    output = ROOT / "lib/deathmatch/echo_front_data.rb"
    if args.check:
        if output.read_bytes() != text.encode("utf-8"):
            raise SystemExit("Stale frontal calibration")
    else:
        output.write_bytes(text.encode("utf-8"))
    (args.directory / "calibration.json").write_text(json.dumps({"strengths_db": KNOTS.tolist(), "assets": rows}, indent=2), encoding="utf-8")
    print(f"{'Verified' if args.check else 'Generated'} {len(rows)} frontal profiles")


if __name__ == "__main__":
    main()
