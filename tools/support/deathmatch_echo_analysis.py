"""Offline calibration for the production, wall-only, two-pole footstep brightener."""
import subprocess
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
RATE = 48000
CUTOFF_HZ = 1500.0
MAX_BOOST_DB = 30.0
NEUTRAL_TOLERANCE_DB = 1.6
MIN_BODY_NOISE_DB = 12.0
BAND = (2000, 6000)
REFERENCE_ASSETS = ("deathmatch_step_12_1", "deathmatch_step_12_2")


def decode(path):
    result = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", str(path), "-f", "f32le", "-ac", "1", "-ar", str(RATE), "-"],
        check=True, capture_output=True,
    )
    samples = np.frombuffer(result.stdout, dtype="<f4").copy()
    if not len(samples) or not np.isfinite(samples).all() or not np.any(samples):
        raise ValueError(f"Empty, silent or nonfinite step recording: {path}")
    return samples


def spectrum(samples, size=None):
    size = size or len(samples)
    power = np.abs(np.fft.rfft(samples, n=size)) ** 2
    power[1:-1 if size % 2 == 0 else None] *= 2
    frequencies = np.fft.rfftfreq(size, 1 / RATE)
    return frequencies, power


def band_ratio(samples, band=BAND):
    frequencies, power = spectrum(samples, len(samples) + RATE // 10)
    selected = (frequencies >= band[0]) & (frequencies <= band[1])
    return float(power[selected].sum() / power.sum())


def metric(dry, wet, band=BAND):
    dry = np.pad(dry, (0, len(wet) - len(dry)))
    echo = wet - dry
    frequencies, power = spectrum(echo)
    selected = (frequencies >= band[0]) & (frequencies <= band[1])
    dry_energy = np.square(dry).sum() * len(dry)
    return float(10 * np.log10(power[selected].sum() / dry_energy))


def brightener_component(samples):
    alpha = 1 - np.exp(-2 * np.pi * CUTOFF_HZ / RATE)
    low1 = low2 = 0.0
    result = np.empty(len(samples), dtype=float)
    for index, sample in enumerate(samples):
        low1 += alpha * (sample - low1)
        high = sample - low1
        low2 += alpha * (high - low2)
        result[index] = high - low2
    return result


def window_band_polynomial(samples, component, start, size):
    window = np.hanning(size)
    x = np.fft.rfft(samples[start:start + size] * window)
    h = np.fft.rfft(component[start:start + size] * window)
    frequencies = np.fft.rfftfreq(size, 1 / RATE)
    selected = (frequencies >= BAND[0]) & (frequencies <= BAND[1])
    return np.array([np.sum(np.abs(x[selected]) ** 2),
                     np.sum(2 * (x[selected] * h[selected].conjugate()).real),
                     np.sum(np.abs(h[selected]) ** 2)]) / (size * np.sum(window ** 2))


def noise_profile(samples):
    size = RATE // 50
    if len(samples) < size * 2:
        raise ValueError("Need at least two 20 ms windows to measure body/noise")
    starts = sorted(set(range(0, len(samples) - size + 1, size // 4)) | {len(samples) - size})
    body_start = max(starts, key=lambda start: np.square(samples[start:start + size]).sum())
    component = brightener_component(samples)
    candidates = [start for start in starts if start >= body_start + size]
    if not candidates:
        candidates = [start for start in starts if abs(start - body_start) >= size]
    if not candidates:
        raise ValueError("No independent noise window")
    noise_start = min(candidates, key=lambda start: window_band_polynomial(samples, component, start, size)[0])
    return {"body_start_ms": body_start * 1000 / RATE, "noise_start_ms": noise_start * 1000 / RATE,
            "window_ms": 20, "body": window_band_polynomial(samples, component, body_start, size),
            "noise": window_band_polynomial(samples, component, noise_start, size)}


def noise_snr(profile, amount):
    powers = np.array([1.0, amount, amount * amount])
    body = float(np.dot(profile["body"], powers))
    noise = float(np.dot(profile["noise"], powers))
    return float(10 * np.log10(max(body, 1e-30) / max(noise, 1e-30)))


def noise_limited_amount(profile, amount):
    polynomial = profile["body"] - 10 ** (MIN_BODY_NOISE_DB / 10) * profile["noise"]
    if polynomial[0] < 0:
        return 0.0
    roots = [float(root.real) for root in np.roots(polynomial[::-1]) if abs(root.imag) < 1e-9 and 0 < root.real < amount]
    points = [0.0, *sorted(roots), amount]
    for low, high in zip(points, points[1:]):
        if np.polynomial.polynomial.polyval((low + high) / 2, polynomial) < 0:
            return low
    return amount


def peak_limited_amount(before, proposed, amount, limit):
    if amount <= 0:
        return 0.0
    slope = (proposed - before) / amount
    moving = np.abs(slope) > 1e-12
    if not moving.any():
        return amount
    bounds = (np.sign(slope[moving]) * limit - before[moving]) / slope[moving]
    return max(0.0, min(amount, float(np.min(bounds))))


def calibration(samples, target):
    frequencies, power = spectrum(samples, len(samples) + RATE // 10)
    selected = (frequencies >= BAND[0]) & (frequencies <= BAND[1])
    alpha = 1 - np.exp(-2 * np.pi * CUTOFF_HZ / RATE)
    lowpass = alpha / (1 - (1 - alpha) * np.exp(-2j * np.pi * frequencies / RATE))
    highpass = (1 - lowpass) ** 2
    before = float(power[selected].sum() / power.sum())
    amount = 0.0
    if before < target * 10 ** (-NEUTRAL_TOLERANCE_DB / 10):
        low, high = 0.0, 10 ** (MAX_BOOST_DB / 20) - 1
        for _ in range(64):
            mid = (low + high) / 2
            ratio = (power[selected] * np.abs(1 + mid * highpass[selected]) ** 2).sum() / power.sum()
            if ratio < target:
                low = mid
            else:
                high = mid
        amount = high
    requested = amount
    noise = noise_profile(samples)
    amount = float(np.floor(noise_limited_amount(noise, amount) * 1e8) / 1e8)
    after = float((power[selected] * np.abs(1 + amount * highpass[selected]) ** 2).sum() / power.sum())
    reason = "noise guard" if amount < requested - 1e-7 else "30 dB cap" if after < target * 10 ** (-NEUTRAL_TOLERANCE_DB / 10) else "target reached"
    return {"amount": amount, "before": before, "after": after, "limiting_factor": reason,
            "noise_before_db": noise_snr(noise, 0), "noise_after_db": noise_snr(noise, amount),
            "body_start_ms": noise["body_start_ms"], "noise_start_ms": noise["noise_start_ms"], "window_ms": noise["window_ms"]}
