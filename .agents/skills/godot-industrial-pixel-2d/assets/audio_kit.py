#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""audio_kit.py — Автономный модуль процедурного синтеза SFX и бесшовных эмбиентов (Python + NumPy).

Предназначен для переноса в любой 2D-проект (без внешних библиотек кроме numpy и stdlib wave).
Формат экспорта: WAV PCM 44.1 кГц, 16 бит, мягкий лимитер без клиппинга, контроль шва петли (seam_diff).

Пример:
    from audio_kit import modal, whoosh, mix, fade, save_wav, wrap_stereo_loop, build_footstep_bank
    clang = fade(mix(modal([880, 1764, 2812], [0.7, 0.5, 0.3], [0.45, 0.3, 0.15], 0.8),
                     whoosh(0.14, 1400, 4200, 1800, seed=1) * 0.4))
    save_wav("assets/audio/sfx/parry.wav", clang, peak=0.85)
"""
from __future__ import annotations

import math
import os
import wave

import numpy as np

SR = 44100


def taxis(dur: float) -> np.ndarray:
    return np.arange(max(1, int(round(dur * SR))), dtype=np.float64) / SR


def noise(n: int, seed: int = 0) -> np.ndarray:
    return np.random.default_rng(seed).standard_normal(n)


def lp(x: np.ndarray, fc: float) -> np.ndarray:
    X = np.fft.rfft(x)
    freqs = np.fft.rfftfreq(len(x), 1.0 / SR)
    H = 1.0 / np.sqrt(1.0 + (freqs / max(1.0, fc)) ** 4)
    return np.fft.irfft(X * H, n=len(x))


def hp(x: np.ndarray, fc: float) -> np.ndarray:
    X = np.fft.rfft(x)
    freqs = np.fft.rfftfreq(len(x), 1.0 / SR)
    H = 1.0 / np.sqrt(1.0 + (fc / np.maximum(1.0, freqs)) ** 4)
    H[0] = 0.0
    return np.fft.irfft(X * H, n=len(x))


def band(x: np.ndarray, f0: float, f1: float) -> np.ndarray:
    return hp(lp(x, f1), f0)


def fade(x: np.ndarray, fin: float = 0.002, fout: float = 0.015) -> np.ndarray:
    y = np.asarray(x, dtype=np.float64).copy()
    ni = min(len(y) // 2, int(fin * SR))
    no = min(len(y) // 2, int(fout * SR))
    if ni > 1:
        w = np.linspace(0.0, 1.0, ni)
        y[:ni] *= w[..., None] if y.ndim == 2 else w
    if no > 1:
        w = np.linspace(1.0, 0.0, no)
        y[-no:] *= w[..., None] if y.ndim == 2 else w
    return y


def mix(*tracks: np.ndarray) -> np.ndarray:
    n = max(len(t) for t in tracks)
    out = np.zeros(n, dtype=np.float64)
    for t in tracks:
        out[:len(t)] += t
    return out


def delay(x: np.ndarray, sec: float) -> np.ndarray:
    d = int(round(sec * SR))
    out = np.zeros(len(x) + d, dtype=np.float64)
    out[d:] = x
    return out


def modal(freqs, amps, taus, dur: float, seed: int = 0) -> np.ndarray:
    """Сумма затухающих гармонических/негармонических мод (колокол, металл, дерево, камень)."""
    t = taxis(dur)
    rng = np.random.default_rng(seed)
    y = np.zeros_like(t)
    for f, a, tau in zip(freqs, amps, taus):
        ph = rng.uniform(0.0, 2.0 * math.pi)
        y += a * np.sin(2.0 * math.pi * f * t + ph) * np.exp(-t / max(0.002, tau))
    return y


def whoosh(dur: float, f_start: float, f_peak: float, f_end: float, seed: int = 1) -> np.ndarray:
    t = taxis(dur)
    n = noise(len(t), seed)
    env = np.sin(math.pi * (t / dur) ** 0.7) ** 1.4
    lo = band(n, min(f_start, f_end) * 0.7, max(f_start, f_end) * 1.1)
    hi = band(n, f_peak * 0.65, f_peak * 1.45)
    sw = np.sin(math.pi * t / dur) ** 2
    return (lo * (1.0 - 0.6 * sw) + hi * (0.9 * sw)) * env


def wrap_stereo_loop(L: np.ndarray, R: np.ndarray, xfade_s: float = 0.20) -> tuple[np.ndarray, float]:
    """Бесшовная кросс-склейка стерео-петли (возвращает (stereo, seam_diff))."""
    xf = min(len(L) // 4, int(round(xfade_s * SR)))
    w = np.linspace(0.0, 1.0, xf)
    L2, R2 = L.copy(), R.copy()
    L2[:xf] = L2[:xf] * w + L2[-xf:] * (1.0 - w)
    R2[:xf] = R2[:xf] * w + R2[-xf:] * (1.0 - w)
    st = np.stack([L2[:-xf], R2[:-xf]], axis=1)
    seam = float(np.max(np.abs(st[0] - st[-1])))
    return st, seam


def save_wav(path: str, x: np.ndarray, peak: float = 0.82) -> dict:
    """Срез DC/инфраниза, мягкий лимитер, экспорт WAV PCM 44.1 кГц 16 бит. Возвращает метрики."""
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    x = np.asarray(x, dtype=np.float64)
    if x.ndim == 1:
        x = hp(x, 35.0)
    else:
        x = np.stack([hp(x[:, 0], 35.0), hp(x[:, 1], 35.0)], axis=1)
    mx = float(np.max(np.abs(x))) + 1e-12
    x = np.tanh((x / mx) * peak * 1.15) / math.tanh(1.15) * peak
    pcm = np.clip(np.round(x * 32767.0), -32768, 32767).astype(np.int16)
    ch = 1 if x.ndim == 1 else 2
    with wave.open(path, "wb") as wf:
        wf.setnchannels(ch)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(pcm.tobytes())
    return {"path": path, "dur_s": len(x) / SR, "channels": ch, "peak": float(np.max(np.abs(x)))}


def build_footstep_bank(out_dir: str, surface: str = "stone", count: int = 4, seed_base: int = 100) -> list[dict]:
    """Готовый банк из 4 вариаций шагов: 'stone', 'wood', 'grass', 'metal', 'wet'."""
    results = []
    for k in range(1, count + 1):
        rng = np.random.default_rng(seed_base + k * 13)
        t = taxis(0.12)
        if surface == "wood":
            f0 = rng.uniform(165, 225)
            y = mix(modal([f0, f0 * 2.2, f0 * 3.5], [1.0, 0.5, 0.25], [0.032, 0.018, 0.01], 0.12, seed_base + k),
                    band(noise(len(t), seed_base + 50 + k), 800, 3800) * np.exp(-t / 0.009) * 0.4)
        elif surface == "grass":
            y = mix(band(noise(len(t), seed_base + k), 1400, 6200) * np.exp(-t / 0.025) * 0.85,
                    modal([rng.uniform(75, 105)], [0.45], [0.02], 0.08, seed_base + 20 + k))
        elif surface == "metal":
            f0 = rng.uniform(340, 480)
            y = mix(modal([f0, f0 * 1.92, f0 * 3.17, f0 * 4.6], [0.7, 0.5, 0.35, 0.2], [0.06, 0.04, 0.025, 0.015], 0.16, seed_base + k),
                    band(noise(len(t), seed_base + 70 + k), 1200, 7000) * np.exp(-t / 0.008) * 0.45)
        elif surface == "wet":
            y = mix(modal([rng.uniform(95, 130)], [0.6], [0.02], 0.09, seed_base + k),
                    band(noise(len(t), seed_base + 80 + k), 1500, 8800) * np.exp(-t / 0.024) * 0.9,
                    delay(modal([rng.uniform(1400, 2400)], [0.22], [0.015], 0.05, seed_base + 90 + k), 0.04))
        else:  # stone
            f0 = rng.uniform(95, 130)
            th = np.sin(2 * math.pi * (f0 * np.exp(-t * 18)) * t) * np.exp(-t / 0.024) * 0.85
            grit = band(noise(len(t), seed_base + 40 + k), 900, 4800) * np.exp(-t / 0.018) * 0.35
            y = th + grit
        res = save_wav(os.path.join(out_dir, f"step_{surface}_{k}.wav"), fade(y, 0.0015, 0.02), peak=0.45)
        results.append(res)
    return results
