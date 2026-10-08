import json
import importlib.util
from pathlib import Path
import sys
import tempfile
import unittest

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'tools'))
from support.deathmatch_front_analysis import NativeMix, interpolated, peak_envelope

spec = importlib.util.spec_from_file_location('front_generator', ROOT / 'tools/generate-deathmatch-front.py')
assert spec is not None and spec.loader is not None
generator = importlib.util.module_from_spec(spec)
spec.loader.exec_module(generator)
spec = importlib.util.spec_from_file_location('front_analyzer', ROOT / 'tools/analyze-deathmatch-front.py')
assert spec is not None and spec.loader is not None
analyzer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(analyzer)

spec = importlib.util.spec_from_file_location('balance_generator', ROOT / 'tools/generate-deathmatch-front-balance.py')
assert spec is not None and spec.loader is not None
balance_generator = importlib.util.module_from_spec(spec)
spec.loader.exec_module(balance_generator)


class FrontalCalibrationTest(unittest.TestCase):
    def test_balance_boost_closes_only_measured_gap_and_caps_at_four_db(self):
        for measured, reference, expected in [(2, 3, 1), (3, 3, 0), (4, 3, 0), (-5, 3, 4), (2.99, 3, 0.01)]:
            self.assertEqual(balance_generator.boost_db(measured, reference), expected)
        with self.assertRaisesRegex(ValueError, 'Nonfinite'):
            balance_generator.boost_db(float('nan'), 3)

    def test_echo_dry_measurement_is_independent_of_recording_volume(self):
        rng = np.random.default_rng(5049)
        dry = rng.normal(size=(4096, 2))
        wet = dry + 0.5 * dry
        expected = 20 * np.log10(0.5)
        for scale in (0.01, 0.2, 1, 4):
            self.assertAlmostEqual(balance_generator.ratio(dry * scale, wet * scale), expected, places=10)
        with self.assertRaisesRegex(ValueError, 'Invalid'):
            balance_generator.ratio(dry, dry)

    def test_peak_envelope_preserves_signed_mix_at_every_nonnegative_gain(self):
        rng = np.random.default_rng(4197)
        for shape in [(1, 2), (100, 2), (8192, 2)]:
            for correlation in [-1, 0, 1]:
                dry = rng.normal(size=shape)
                echo = correlation * dry + rng.normal(size=shape)
                intercepts, slopes = peak_envelope(dry, echo)
                self.assertEqual(intercepts.max(), abs(dry).max())
                for gain in np.concatenate(([0], 10 ** (np.arange(-24, 24.1, 0.125) / 20))):
                    self.assertEqual(float(np.abs(dry + gain * echo).max()),
                                     float(np.max(intercepts + gain * slopes)))

    def test_calibration_grid_covers_near_wall_and_frontal_sector(self):
        grids = json.loads((ROOT / 'tools/support/deathmatch_front_grid.json').read_text())
        grid = grids['calibration']
        self.assertEqual(grid['headings'][0], -44)
        self.assertEqual(grid['headings'][-1], 44)
        self.assertLessEqual(max(np.diff(grid['headings'])), 5)
        near = [d for d in grid['distances'] if 0.35 <= d <= 1]
        self.assertEqual((near[0], near[-1]), (0.35, 1))
        self.assertLessEqual(max(np.diff(near)), 0.05 + 1e-10)
        self.assertTrue({0.36, 0.4}.issubset(near))
        self.assertTrue({-15, -10, 10, 15}.issubset(grid['headings']))
        self.assertFalse(set(grids['offgrid']['headings']) & set(grid['headings']))
        self.assertFalse(set(grids['offgrid']['distances']) & set(grid['distances']))

    def test_old_sparse_native_peak_matrix_is_rejected(self):
        distances = [0.1, 0.35, 0.5, 0.75, 1, 1.5, 2, 3, 4, 5, 6, 7, 8, 8.99, 9, 10, 11, 12]
        rows = [dict(distance=d, heading=h, strength_db=s)
                for d in distances for h in [-44, -30, 0, 30, 44] for s in [3, 6, 9, 12]]
        with self.assertRaisesRegex(AssertionError, 'Incomplete or duplicated'):
            analyzer.validate_peak_matrix(dict(peaks={'step1': rows}, sources={'step1': 'hash'}))

    def test_incomplete_candidate_peak_evidence_is_rejected(self):
        with self.assertRaisesRegex(AssertionError, 'Missing native peak assets'):
            analyzer.validate_peak_matrix(dict(peaks={}, sources={'step1': 'hash'}))
        with self.assertRaisesRegex(AssertionError, 'Incomplete or duplicated'):
            analyzer.validate_peak_matrix(dict(peaks={'step1': []}, sources={'step1': 'hash'}))

    def test_endpoint_shortcut_matches_every_direct_signed_mix(self):
        with tempfile.TemporaryDirectory() as directory:
            model = self.matrix(directory, 0)
            np.array([[1.0, 1.0]], '<f4').tofile(Path(directory) / 'direct.f32')
            for pose in model.poses:
                pose['dry'] = 'direct'
            for amplitude in [-1.0, -0.2, 0.2, 1.0]:
                model.signals.clear()
                model.responses.clear()
                model.compositions.clear()
                model.envelopes.clear()
                model.measured.clear()
                np.array([[amplitude, amplitude]], '<f4').tofile(Path(directory) / 'raised.f32')
                for index in range(97):
                    dry, echo, gains = model.components(0, 'raised')
                    peak = float(np.abs(dry + gains[index] * echo).max())
                    expected_failure = peak > max(0.99998, model.baseline(0, index)) + 1e-7
                    self.assertEqual(model.failure(-20, index) is not None, expected_failure)

    def test_dense_mix_cache_is_bounded_without_changing_results(self):
        with tempfile.TemporaryDirectory() as directory:
            model = self.matrix(directory, 2 / 48000)
            model.poses = [dict(model.poses[0]) for _ in range(64)]
            expected = model.peak(0, 'raised', 48)
            for index in range(len(model.poses)):
                self.assertEqual(model.peak(index, 'raised', 48), expected)
            self.assertEqual(len(model.compositions), 32)
            self.assertNotIn((0, 'raised'), model.compositions)
            model.measured.clear()
            self.assertEqual(model.peak(0, 'raised', 48), expected)

    def test_missing_or_duplicated_native_evidence_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            model = self.matrix(directory, 0)
            with self.assertRaisesRegex(ValueError, 'Incomplete or duplicated'):
                generator.verify_native(model, [], True)
            row = dict(distance=1, heading=0, strength_db=12)
            with self.assertRaisesRegex(ValueError, 'Incomplete or duplicated'):
                generator.verify_native(model, [row, row], True)

    def matrix(self, directory, delay):
        directory = Path(directory)
        np.array([0.5] + [0.0] * 7, '<f4').tofile(directory / 'step1.f32')
        np.array([[1.0, 1.0]], '<f4').tofile(directory / 'raised.f32')
        np.array([[0.1, 0.1]], '<f4').tofile(directory / 'physical.f32')
        pose = dict(distance=1, heading=0, dry='raised', physical='physical',
                    floors=['physical'] + ['raised'] * 70, late_cap=4,
                    configuration=dict(taps=[dict(delay=delay, gain=1, distance=1)]))
        (directory / 'poses.json').write_text(json.dumps(dict(
            poses=[[pose], [pose]], output_gain=1 / (0.65 * 0.48), cutoff_hz=1500)))
        return NativeMix(directory, 'step1', 0)

    def test_delayed_mix_not_sum_of_independent_maxima(self):
        with tempfile.TemporaryDirectory() as directory:
            model = self.matrix(directory, 2 / 48000)
            self.assertIsNone(model.failure(-20, 48))
            self.assertAlmostEqual(model.peak(0, 'raised', 48), 0.5 * 10 ** (6 / 20), places=6)
            self.assertIsNotNone(model.failure(-20, 96))
            self.assertIsNone(model.failure(-90, 96))

    def test_overlapping_peaks_are_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            model = self.matrix(directory, 0)
            self.assertIsNotNone(model.failure(-20, 48))
            self.assertAlmostEqual(model.peak(0, 'raised', 48), 0.5 + 0.5 * 10 ** (6 / 20), places=6)

    def test_interpolation_and_largest_safe_degree(self):
        model = object.__new__(NativeMix)
        model.failure = lambda floor, i: (dict(strength_db=i / 8) if floor > -20 - i / 4 else None)
        profile, rejected, repairs = model.profile()
        self.assertEqual(profile, [int(np.floor(-20 - i / 2)) for i in range(49)])
        self.assertTrue(rejected)
        self.assertEqual(repairs, [])
        self.assertEqual(interpolated(profile, 4.5), -29)
        self.assertEqual(interpolated(profile, 4.75), -30)

    def test_interpolation_itself_must_pass_the_guard(self):
        model = object.__new__(NativeMix)
        model.failure = lambda floor, i: (dict(strength_db=i / 8) if floor > (-20 if i % 2 == 0 else -30) else None)
        profile, _, repairs = model.profile()
        self.assertTrue(repairs)
        self.assertTrue(all(model.failure(interpolated(profile, i / 8), i) is None for i in range(97)))


if __name__ == '__main__':
    unittest.main()
