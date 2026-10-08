import sys
import unittest
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[2]))
from tools.support.deathmatch_echo_analysis import (
    MIN_BODY_NOISE_DB, calibration, noise_limited_amount, noise_profile, noise_snr, peak_limited_amount,
)


class CalibrationGuardsTest(unittest.TestCase):
    def test_noise_guard_rejects_an_already_noisy_body(self):
        profile = {"body": np.array([4.0, 0.0, 4.0]), "noise": np.array([1.0, 0.0, 1.0])}
        self.assertEqual(noise_limited_amount(profile, 20), 0)

    def test_noise_guard_finds_first_crossing(self):
        profile = {"body": np.array([100.0, 0.0, 0.0]), "noise": np.array([1.0, 0.0, 1.0])}
        amount = noise_limited_amount(profile, 20)
        self.assertGreater(amount, 0)
        self.assertLess(amount, 20)
        self.assertAlmostEqual(noise_snr(profile, amount), MIN_BODY_NOISE_DB)
        self.assertLess(noise_snr(profile, amount + 0.01), MIN_BODY_NOISE_DB)

    def test_safe_noise_margin_does_not_reduce_boost(self):
        profile = {"body": np.array([100.0, 200.0, 100.0]), "noise": np.array([1.0, 2.0, 1.0])}
        self.assertEqual(noise_limited_amount(profile, 20), 20)

    def test_peak_guard_checks_both_signs_and_all_samples(self):
        before = np.array([0.8, -0.5, 0.1])
        proposed = np.array([0.9, -1.5, 2.1])
        amount = peak_limited_amount(before, proposed, 10, 1)
        self.assertAlmostEqual(amount, 4.5)
        self.assertLessEqual(np.max(np.abs(before + (proposed - before) * amount / 10)), 1)

    def test_preexisting_clipping_never_authorizes_a_higher_peak(self):
        before = np.array([1.4, -0.1])
        self.assertEqual(peak_limited_amount(before, np.array([1.5, 0]), 10, 1.4), 0)
        self.assertEqual(peak_limited_amount(before, np.array([1.3, 0]), 10, 1.4), 10)

    def test_unchanged_and_zero_compensation_are_safe(self):
        signal = np.array([0.5, -0.4])
        self.assertEqual(peak_limited_amount(signal, signal, 10, 1), 10)
        self.assertEqual(peak_limited_amount(signal, signal, 0, 1), 0)

    def test_noise_windows_are_independent_and_after_the_body(self):
        time = np.arange(4800) / 48000
        samples = np.sin(2 * np.pi * 3000 * time) * np.exp(-time * 100)
        profile = noise_profile(samples)
        self.assertGreaterEqual(profile["noise_start_ms"], profile["body_start_ms"] + 20)
        self.assertGreater(noise_snr(profile, 10), 12)
        with self.assertRaises(ValueError):
            noise_profile(samples[:960])

    def test_target_neutrality_and_hard_cap(self):
        time = np.arange(4800) / 48000
        envelope = np.exp(-time * 100)
        bright = np.sin(2 * np.pi * 3000 * time) * envelope
        dull = (np.sin(2 * np.pi * 150 * time) + 0.000001 * np.sin(2 * np.pi * 3000 * time)) * envelope
        self.assertEqual(calibration(bright, 0.15)["amount"], 0)
        limited = calibration(dull, 0.15)
        self.assertLessEqual(limited["amount"], 10 ** (30 / 20) - 1)
        self.assertEqual(limited["limiting_factor"], "30 dB cap")


if __name__ == "__main__":
    unittest.main()
