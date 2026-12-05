"""Procedural 16-bit PCM WAV Synthesizer for Retro & Modern Pixel-Art Games."""

from __future__ import annotations

import os
import wave
from typing import Dict
import numpy as np


class AudioSynth:
    """Zero-dependency NumPy procedural SFX & ambient loop generator (16-bit mono WAV)."""

    def __init__(self, sample_rate: int = 22050, seed: int = 7) -> None:
        self.sample_rate = int(sample_rate)
        self.rng = np.random.default_rng(seed)

    def _save_wav(self, samples: np.ndarray, out_path: str) -> str:
        os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
        peak = float(np.max(np.abs(samples))) if len(samples) else 1.0
        if peak > 0.98:
            samples = samples / peak * 0.95
        pcm = np.clip(np.round(samples * 32767.0), -32768, 32767).astype("<i2")
        with wave.open(out_path, "wb") as wf:
            wf.setnchannels(1)
            wf.setsampwidth(2)
            wf.setframerate(self.sample_rate)
            wf.writeframes(pcm.tobytes())
        return out_path

    def _t(self, duration_sec: float) -> np.ndarray:
        n = max(1, int(round(duration_sec * self.sample_rate)))
        return np.linspace(0.0, duration_sec, n, endpoint=False, dtype=np.float32)

    @staticmethod
    def _one_pole_lowpass(x: np.ndarray, alpha: float) -> np.ndarray:
        out = np.empty_like(x)
        acc = 0.0
        for i in range(len(x)):
            acc += alpha * (float(x[i]) - acc)
            out[i] = acc
        return out

    def synth_preset(self, preset: str, out_path: str) -> str:
        """Synthesizes a named retro/industrial pixel-art SFX or seamless ambient loop."""
        sr = self.sample_rate
        if preset == "footstep":
            t = self._t(0.09)
            noise = self._one_pole_lowpass(self.rng.standard_normal(len(t)).astype(np.float32), 0.18)
            thump = np.sin(2.0 * np.pi * (145.0 * np.exp(-t * 28.0)) * t)
            env = np.exp(-t * 44.0)
            sig = (noise * 0.55 + thump * 0.65) * env
        elif preset == "sword_slash":
            t = self._t(0.18)
            noise = self.rng.standard_normal(len(t)).astype(np.float32)
            whoosh = self._one_pole_lowpass(noise, 0.25) - self._one_pole_lowpass(noise, 0.05)
            sweep = np.sin(2.0 * np.pi * (880.0 * np.exp(-t * 14.0) + 180.0) * t) * 0.32
            env = np.sin(np.clip(t / 0.03, 0.0, 1.0) * np.pi * 0.5) * np.exp(-t * 15.0)
            sig = (whoosh * 1.1 + sweep) * env
        elif preset == "hit_impact":
            t = self._t(0.16)
            body = np.sin(2.0 * np.pi * (170.0 * np.exp(-t * 24.0) + 42.0) * t)
            crunch = self._one_pole_lowpass(self.rng.standard_normal(len(t)).astype(np.float32), 0.35)
            sig = (np.tanh(body * 2.2) * 0.7 + crunch * 0.45) * np.exp(-t * 24.0)
        elif preset == "parry_clang":
            t = self._t(0.42)
            # Inharmonic metallic bell/blade partials
            freqs = (1180.0, 1790.0, 2640.0, 3910.0)
            sig = np.zeros_like(t)
            for idx, f in enumerate(freqs):
                sig += np.sin(2.0 * np.pi * f * t) * np.exp(-t * (8.0 + idx * 4.5)) * (0.45 / (idx + 1))
            sig += self.rng.standard_normal(len(t)).astype(np.float32) * np.exp(-t * 75.0) * 0.35
        elif preset == "jump":
            t = self._t(0.14)
            freq = 210.0 + 420.0 * (t / 0.14) ** 0.75
            phase = 2.0 * np.pi * np.cumsum(freq) / sr
            sig = (np.sin(phase) * 0.6 + np.sign(np.sin(phase)) * 0.18) * np.exp(-t * 14.0)
        elif preset == "dash":
            t = self._t(0.16)
            n = self.rng.standard_normal(len(t)).astype(np.float32)
            band = self._one_pole_lowpass(n, 0.30) - self._one_pole_lowpass(n, 0.07)
            sub = np.sin(2.0 * np.pi * (190.0 * np.exp(-t * 12.0)) * t) * 0.4
            sig = (band * 1.2 + sub) * np.exp(-t * 16.0)
        elif preset == "pickup_chime":
            t = self._t(0.32)
            half = len(t) // 2
            sig = np.zeros_like(t)
            sig[:half] = np.sin(2.0 * np.pi * 659.25 * t[:half]) * np.exp(-t[:half] * 12.0)
            t2 = t[half:] - t[half]
            sig[half:] = (np.sin(2.0 * np.pi * 987.77 * t2) + 0.35 * np.sin(2.0 * np.pi * 1975.5 * t2)) * np.exp(-t2 * 9.0)
            sig *= 0.65
        elif preset == "ui_click":
            t = self._t(0.045)
            sig = (np.sin(2.0 * np.pi * 1240.0 * t) * 0.5 + np.sin(2.0 * np.pi * 620.0 * t) * 0.4) * np.exp(-t * 95.0)
        elif preset == "ambient_wind_loop":
            dur = 2.0
            t = self._t(dur)
            raw = self.rng.standard_normal(len(t)).astype(np.float32)
            wind = self._one_pole_lowpass(raw, 0.035) * 2.4
            lfo = 0.65 + 0.35 * np.sin(2.0 * np.pi * 0.5 * t)
            sig = wind * lfo
            # Seamless loop crossfade (last 10% blended into first 10%)
            xf = max(16, len(sig) // 10)
            w = np.linspace(0.0, 1.0, xf, dtype=np.float32)
            sig[:xf] = sig[:xf] * w + sig[-xf:] * (1.0 - w)
            sig = sig[:-xf] * 0.55
        else:
            raise ValueError(f"Unknown audio preset: {preset!r}")

        return self._save_wav(sig, out_path)

    def generate_starter_sfx_pack(self, out_dir: str) -> Dict[str, str]:
        presets = [
            "footstep", "sword_slash", "hit_impact", "parry_clang",
            "jump", "dash", "pickup_chime", "ui_click", "ambient_wind_loop",
        ]
        return {p: self.synth_preset(p, os.path.join(out_dir, f"{p}.wav")) for p in presets}
