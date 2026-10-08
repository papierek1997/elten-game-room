"""Signed, delayed native mixes used only for offline frontal direction calibration."""
import json
from collections import OrderedDict
from pathlib import Path

import numpy as np

STRENGTHS = np.arange(0.0, 12.001, 0.125)
SETTINGS = [0, 3, 6, 9, 12]
KNOTS = np.arange(0.0, 12.001, 0.25)
MIX = 0.65 * 0.48


def brighten(source, amount, cutoff):
    alpha = 1 - np.exp(-2 * np.pi * cutoff / 48000)
    first = second = 0.0
    result = np.empty(len(source))
    for i, value in enumerate(source):
        first += alpha * (value - first)
        high = value - first
        second += alpha * (high - second)
        result[i] = value + amount * (high - second)
    return result.astype('<f4').astype(float)


def interpolated(profile, db):
    return int(np.floor(np.interp(db, KNOTS, profile) + 1e-10))


def peak_envelope(dry, echo):
    intercepts = np.concatenate((dry.ravel(), -dry.ravel()))
    slopes = np.concatenate((echo.ravel(), -echo.ravel()))
    order = np.lexsort((-intercepts, -slopes))
    intercepts, slopes = intercepts[order], slopes[order]
    keep = np.concatenate(([True], intercepts[1:] > np.maximum.accumulate(intercepts[:-1])))
    return intercepts[keep], slopes[keep]


class NativeMix:
    def __init__(self, directory, asset, amount):
        self.directory = Path(directory)
        manifest = json.loads((self.directory / 'poses.json').read_text())
        self.source_step = int(asset[-1]) - 1
        self.poses = [dict(pose, step=step) for step, poses in enumerate(manifest['poses']) for pose in poses]
        source = np.fromfile(self.directory / f'{asset}.f32', '<f4').astype(float)
        self.length = len(source)
        self.size = 1 << (len(source) + 4096 - 1).bit_length()
        self.plain = np.pad(source, (0, 1024))
        self.bright = brighten(self.plain, amount, manifest['cutoff_hz'])
        self.mix = MIX * manifest['output_gain']
        self.responses = {}
        self.signals = {}
        self.spectra = {}
        self.compositions = OrderedDict()
        self.envelopes = {}
        self.dry_peaks = {}
        self.measured = {}

    def signal(self, response, weight):
        key = (response, weight)
        if key not in self.signals:
            if response not in self.responses:
                data = np.fromfile(self.directory / f'{response}.f32', '<f4').reshape(-1, 2)
                self.responses[response] = np.fft.rfft(data, n=self.size, axis=0)
            if weight not in self.spectra:
                source = (self.plain + weight * (self.bright - self.plain)).astype('<f4')
                self.spectra[weight] = np.fft.rfft(source, n=self.size)
            self.signals[key] = np.fft.irfft(self.spectra[weight][:, None] * self.responses[response],
                                           n=self.size, axis=0) * self.mix
        return self.signals[key]

    def components(self, index, response):
        key = (index, response)
        if key in self.compositions:
            return self.compositions[key]
        pose = self.poses[index]
        tap = pose['configuration']['taps'][0]
        delay = int(np.floor(tap['delay'] * 48000 + 0.5))
        length = self.length + delay
        weight = float(np.clip((9 - tap['distance']) / 2, 0, 1))
        envelope = (pose['dry'], response, weight, delay)
        if envelope not in self.envelopes:
            dry = self.signal(pose['dry'], 0)[:length]
            echo = np.pad(self.signal(response, weight)[:self.length], ((delay, 0), (0, 0)))
            self.envelopes[envelope] = peak_envelope(dry, echo)
        dry, echo = self.envelopes[envelope]
        gains = np.minimum(tap['gain'] * 10 ** (STRENGTHS / 20), pose['late_cap'])
        self.compositions[key] = dry, echo, gains
        if len(self.compositions) > 32:
            self.compositions.popitem(last=False)
        self.dry_peaks[index] = float(dry.max())
        return dry, echo, gains

    def peak(self, index, response, strength_index):
        key = (index, response, strength_index)
        if key not in self.measured:
            dry, echo, gains = self.components(index, response)
            self.measured[key] = float(np.abs(dry + gains[strength_index] * echo).max())
        return self.measured[key]

    def baseline(self, index, strength_index):
        return self.peak(index, self.poses[index]['physical'], strength_index)

    def failure(self, floor, strength_index):
        for index, pose in enumerate(self.poses):
            if not pose['physical']:
                continue
            response = pose['floors'][floor + 90]
            if response == pose['physical']:
                continue
            if self.peak(index, response, len(STRENGTHS) - 1) <= 0.99998 and self.dry_peaks[index] <= 0.99998:
                continue
            baseline = self.baseline(index, strength_index)
            peak = self.peak(index, response, strength_index)
            if peak > max(0.99998, baseline) + 1e-7:
                return dict(distance=pose['distance'], heading=pose['heading'], floor=floor,
                            strength_db=float(STRENGTHS[strength_index]), before=baseline, after=peak)
        return None

    def profile(self):
        profile = []
        rejected = []
        for db in KNOTS:
            for floor in range(-20, -91, -1):
                failure = self.failure(floor, int(round(db * 8)))
                if failure is None:
                    profile.append(floor)
                    break
                rejected.append(failure)
        repairs = []
        for _ in range(len(KNOTS) * 70 + 1):
            failure = next((problem for i, db in enumerate(STRENGTHS)
                            if (problem := self.failure(interpolated(profile, db), i))), None)
            if failure is None:
                return profile, rejected, repairs
            left = min(int(failure['strength_db'] / 0.25), len(KNOTS) - 2)
            target = left if profile[left] > -90 else left + 1
            if profile[target] == -90:
                raise AssertionError('Physical fallback must be safe')
            profile[target] -= 1
            repairs.append(failure)
        raise AssertionError('Elevation interpolation calibration did not converge')

    def verification_cases(self, profile):
        result = []
        for db in SETTINGS:
            floor = interpolated(profile, db)
            rows = []
            for index, pose in enumerate(self.poses):
                if not pose['physical']:
                    continue
                response = pose['floors'][floor + 90]
                peak = self.peak(index, response, db * 8)
                baseline = self.baseline(index, db * 8)
                rows.append(dict(strength_db=db, floor=floor, baseline_peak=float(baseline),
                                 peak=float(peak), changed=response != pose['physical'], pose=pose,
                                 margin=float(max(1, baseline) - peak)))
            changed = [r for r in rows if r['changed']]
            result.append(min(changed, key=lambda r: r['margin']) if changed else max(rows, key=lambda r: r['peak']))
        return result
