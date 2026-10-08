"""Balance normal frontal echo/dry energy against Arena using measured native PCM."""
import argparse
import hashlib
import importlib.util
import json
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('front_analysis', ROOT / 'tools/analyze-deathmatch-front.py')
assert spec is not None and spec.loader is not None
analysis = importlib.util.module_from_spec(spec)
spec.loader.exec_module(analysis)


def ratio(dry, wet):
    size = max(131072, 1 << (len(wet) - 1).bit_length())
    frequencies = np.fft.rfftfreq(size, 1 / 48000)
    band = (frequencies >= 250) & (frequencies < 8000)
    powers = [float(np.square(np.abs(np.fft.rfft(s, n=size, axis=0)[band])).sum()) for s in (dry, wet - dry)]
    if min(powers) <= 0 or not np.isfinite(powers).all():
        raise ValueError('Invalid echo/dry energy')
    return float(10 * np.log10(powers[1] / powers[0]))


def boost_db(measured, reference):
    if not np.isfinite([measured, reference]).all():
        raise ValueError('Nonfinite balance measurement')
    return round(min(4.0, max(0.0, reference - measured)), 6)


def generate(directory):
    index = json.loads((directory / 'index.json').read_text())
    if not index['unboosted'] or index['strength_db'] != 6:
        raise ValueError('Expected unboosted normal directions at +6 dB')
    sources = {p.stem: hashlib.sha256(p.read_bytes()).hexdigest() for p in (ROOT / 'Audio').glob('deathmatch_step*.opus')}
    if index['sources'] != sources:
        raise ValueError('Missing or stale native sources')
    expected = {(a, d, s) for a in sources for d in [6, 4, 3, 2, 1.5, 1] for s in (0, 1)}
    actual = {(r['asset'], r['distance'], r['step']) for r in index['rows']}
    if actual != expected or len(index['rows']) != len(expected):
        raise ValueError('Incomplete or duplicated native approach matrix')
    near = {}
    for asset in sources:
        values = [ratio(*analysis.read_pair(directory / asset, f'{d}-{s}')) for d in (1, 2) for s in (0, 1)]
        near[asset] = dict(ratios_db=values, mean_db=float(np.mean(values)))
    reference = float(np.mean([near[f'deathmatch_step_12_{v}']['mean_db'] for v in (1, 2)]))
    for asset, row in near.items():
        row['gap_db'] = reference - row['mean_db']
        row['boost_db'] = boost_db(row['mean_db'], reference)
    lines = ['module GameRoomDeathmatch', '  module EchoFront', '    BOOST_DB = {']
    lines.extend(f"      '{asset}' => {near[asset]['boost_db']:.6f}," for asset in sorted(sources))
    lines.extend(['    }.freeze', '  end', 'end', ''])
    report = dict(reference_db=reference, band_hz=[250, 8000], distances=[1, 2], strength_db=6,
                  reference='Mean echo/dry dB across both Arena recordings, both feet and both distances',
                  sources=sources, assets=near)
    return '\n'.join(lines), report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--directory', type=Path, required=True)
    parser.add_argument('--output', type=Path, default=ROOT / 'lib/deathmatch/echo_front_balance_data.rb')
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    text, report = generate(args.directory)
    if args.check:
        if args.output.read_bytes() != text.encode('utf-8'):
            raise SystemExit('Stale frontal balance calibration')
    else:
        args.output.write_bytes(text.encode('utf-8'))
    (args.directory / 'balance.json').write_text(json.dumps(report, indent=2), encoding='utf-8')
    print(json.dumps(report, indent=2))


if __name__ == '__main__':
    main()
