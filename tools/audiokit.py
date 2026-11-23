"""audiokit - a tiny original-audio toolkit (numpy + scipy).

Every sound a game ships is rendered from this file plus a small per-game
preset, so the audio is original, reproducible and free of third-party
licences.  Nothing here samples or imitates an existing recording.

Layout
  1. helpers / envelopes / oscillators / filters
  2. instruments (melodic) and drums
  3. effects (delay, reverb) and the stereo mixer
  4. the loop composer (Song)
  5. the sound-effect library (SFX)
  6. file output
"""
from __future__ import annotations

import math
import os

import numpy as np
from scipy import signal

SR = 44100
TAU = 2.0 * math.pi


# --------------------------------------------------------------------------
# 1. helpers
# --------------------------------------------------------------------------
def hz(midi: float) -> float:
    return 440.0 * 2.0 ** ((midi - 69.0) / 12.0)


def db(x: float) -> float:
    return 10.0 ** (x / 20.0)


def secs(t: float) -> int:
    return max(1, int(round(t * SR)))


def adsr(n_on: int, a=0.005, d=0.12, s=0.6, r=0.12) -> np.ndarray:
    """Envelope for a note held n_on samples, plus an r-second release tail."""
    n_on = max(2, int(n_on))
    a_n = max(1, min(secs(a), n_on - 1))
    t = np.arange(n_on - a_n) / SR
    body = s + (1.0 - s) * np.exp(-t / max(1e-4, d))
    on = np.concatenate([np.linspace(0.0, 1.0, a_n, endpoint=False), body])
    r_n = secs(r)
    tr = np.arange(r_n) / SR
    rel = on[-1] * np.exp(-tr / max(1e-4, r / 4.0)) * np.linspace(1.0, 0.0, r_n)
    return np.concatenate([on, rel])


def perc(n: int, a=0.002, tau=0.15) -> np.ndarray:
    """Percussive envelope: quick linear attack then exponential decay to 0."""
    n = max(2, int(n))
    a_n = max(1, min(secs(a), n - 1))
    t = np.arange(n - a_n) / SR
    env = np.concatenate([np.linspace(0.0, 1.0, a_n, endpoint=False), np.exp(-t / tau)])
    f_n = min(n, secs(0.006))
    env[-f_n:] *= np.linspace(1.0, 0.0, f_n)
    return env


def fade(x: np.ndarray, t_in=0.002, t_out=0.01) -> np.ndarray:
    x = np.array(x, dtype=np.float64, copy=True)
    i, o = min(len(x), secs(t_in)), min(len(x), secs(t_out))
    ramp_i, ramp_o = np.linspace(0.0, 1.0, i), np.linspace(1.0, 0.0, o)
    if x.ndim == 2:
        ramp_i, ramp_o = ramp_i[:, None], ramp_o[:, None]
    x[:i] *= ramp_i
    x[-o:] *= ramp_o
    return x


def _phase(freq, n: int) -> np.ndarray:
    f = np.broadcast_to(np.asarray(freq, dtype=np.float64), (n,))
    return TAU * np.cumsum(f) / SR


def osc(wave: str, freq, n: int, phase0=0.0) -> np.ndarray:
    """Phase-accumulating oscillator; `freq` may be a scalar or per-sample array."""
    ph = _phase(freq, n) + phase0
    if wave == "sine":
        return np.sin(ph)
    if wave == "tri":
        return (2.0 / math.pi) * np.arcsin(np.sin(ph))
    if wave == "square":  # softened edges keep aliasing down
        return np.tanh(np.sin(ph) * 5.0)
    if wave == "pulse":  # ~30% duty, softened
        return np.tanh((np.sin(ph) - 0.45) * 5.0) + 0.28
    if wave == "saw":  # band-limited additive saw
        fmax = float(np.max(np.asarray(freq)))
        k_max = int(max(1, min(48, (SR * 0.45) // max(20.0, fmax))))
        out = np.zeros(n)
        for k in range(1, k_max + 1):
            out += ((-1.0) ** (k + 1)) * np.sin(k * ph) / k
        return out * (2.0 / math.pi)
    raise ValueError(wave)


def glide(f0: float, f1: float, n: int, curve="exp") -> np.ndarray:
    t = np.linspace(0.0, 1.0, n)
    if curve == "exp":
        return f0 * (f1 / f0) ** t
    return f0 + (f1 - f0) * t


def lowpass(x, fc, order=2):
    sos = signal.butter(order, min(fc, SR * 0.45), "low", fs=SR, output="sos")
    return signal.sosfilt(sos, x, axis=0)


def highpass(x, fc, order=2):
    sos = signal.butter(order, max(10.0, fc), "high", fs=SR, output="sos")
    return signal.sosfilt(sos, x, axis=0)


def bandpass(x, f_lo, f_hi, order=2):
    sos = signal.butter(order, [max(10.0, f_lo), min(f_hi, SR * 0.45)], "band", fs=SR, output="sos")
    return signal.sosfilt(sos, x, axis=0)


def svf(x: np.ndarray, fc, q=1.2, mode="bp") -> np.ndarray:
    """State-variable filter with a per-sample cutoff (for sweeps). Short sounds only."""
    n = len(x)
    f = 2.0 * np.sin(math.pi * np.clip(np.broadcast_to(np.asarray(fc, dtype=np.float64), (n,)), 20.0, SR / 6.5) / SR)
    damp = 1.0 / q
    lo = bp = 0.0
    out = np.empty(n)
    pick = {"lp": 0, "bp": 1, "hp": 2}[mode]
    for i in range(n):
        lo += f[i] * bp
        hp_ = x[i] - lo - damp * bp
        bp += f[i] * hp_
        out[i] = (lo, bp, hp_)[pick]
    return out


def softclip(x, drive=1.0):
    return np.tanh(x * drive) / math.tanh(drive)


def noise(n: int, seed=0) -> np.ndarray:
    return np.random.default_rng(seed).uniform(-1.0, 1.0, n)


# --------------------------------------------------------------------------
# 2. instruments - each returns a mono float array (note-on `dur` + natural tail)
# --------------------------------------------------------------------------
def inst_bell(f, dur, bright=0.6, tau=0.7):
    """Music-box / glockenspiel style bell built from inharmonic partials."""
    n = secs(max(dur, 0.05) + tau * 2.2)
    t = np.arange(n) / SR
    out = np.zeros(n)
    for ratio, amp, dec in ((1.0, 1.0, 1.0), (2.0, 0.42, 0.75), (2.76, 0.30 * bright, 0.5),
                            (5.4, 0.22 * bright, 0.28), (8.93, 0.10 * bright, 0.16)):
        if f * ratio < SR * 0.45:
            out += amp * np.sin(TAU * f * ratio * t) * np.exp(-t / (tau * dec))
    out *= perc(n, 0.002, tau * 3.0)
    return out * 0.6


def inst_marimba(f, dur, hard=0.4):
    n = secs(0.9)
    t = np.arange(n) / SR
    tau = 0.34 * (220.0 / max(110.0, f)) ** 0.35
    out = np.sin(TAU * f * t) * np.exp(-t / tau)
    out += 0.28 * np.sin(TAU * f * 4.0 * t) * np.exp(-t / (tau * 0.22))
    if f * 10.0 < SR * 0.45:
        out += 0.06 * hard * np.sin(TAU * f * 10.0 * t) * np.exp(-t / 0.02)
    click = highpass(noise(secs(0.004), 3), 1500) * hard * 0.25
    out[: len(click)] += click * np.linspace(1, 0, len(click))
    return out * perc(n, 0.001, 2.0) * 0.8


def inst_xylo(f, dur):
    n = secs(0.6)
    t = np.arange(n) / SR
    out = np.sin(TAU * f * t) * np.exp(-t / 0.16)
    out += 0.35 * np.sin(TAU * f * 3.0 * t) * np.exp(-t / 0.06)
    if f * 6.0 < SR * 0.45:
        out += 0.12 * np.sin(TAU * f * 6.0 * t) * np.exp(-t / 0.03)
    return out * perc(n, 0.001, 1.5) * 0.8


def inst_kalimba(f, dur):
    n = secs(1.3)
    t = np.arange(n) / SR
    out = np.sin(TAU * f * t) * np.exp(-t / 0.45)
    out += 0.22 * np.sin(TAU * f * 2.0 * t) * np.exp(-t / 0.2)
    if f * 5.6 < SR * 0.45:
        out += 0.14 * np.sin(TAU * f * 5.6 * t) * np.exp(-t / 0.05)
    tick = bandpass(noise(secs(0.006), 5), 1800, 6000) * 0.2
    out[: len(tick)] += tick * np.linspace(1, 0, len(tick))
    return out * perc(n, 0.001, 2.5) * 0.75


def inst_epiano(f, dur):
    """Two-operator FM electric piano."""
    n = secs(dur + 0.35)
    t = np.arange(n) / SR
    index = 1.9 * np.exp(-t / 0.22) + 0.25
    body = np.sin(TAU * f * t + index * np.sin(TAU * f * t))
    tine = 0.16 * np.sin(TAU * f * t + 0.6 * np.exp(-t / 0.05) * np.sin(TAU * f * 14.0 * t)) * np.exp(-t / 0.3)
    env = adsr(secs(dur), a=0.003, d=0.9, s=0.25, r=0.33)[:n]
    env = np.pad(env, (0, n - len(env)))
    return (body + tine) * env * 0.55


def inst_pluck(f, dur, bright=0.5, t60=1.4, seed=11):
    """Karplus-Strong plucked string, resampled to exact pitch."""
    b = 0.5 - 0.42 * bright              # loop-filter blend; smaller = brighter
    period = SR / f
    n_per = max(2, int(round(period - b)))
    f_actual = SR / (n_per + b)
    length = secs(min(max(dur, 0.08) + 0.5, t60 * 1.2))
    blocks = int(math.ceil(length * (f / f_actual) / n_per)) + 2
    g = 10.0 ** (-3.0 / (t60 * f_actual))
    buf = noise(n_per, seed)
    buf = buf - buf.mean()
    for _ in range(2):  # soften the excitation a little
        buf = 0.5 * (buf + np.roll(buf, 1))
    raw = np.empty(blocks * n_per)
    for k in range(blocks):
        raw[k * n_per:(k + 1) * n_per] = buf
        buf = g * ((1.0 - b) * buf + b * np.roll(buf, 1))
    idx = np.arange(length) * (f / f_actual)
    out = np.interp(idx, np.arange(len(raw)), raw)
    return out * perc(length, 0.001, t60 * 0.9) * 0.7


def inst_pizz(f, dur):
    n = secs(0.5)
    x = osc("saw", f, n) * perc(n, 0.002, 0.11)
    return lowpass(x, min(6000.0, f * 5.0)) * 0.7


def inst_pad(f, dur, wave="saw", cutoff=1500.0, a=0.35, r=0.9):
    """Slow, detuned sustained voice."""
    n_on = secs(dur)
    env = adsr(n_on, a=min(a, dur * 0.45), d=0.6, s=0.8, r=r)
    n = len(env)
    out = np.zeros(n)
    for cents, ph in ((-8.0, 0.0), (0.0, 1.3), (7.0, 2.9)):
        out += osc(wave, f * 2.0 ** (cents / 1200.0), n, ph)
    out = lowpass(out / 3.0, cutoff)
    return out * env * 0.8


def inst_bass(f, dur, wave="sine"):
    n_on = secs(dur)
    env = adsr(n_on, a=0.004, d=0.18, s=0.65, r=0.07)
    n = len(env)
    x = np.sin(_phase(f, n)) + 0.35 * osc("tri", f * 2.0, n) + 0.12 * np.sin(_phase(f * 3.0, n))
    if wave == "saw":
        x = 0.6 * x + 0.5 * lowpass(osc("saw", f, n), 700.0)
    return softclip(x * 0.9, 1.4) * env * 0.8


def inst_lead(f, dur, wave="tri"):
    n_on = secs(dur)
    env = adsr(n_on, a=0.008, d=0.15, s=0.7, r=0.12)
    n = len(env)
    t = np.arange(n) / SR
    vib = 1.0 + 0.004 * np.sin(TAU * 5.6 * t) * np.clip((t - 0.14) / 0.2, 0.0, 1.0)
    x = osc(wave, f * vib, n)
    if wave in ("square", "pulse", "saw"):
        x = lowpass(x, min(9000.0, f * 7.0))
    return x * env * 0.5


def inst_chip(f, dur):
    """Soft chiptune square with a tiny pitch blip on the attack."""
    n_on = secs(dur)
    env = adsr(n_on, a=0.002, d=0.07, s=0.55, r=0.05)
    n = len(env)
    fr = np.full(n, f)
    b = min(n, secs(0.012))
    fr[:b] = glide(f * 1.06, f, b)
    return lowpass(osc("square", fr, n), min(8000.0, f * 8.0)) * env * 0.36


def inst_whistle(f, dur):
    n_on = secs(dur)
    env = adsr(n_on, a=0.045, d=0.2, s=0.8, r=0.14)
    n = len(env)
    t = np.arange(n) / SR
    vib = 1.0 + 0.006 * np.sin(TAU * 5.2 * t) * np.clip((t - 0.1) / 0.25, 0.0, 1.0)
    x = osc("sine", f * vib, n) + 0.08 * osc("sine", f * 2.0 * vib, n)
    breath = bandpass(noise(n, 7), f * 0.8, f * 2.5) * 0.25
    return (x + breath) * env * 0.5


INSTRUMENTS = {
    "bell": inst_bell, "marimba": inst_marimba, "xylo": inst_xylo, "kalimba": inst_kalimba,
    "epiano": inst_epiano, "pluck": inst_pluck, "pizz": inst_pizz, "pad": inst_pad,
    "bass": inst_bass, "lead": inst_lead, "chip": inst_chip, "whistle": inst_whistle,
}


def note(inst: str, midi: float, dur: float, **kw) -> np.ndarray:
    return INSTRUMENTS[inst](hz(midi), dur, **kw)


# ---- drums ---------------------------------------------------------------
def drum_kick(punch=0.6, tone=52.0):
    n = secs(0.32)
    f = tone + (150.0 * (0.5 + punch)) * np.exp(-np.arange(n) / SR / 0.028)
    x = np.sin(_phase(f, n)) * perc(n, 0.001, 0.11)
    click = highpass(noise(secs(0.004), 21), 2500) * 0.25 * punch
    x[: len(click)] += click * np.linspace(1, 0, len(click))
    return softclip(x, 1.6) * 0.9


def drum_snare(snap=0.6):
    n = secs(0.22)
    body = np.sin(_phase(glide(240.0, 170.0, n), n)) * perc(n, 0.001, 0.05) * 0.6
    rattle = bandpass(noise(n, 22), 1400, 8500) * perc(n, 0.001, 0.07 + 0.05 * snap)
    return (body + rattle * (0.5 + 0.4 * snap)) * 0.7


def drum_clap():
    n = secs(0.24)
    x = bandpass(noise(n, 23), 900, 5200)
    env = np.zeros(n)
    for k, d0 in enumerate((0.0, 0.011, 0.023)):
        i = secs(d0)
        seg = perc(n - i, 0.001, 0.012 if k < 2 else 0.075)
        env[i:] = np.maximum(env[i:], seg)
    return x * env * 0.7


def drum_hat(open_=False):
    n = secs(0.3 if open_ else 0.07)
    x = highpass(noise(n, 24), 7200, order=3)
    return x * perc(n, 0.001, 0.09 if open_ else 0.018) * 0.4


def drum_shaker():
    n = secs(0.09)
    x = bandpass(noise(n, 25), 4500, 11000)
    env = np.sin(np.linspace(0.0, math.pi, n)) ** 2
    return x * env * 0.35


def drum_rim():
    n = secs(0.07)
    x = np.sin(_phase(820.0, n)) * 0.6 + bandpass(noise(n, 26), 1500, 5000) * 0.5
    return x * perc(n, 0.0005, 0.012) * 0.6


def drum_tom(f=140.0):
    n = secs(0.3)
    return np.sin(_phase(glide(f * 1.5, f, n), n)) * perc(n, 0.002, 0.1) * 0.8


def drum_wood(f=880.0):
    n = secs(0.09)
    x = np.sin(_phase(f, n)) + 0.4 * np.sin(_phase(f * 2.7, n))
    return x * perc(n, 0.0005, 0.016) * 0.5


def drum_brush():
    n = secs(0.16)
    x = bandpass(noise(n, 27), 1800, 7000)
    return x * (np.sin(np.linspace(0.0, math.pi, n)) ** 1.5) * 0.3


DRUMS = {"kick": drum_kick, "snare": drum_snare, "clap": drum_clap, "hat": drum_hat,
         "ohat": lambda: drum_hat(True), "shaker": drum_shaker, "rim": drum_rim,
         "tom": drum_tom, "wood": drum_wood, "brush": drum_brush,
         "softkick": lambda: drum_kick(0.15, 48.0) * 0.8}


# --------------------------------------------------------------------------
# 3. effects + mixer
# --------------------------------------------------------------------------
def make_ir(decay=1.4, bright=0.5, predelay=0.012, seed=1) -> np.ndarray:
    """Synthetic stereo reverb impulse (filtered, exponentially decaying noise)."""
    n = secs(decay * 1.15)
    t = np.arange(n) / SR
    rng = np.random.default_rng(seed)
    ir = rng.standard_normal((n, 2)) * np.exp(-6.9 * t / decay)[:, None]
    ir = highpass(lowpass(ir, 2200.0 + 7000.0 * bright), 280.0)
    ir = np.concatenate([np.zeros((secs(predelay), 2)), ir])
    return ir / np.sqrt((ir ** 2).sum(axis=0)).max()


def to_stereo(x: np.ndarray, pan=0.0) -> np.ndarray:
    if x.ndim == 2:
        return x
    ang = (float(np.clip(pan, -1.0, 1.0)) + 1.0) * math.pi / 4.0
    return np.stack([x * math.cos(ang), x * math.sin(ang)], axis=1)


def echo(x: np.ndarray, time=0.25, feedback=0.35, mix=0.3, taps=5) -> np.ndarray:
    d = secs(time)
    out = np.concatenate([np.array(x, dtype=np.float64), np.zeros((d * taps,) + x.shape[1:])])
    g = mix
    for k in range(1, taps + 1):
        out[d * k:d * k + len(x)] += x * g
        g *= feedback
    return out


class Mix:
    """Stereo mix bus with one reverb send.  loop=True wraps everything
    (notes and reverb tails) around the end so the result loops seamlessly."""

    def __init__(self, seconds: float, loop=False):
        self.n = secs(seconds)
        self.loop = loop
        self.dry = np.zeros((self.n, 2))
        self.wet = np.zeros((self.n, 2))

    def _grow(self, need: int):
        if need > self.n:
            pad = np.zeros((need - self.n, 2))
            self.dry = np.concatenate([self.dry, pad])
            self.wet = np.concatenate([self.wet, pad])
            self.n = need

    def add(self, x, t=0.0, gain_db=0.0, pan=0.0, send=0.0):
        st = to_stereo(np.asarray(x, dtype=np.float64), pan) * db(gain_db)
        i0 = int(round(t * SR))
        if self.loop:
            idx = (i0 + np.arange(len(st))) % self.n
            np.add.at(self.dry, idx, st)
            if send > 0.0:
                np.add.at(self.wet, idx, st * send)
        else:
            i0 = max(0, i0)
            self._grow(i0 + len(st))
            self.dry[i0:i0 + len(st)] += st
            if send > 0.0:
                self.wet[i0:i0 + len(st)] += st * send

    def render(self, ir=None, wet_db=-6.0, peak_db=-1.0, drive=0.0, hp=35.0, tail=True):
        out = self.dry.copy()
        if ir is not None and np.any(self.wet):
            if self.loop:  # circular convolution keeps the tail inside the loop
                spec = np.fft.rfft(self.wet, axis=0) * np.fft.rfft(ir, n=self.n, axis=0)
                rev = np.fft.irfft(spec, n=self.n, axis=0)
            else:
                rev = signal.fftconvolve(self.wet, ir, mode="full", axes=0)
                if not tail:
                    rev = rev[: self.n]
                out = np.concatenate([out, np.zeros((len(rev) - len(out), 2))])
            out = out + rev * db(wet_db)
        if self.loop:  # filter state must also wrap: run the high-pass twice around
            out = highpass(np.concatenate([out, out]), hp)[self.n:]
        else:
            out = highpass(out, hp)
        if drive > 0.0:
            out = softclip(out / max(1e-9, np.abs(out).max()), 1.0 + drive)
        peak = np.abs(out).max()
        if peak > 0.0:
            out = out * (db(peak_db) / peak)
        return out


# --------------------------------------------------------------------------
# 4. loop composer
# --------------------------------------------------------------------------
MODES = {
    "major": [0, 2, 4, 5, 7, 9, 11], "minor": [0, 2, 3, 5, 7, 8, 10],
    "dorian": [0, 2, 3, 5, 7, 9, 10], "lydian": [0, 2, 4, 6, 7, 9, 11],
    "mixolydian": [0, 2, 4, 5, 7, 9, 10], "harm_minor": [0, 2, 3, 5, 7, 8, 11],
}
PENTA = {
    "major": [0, 2, 4, 7, 9], "lydian": [0, 2, 4, 7, 9], "mixolydian": [0, 2, 4, 7, 9],
    "minor": [0, 3, 5, 7, 10], "dorian": [0, 3, 5, 7, 10], "harm_minor": [0, 3, 5, 7, 10],
}

# one-bar rhythm cells on an 8th-note grid: (start_step, length_steps)
CELLS = {
    "q": [(0, 2), (2, 2), (4, 2), (6, 2)],
    "dot": [(0, 3), (3, 1), (4, 2), (6, 2)],
    "run": [(0, 1), (1, 1), (2, 2), (4, 4)],
    "skip": [(0, 2), (2, 1), (3, 1), (4, 2), (6, 2)],
    "half": [(0, 4), (4, 2), (6, 2)],
    "tres": [(0, 3), (3, 3), (6, 2)],
    "sync": [(1, 1), (2, 2), (4, 1), (5, 1), (6, 2)],
    "long": [(0, 6), (6, 2)],
    "two": [(0, 4), (4, 4)],
    "pick": [(0, 2), (2, 2), (4, 3), (7, 1)],
    "end": [(0, 6)],
    "rest": [],
}
CELL_SETS = {
    "calm": ["half", "two", "long", "q", "dot"],
    "sing": ["q", "dot", "half", "run", "pick", "tres"],
    "busy": ["skip", "run", "sync", "dot", "tres", "q"],
}

# bass patterns on an 8th grid: (step, length_steps, chord_tone)  r=root f=fifth o=octave t=third a=approach
BASS = {
    "half": [(0, 4, "r"), (4, 4, "r")],
    "rootfifth": [(0, 3, "r"), (4, 3, "f")],
    "bounce": [(0, 2, "r"), (3, 1, "r"), (4, 2, "r"), (6, 2, "f")],
    "eighths": [(i, 1, "r") for i in range(8)],
    "octave": [(0, 1, "r"), (1, 1, "o"), (2, 1, "r"), (3, 1, "o"), (4, 1, "r"), (5, 1, "o"), (6, 1, "r"), (7, 1, "o")],
    "walk": [(0, 2, "r"), (2, 2, "t"), (4, 2, "f"), (6, 2, "a")],
    "whole": [(0, 8, "r")],
    "tres": [(0, 3, "r"), (3, 3, "r"), (6, 2, "f")],
}

# arpeggio patterns: indices into chord tones [root, third, fifth, octave]
ARPS = {
    "up8": (8, [0, 1, 2, 3, 0, 1, 2, 3]),
    "updown8": (8, [0, 1, 2, 3, 2, 1, 0, 1]),
    "broken8": (8, [0, 2, 1, 2, 3, 2, 1, 2]),
    "up16": (16, [0, 1, 2, 3] * 4),
    "broken16": (16, [0, 2, 1, 2, 3, 2, 1, 2] * 2),
    "sparse": (8, [0, None, 2, None, 3, None, 2, None]),
    "offbeat": (8, [None, 1, None, 2, None, 3, None, 2]),
}

# drum patterns on a 16th grid
DRUM_PATTERNS = {
    "four": {"kick": [0, 4, 8, 12], "hat": [2, 6, 10, 14], "clap": [4, 12]},
    "backbeat": {"kick": [0, 8, 10], "snare": [4, 12], "hat": [0, 2, 4, 6, 8, 10, 12, 14]},
    "half": {"kick": [0, 10], "snare": [8], "hat": [0, 4, 8, 12]},
    "bossa": {"softkick": [0, 6, 8, 14], "rim": [3, 6, 10, 12], "shaker": [0, 2, 4, 6, 8, 10, 12, 14]},
    "shaker": {"softkick": [0, 8], "shaker": list(range(0, 16, 2)), "wood": [6, 14]},
    "swing": {"softkick": [0, 8], "rim": [4, 12], "brush": [0, 3, 4, 6, 8, 11, 12, 14]},
    "pulse": {"softkick": [0, 4, 8, 12], "shaker": [2, 6, 10, 14]},
    "bounce": {"kick": [0, 6, 8], "clap": [4, 12], "hat": [2, 6, 10, 14], "wood": [3, 11]},
    "march": {"softkick": [0, 8], "snare": [4, 12, 14], "hat": [0, 4, 8, 12]},
    "none": {},
}


class Song:
    """Composes and renders a seamless loop from a small spec dict.

    spec = dict(bpm, root(midi), mode, bars, prog=[scale degrees per bar],
                seed, swing, reverb=dict(decay, bright, wet_db), tracks=[...])
    """

    def __init__(self, spec: dict):
        self.s = spec
        self.bpm = float(spec["bpm"])
        self.root = int(spec["root"])
        self.mode = spec.get("mode", "major")
        self.bars = int(spec.get("bars", 16))
        self.prog = list(spec["prog"])
        self.swing = float(spec.get("swing", 0.0))
        self.rng = np.random.default_rng(int(spec.get("seed", 1)))
        self.beat = 60.0 / self.bpm
        self.bar = self.beat * 4.0
        self.mix = Mix(self.bar * self.bars, loop=True)
        self._cache: dict = {}
        self.log: list = []  # (track, bar, step, midi) - lets render scripts print/inspect the score

    # ---- theory helpers
    def degree(self, d: int) -> int:
        """Scale degree (0-based, may exceed 6 / be negative) -> midi note."""
        sc = MODES[self.mode]
        return self.root + 12 * (d // 7) + sc[d % 7]

    def chord(self, bar: int, seventh=False) -> list[int]:
        d = self.prog[bar % len(self.prog)]
        tones = [self.degree(d), self.degree(d + 2), self.degree(d + 4)]
        if seventh:
            tones.append(self.degree(d + 6))
        return tones

    def step_time(self, bar: int, step: float, grid: int) -> float:
        t = bar * self.bar + step * (self.bar / grid)
        if self.swing > 0.0 and grid >= 8:
            unit = int(round(step * (8 / grid) * 2))  # position in 16ths
            if unit % 4 == 2:  # the off-beat 8th
                t += self.swing * (self.bar / 8.0) * 0.34
        return t

    def _note(self, inst, midi, dur, **kw):
        key = (inst, round(midi, 3), round(dur, 3), tuple(sorted(kw.items())))
        if key not in self._cache:
            self._cache[key] = note(inst, midi, dur, **kw)
        return self._cache[key]

    # ---- tracks
    def _active(self, tr: dict, bar: int) -> bool:
        bars = tr.get("bars")
        return True if bars is None else (bar in bars)

    def pad(self, tr: dict):
        prev = None
        for bar in range(self.bars):
            if not self._active(tr, bar):
                continue
            tones = [m + 12 * tr.get("oct", 0) for m in self.chord(bar, tr.get("seventh", False))]
            tones = self._voice(tones, prev)
            prev = tones
            for k, m in enumerate(tones):
                x = self._note(tr.get("inst", "pad"), m, self.bar * tr.get("hold", 1.0), **tr.get("kw", {}))
                self.mix.add(x, bar * self.bar, tr.get("gain", -20.0), pan=(-0.5, 0.5, 0.0, 0.25)[k % 4] * tr.get("width", 1.0),
                             send=tr.get("send", 0.4))

    def _voice(self, tones, prev):
        """Keep chord tones in a comfortable register, close to the previous voicing."""
        lo, hi = 52, 71
        out = []
        for m in tones:
            while m < lo:
                m += 12
            while m > hi:
                m -= 12
            out.append(m)
        if prev:
            centre = sum(prev) / len(prev)
            out = [m - 12 if (m - centre) > 7 and m - 12 >= lo - 3 else m for m in out]
        return sorted(out)

    def bass(self, tr: dict):
        pat = BASS[tr.get("pattern", "half")]
        for bar in range(self.bars):
            if not self._active(tr, bar):
                continue
            ch = self.chord(bar)
            nxt = self.chord(bar + 1)
            base = ch[0] + 12 * tr.get("oct", -2)
            while base < 36:
                base += 12
            while base > 52:
                base -= 12
            for step, length, tone in pat:
                m = {"r": base, "f": base + (ch[2] - ch[0]) % 12, "o": base + 12,
                     "t": base + (ch[1] - ch[0]) % 12}.get(tone)
                if tone == "a":  # chromatic approach into the next root
                    target = nxt[0] + 12 * tr.get("oct", -2)
                    while target < 36:
                        target += 12
                    while target > 52:
                        target -= 12
                    m = target - 1 if target > base else target + 1
                dur = length * self.bar / 8.0 * tr.get("gate", 0.85)
                x = self._note(tr.get("inst", "bass"), m, dur, **tr.get("kw", {}))
                vel = -1.5 if step % 4 else 0.0
                self.mix.add(x, self.step_time(bar, step, 8), tr.get("gain", -12.0) + vel, send=tr.get("send", 0.0))

    def arp(self, tr: dict):
        grid, idxs = ARPS[tr.get("pattern", "up8")]
        for bar in range(self.bars):
            if not self._active(tr, bar):
                continue
            ch = self.chord(bar)
            tones = [ch[0], ch[1], ch[2], ch[0] + 12]
            tones = [m + 12 * tr.get("oct", 0) for m in tones]
            for i, k in enumerate(idxs):
                if k is None:
                    continue
                dur = self.bar / grid * tr.get("gate", 0.9)
                x = self._note(tr.get("inst", "pluck"), tones[k], dur, **tr.get("kw", {}))
                acc = 0.0 if i % (grid // 4) == 0 else -2.5
                pan = tr.get("pan", 0.0) + (0.25 if i % 2 else -0.25) * tr.get("width", 0.6)
                self.mix.add(x, self.step_time(bar, i, grid), tr.get("gain", -16.0) + acc, pan=pan, send=tr.get("send", 0.25))

    def drums(self, tr: dict):
        pat = DRUM_PATTERNS[tr.get("pattern", "four")]
        fill_every = tr.get("fill_every", 8)
        gains = {"kick": 0.0, "softkick": -1.0, "snare": -3.0, "clap": -4.0, "hat": -9.0, "ohat": -10.0,
                 "shaker": -8.0, "rim": -6.0, "tom": -4.0, "wood": -8.0, "brush": -6.0}
        for bar in range(self.bars):
            if not self._active(tr, bar):
                continue
            hits = {k: list(v) for k, v in pat.items()}
            if fill_every and (bar + 1) % fill_every == 0 and pat:
                fill = "tom" if ("kick" in pat or "snare" in pat) else "wood"
                hits.setdefault(fill, [])
                hits[fill] = sorted(set(hits[fill]) | {12, 14, 15})
            for name, steps in hits.items():
                for st in steps:
                    x = DRUMS[name]() if name != "tom" else drum_tom(170.0 - 12.0 * (st - 12))
                    if name == "wood" and fill_every and (bar + 1) % fill_every == 0 and st >= 12:
                        x = drum_wood(700.0 + 90.0 * (st - 12))
                    hum = float(self.rng.uniform(-1.2, 0.6))
                    acc = 0.0 if st % 4 == 0 else -1.5
                    pan = {"hat": 0.25, "ohat": 0.25, "shaker": -0.3, "rim": 0.2, "wood": -0.2, "brush": 0.15, "clap": -0.05}.get(name, 0.0)
                    self.mix.add(x, self.step_time(bar, st, 16), tr.get("gain", -14.0) + gains.get(name, -6.0) + hum + acc,
                                 pan=pan, send=tr.get("send", 0.06))

    def melody(self, tr: dict):
        """Motif-based pentatonic melody: 4-bar phrases A A' B A'' with chord-tone anchors."""
        rng = np.random.default_rng(int(self.s.get("seed", 1)) * 7919 + int(tr.get("seed", 0)))
        penta = PENTA[self.mode]
        oct_shift = 12 * tr.get("oct", 1)
        lo = self.root + oct_shift - 3
        hi = lo + 17
        ladder = [m for m in range(lo - 12, hi + 13) if (m - self.root) % 12 in penta]
        cells = CELL_SETS[tr.get("style", "sing")]
        rest_p = tr.get("rest", 0.12)

        def nearest(target, pool):
            return min(pool, key=lambda m: (abs(m - target), m))

        def chord_pool(bar):
            pcs = {(m - self.root) % 12 for m in self.chord(bar)}
            return [m for m in range(lo, hi + 1) if (m - self.root) % 12 in pcs]

        def make_motif():
            cell = cells[int(rng.integers(len(cells)))]
            steps = [int(rng.choice([-2, -1, -1, 0, 1, 1, 2])) for _ in CELLS[cell]]
            return cell, steps

        motif_a, motif_b, motif_c = make_motif(), make_motif(), make_motif()
        while motif_b[0] == motif_a[0]:
            motif_b = make_motif()
        phrase_forms = [[motif_a, motif_b, motif_a, None], [motif_a, motif_b, motif_c, None],
                        [motif_c, motif_a, motif_c, None], [motif_a, motif_b, motif_c, None]]
        cur = nearest(self.root + oct_shift + 4, ladder)
        gain = tr.get("gain", -12.0)
        for bar in range(self.bars):
            if not self._active(tr, bar):
                continue
            phrase, pos = (bar // 4) % 4, bar % 4
            m = phrase_forms[phrase][pos]
            last_bar_of_loop = bar == self.bars - 1
            if m is None:  # cadence bar: one long note that resolves
                pool = chord_pool(bar)
                target = nearest(cur, pool)
                if last_bar_of_loop or (bar + 1) % 8 == 0:
                    roots = [p for p in pool if (p - self.chord(bar)[0]) % 12 == 0] or pool
                    target = nearest(cur, roots)
                cur = target
                self.log.append(("melody", bar, 0, cur))
                x = self._note(tr.get("inst", "bell"), cur, self.bar * 0.7, **tr.get("kw", {}))
                self.mix.add(x, self.step_time(bar, 0, 8), gain, pan=tr.get("pan", 0.0), send=tr.get("send", 0.3))
                continue
            cell, steps = m
            if rng.random() < rest_p and pos == 2:
                continue
            for (start, length), stp in zip(CELLS[cell], steps):
                i = ladder.index(nearest(cur, ladder))
                i = int(np.clip(i + stp, 0, len(ladder) - 1))
                cand = ladder[i]
                if cand < lo or cand > hi:
                    cand = nearest(cand - 12 if cand > hi else cand + 12, ladder)
                if start in (0, 4):  # strong beats lean on chord tones
                    cand = nearest(cand, chord_pool(bar))
                cur = cand
                self.log.append(("melody", bar, start, cur))
                dur = length * self.bar / 8.0 * tr.get("gate", 0.92)
                x = self._note(tr.get("inst", "bell"), cur, dur, **tr.get("kw", {}))
                jitter = float(rng.uniform(-0.004, 0.004))
                vel = float(rng.uniform(-1.5, 0.5)) + (0.0 if start in (0, 4) else -1.0)
                self.mix.add(x, self.step_time(bar, start, 8) + jitter, gain + vel, pan=tr.get("pan", 0.0),
                             send=tr.get("send", 0.3))

    def render(self) -> np.ndarray:
        for tr in self.s["tracks"]:
            getattr(self, tr["type"])(tr)
        rv = self.s.get("reverb", {})
        ir = make_ir(rv.get("decay", 1.5), rv.get("bright", 0.5), seed=int(self.s.get("seed", 1)))
        return self.mix.render(ir, wet_db=rv.get("wet_db", -7.0), peak_db=self.s.get("peak_db", -3.0),
                               drive=self.s.get("drive", 0.25))


# --------------------------------------------------------------------------
# 5. sound-effect library - every function returns mono float audio
# --------------------------------------------------------------------------
def _mono(parts) -> np.ndarray:
    """Mix (samples, start_seconds, gain_db) parts down to one mono buffer."""
    m = Mix(0.05)
    for x, t, g in parts:
        m.add(x, t, g)
    return m.dry.mean(axis=1) * math.sqrt(2.0)


def _seq(notes, gap, inst="bell", last_hold=0.35, gain_step=0.0, **kw):
    """Play midi notes one after another `gap` seconds apart."""
    m = Mix(0.1)
    for i, n_ in enumerate(notes):
        chord = n_ if isinstance(n_, (list, tuple)) else [n_]
        for c in chord:
            d = last_hold if i == len(notes) - 1 else gap * 0.9
            m.add(note(inst, c, d, **kw), i * gap, gain_step * i - 3.0 * (len(chord) - 1))
    return m.dry.mean(axis=1) * math.sqrt(2.0)


class SFX:
    """Factory for sound effects.  `key` (midi) and `voice` give each game its own colour."""

    def __init__(self, key=72, voice="bell", scale="major"):
        self.key = key
        self.voice = voice
        self.penta = PENTA[scale]
        self.mode = MODES[scale]

    def deg(self, d: int) -> int:
        return self.key + 12 * (d // 5) + self.penta[d % 5]

    def _kw(self, ring=0.22) -> dict:
        """Keep bell voices short enough for UI feedback."""
        return {"tau": ring} if self.voice == "bell" else {}

    # ---- interface
    def tap(self):
        n = secs(0.07)
        x = np.sin(_phase(glide(hz(self.key + 7), hz(self.key + 2), n), n)) * perc(n, 0.001, 0.018)
        return _mono([(x, 0.0, -3.0), (drum_wood(hz(self.key + 12)), 0.0, -12.0)])

    def back(self):
        n = secs(0.09)
        return np.sin(_phase(glide(hz(self.key), hz(self.key - 5), n), n)) * perc(n, 0.001, 0.025) * 0.7

    def toggle(self, on=True):
        a, b = (self.key + 4, self.key + 9) if on else (self.key + 9, self.key + 4)
        return _seq([a, b], 0.055, "xylo", last_hold=0.1)

    def tick(self):
        return drum_wood(hz(self.key + 19)) * 0.8

    def pickup(self, step=0):
        """Collectable blip; `step` walks up the pentatonic scale for combos."""
        base = self.deg(step)
        return _seq([base + 12, base + 19], 0.045, self.voice, last_hold=0.16, **self._kw(0.12))

    def coin(self):
        return _seq([self.key + 11, self.key + 16], 0.07, "xylo", last_hold=0.3) * 0.9

    def success(self):
        k = self.key
        return _seq([k, k + 4, k + 7, k + 12], 0.075, self.voice, last_hold=0.45, **self._kw(0.26))

    def perfect(self):
        k = self.key
        base = _seq([k + 7, k + 12, k + 16, k + 19, k + 24], 0.055, "bell", last_hold=0.6, tau=0.3)
        rng = np.random.default_rng(4)
        m = Mix(0.1)
        m.add(base, 0.0)
        for i in range(7):  # sparkle
            m.add(inst_bell(hz(k + 24 + int(rng.choice([0, 4, 7, 12]))), 0.05, tau=0.12), 0.12 + i * 0.05, -14.0)
        return m.dry.mean(axis=1) * math.sqrt(2.0)

    def error(self):
        """Gentle 'not that' - two soft low notes, never a harsh buzzer."""
        k = self.key - 12
        x = _seq([k + 3, k], 0.11, "marimba", last_hold=0.2)
        return lowpass(x, 2500.0) * 0.9

    def lose(self):
        k = self.key - 5
        mode3 = 3
        return _seq([k + 7, k + mode3, k], 0.2, "epiano", last_hold=0.7) * 0.9

    def win(self):
        k = self.key
        return _seq([k, k + 4, k + 7, [k + 12, k + 16, k + 7]], 0.13, self.voice, last_hold=0.9, **self._kw(0.42))

    def unlock(self):
        seq = [self.deg(i) for i in (0, 1, 2, 3, 4, 5)] + [[self.deg(5) + 0, self.deg(7), self.deg(5) + 12]]
        return _seq(seq, 0.06, "bell", last_hold=0.9, tau=0.36)

    def star(self, i=0):
        return _seq([self.deg(2 + i * 2) + 12], 0.05, "bell", last_hold=0.35, tau=0.2)

    def warning(self):
        m = Mix(0.1)
        for i in range(4):
            f = hz(self.key + (9 if i % 2 == 0 else 4))
            n = secs(0.09)
            m.add(osc("tri", f, n) * perc(n, 0.004, 0.06), i * 0.11, -3.0)
        return m.dry.mean(axis=1) * math.sqrt(2.0)

    def countdown(self, final=False):
        f = hz(self.key + (12 if final else 0))
        n = secs(0.3 if final else 0.12)
        return (np.sin(_phase(f, n)) + 0.3 * np.sin(_phase(f * 2, n))) * perc(n, 0.002, 0.12 if final else 0.04) * 0.6

    # ---- movement
    def jump(self):
        n = secs(0.16)
        f = glide(hz(self.key - 7), hz(self.key + 7), n)
        w = "square" if self.voice == "chip" else "sine"
        x = osc(w, f, n) * perc(n, 0.003, 0.07)
        return (lowpass(x, 5000.0) if w == "square" else x) * 0.55

    def land(self):
        n = secs(0.14)
        thud = np.sin(_phase(glide(150.0, 62.0, n), n)) * perc(n, 0.001, 0.04)
        dust = lowpass(noise(n, 31), 1800.0) * perc(n, 0.001, 0.02) * 0.45
        return (thud + dust) * 0.8

    def whoosh(self, up=True):
        n = secs(0.34)
        fc = glide(500.0, 3200.0, n) if up else glide(3200.0, 500.0, n)
        env = np.sin(np.linspace(0.0, math.pi, n)) ** 1.6
        return svf(noise(n, 32), fc, q=2.2, mode="bp") * env * 0.9

    def zip(self):
        """Rope/zip-line: fast bright rising sweep with a little grit."""
        n = secs(0.2)
        f = glide(380.0, 2300.0, n)
        x = osc("saw", f, n) * 0.5 + svf(noise(n, 33), f * 1.5, q=4.0) * 0.8
        return lowpass(x, 7000.0) * perc(n, 0.004, 0.09) * 0.6

    def swing(self):
        n = secs(0.28)
        return svf(noise(n, 34), glide(900.0, 300.0, n), q=1.6) * (np.sin(np.linspace(0, math.pi, n)) ** 2) * 0.7

    def boing(self):
        n = secs(0.42)
        t = np.arange(n) / SR
        f = hz(self.key - 12) * (1.0 + 0.45 * np.exp(-t / 0.09) * np.sin(TAU * 13.0 * t)) * (1.0 + 0.5 * np.exp(-t / 0.05))
        return np.sin(_phase(f, n)) * perc(n, 0.003, 0.14) * 0.7

    def squish(self):
        n = secs(0.2)
        t = np.arange(n) / SR
        a = np.sin(_phase(glide(420.0, 130.0, n), n)) * (1.0 + 0.6 * np.sin(TAU * 38.0 * t)) * 0.5
        b = lowpass(noise(n, 35), 1400.0) * 0.5
        return (a + b) * perc(n, 0.004, 0.06) * 0.7

    def pop(self, pitch=0):
        n = secs(0.075)
        f0 = hz(self.key - 5 + pitch)
        x = np.sin(_phase(glide(f0, f0 * 2.8, n), n)) * perc(n, 0.001, 0.02)
        return x * 0.8 + highpass(noise(n, 36), 4000.0) * perc(n, 0.0005, 0.004) * 0.25

    def drop(self):
        """Water-drop plink."""
        n = secs(0.16)
        f = np.concatenate([glide(900.0, 1900.0, n // 4), np.full(n - n // 4, 1900.0)])
        return np.sin(_phase(f, n)) * perc(n, 0.001, 0.045) * 0.6

    def splash(self):
        n = secs(0.55)
        body = svf(noise(n, 37), glide(3000.0, 500.0, n), q=1.0, mode="lp") * perc(n, 0.004, 0.16)
        rng = np.random.default_rng(38)
        m = Mix(0.6)
        m.add(body, 0.0, -2.0)
        for i in range(7):
            f = float(rng.uniform(700.0, 2200.0))
            k = secs(0.05)
            m.add(np.sin(_phase(glide(f, f * 1.6, k), k)) * perc(k, 0.001, 0.015), 0.04 + i * 0.045 + float(rng.uniform(0, 0.02)), -12.0)
        return m.dry.mean(axis=1) * math.sqrt(2.0)

    # ---- impacts / materials
    def thud(self):
        n = secs(0.2)
        return (np.sin(_phase(glide(120.0, 48.0, n), n)) * perc(n, 0.001, 0.06) +
                lowpass(noise(n, 39), 900.0) * perc(n, 0.001, 0.03) * 0.5) * 0.9

    def clink(self):
        """Small metal object."""
        n = secs(0.3)
        t = np.arange(n) / SR
        x = sum(a * np.sin(TAU * f * t) * np.exp(-t / d) for f, a, d in
                ((2140.0, 1.0, 0.07), (3370.0, 0.6, 0.05), (5230.0, 0.35, 0.03), (1280.0, 0.4, 0.09)))
        return x * perc(n, 0.0005, 0.2) * 0.35

    def clank(self):
        """Large metal object."""
        n = secs(0.5)
        t = np.arange(n) / SR
        x = sum(a * np.sin(TAU * f * t) * np.exp(-t / d) for f, a, d in
                ((310.0, 1.0, 0.16), (523.0, 0.7, 0.12), (877.0, 0.5, 0.09), (1410.0, 0.3, 0.06), (2290.0, 0.2, 0.04)))
        x += lowpass(noise(n, 40), 2500.0) * perc(n, 0.0005, 0.015) * 0.6
        return x * perc(n, 0.0005, 0.3) * 0.4

    def crumble(self):
        rng = np.random.default_rng(41)
        m = Mix(0.5)
        for i in range(9):
            k = secs(float(rng.uniform(0.03, 0.07)))
            g = bandpass(noise(k, 42 + i), 250.0, float(rng.uniform(1200.0, 3500.0))) * perc(k, 0.001, 0.02)
            m.add(g, i * 0.035 + float(rng.uniform(0, 0.015)), -2.0 - i * 0.9)
        return m.dry.mean(axis=1) * math.sqrt(2.0)

    def dig(self):
        n = secs(0.09)
        return bandpass(noise(n, 43), 300.0, 2600.0) * perc(n, 0.002, 0.025) * 0.8

    def paper(self):
        """Fold / rustle."""
        n = secs(0.2)
        rng = np.random.default_rng(44)
        am = np.interp(np.arange(n), np.linspace(0, n, 14), rng.uniform(0.1, 1.0, 14))
        return highpass(noise(n, 45), 2600.0) * am * (np.sin(np.linspace(0, math.pi, n)) ** 1.2) * 0.5

    def stamp(self):
        return _mono([(self.thud()[: secs(0.16)], 0.0, -2.0), (drum_wood(420.0), 0.0, -4.5)])

    def page(self):
        n = secs(0.3)
        return svf(noise(n, 46), glide(1500.0, 5200.0, n), q=0.9, mode="bp") * (np.sin(np.linspace(0, math.pi, n)) ** 2.5) * 0.55

    def sizzle(self):
        n = secs(0.5)
        rng = np.random.default_rng(47)
        am = np.interp(np.arange(n), np.linspace(0, n, 60), rng.uniform(0.3, 1.0, 60))
        return highpass(noise(n, 48), 4200.0) * am * perc(n, 0.02, 0.2) * 0.4

    def steam(self):
        n = secs(0.45)
        return bandpass(noise(n, 49), 2800.0, 9000.0) * perc(n, 0.02, 0.13) * 0.45

    def squeak(self):
        n = secs(0.12)
        f = np.concatenate([glide(1500.0, 2500.0, n // 2), glide(2500.0, 1900.0, n - n // 2)])
        return np.sin(_phase(f, n)) * (np.sin(np.linspace(0, math.pi, n)) ** 0.8) * 0.45

    def chirp(self):
        return np.concatenate([self.squeak() * 0.8, np.zeros(secs(0.04)), self.squeak()])

    # ---- machines / magic
    def engine(self, dur=0.6):
        n = secs(dur)
        t = np.arange(n) / SR
        f = glide(70.0, 130.0, n)
        x = lowpass(osc("saw", f, n), 600.0) * (0.7 + 0.3 * np.sin(TAU * 27.0 * t))
        return x * (np.sin(np.linspace(0, math.pi, n)) ** 0.5) * 0.7

    def boost(self):
        n = secs(0.6)
        x = svf(noise(n, 50), glide(400.0, 2600.0, n), q=1.4, mode="bp") + 0.4 * lowpass(osc("saw", glide(90.0, 260.0, n), n), 900.0)
        return x * perc(n, 0.02, 0.25) * 0.8

    def magnet(self):
        n = secs(0.3)
        t = np.arange(n) / SR
        f = glide(140.0, 420.0, n)
        x = np.sin(_phase(f, n)) * (1.0 + 0.5 * np.sin(TAU * 31.0 * t)) + 0.3 * osc("tri", f * 2.0, n)
        return x * (np.sin(np.linspace(0, math.pi, n)) ** 1.2) * 0.45

    def portal(self):
        n = secs(0.4)
        t = np.arange(n) / SR
        f = hz(self.key) * (1.0 + 0.5 * np.sin(TAU * 9.0 * t) * np.exp(-t / 0.2))
        x = np.sin(_phase(f, n)) * np.sin(TAU * 31.0 * t + 1.0) + 0.5 * np.sin(_phase(glide(300.0, 1500.0, n), n))
        return x * (np.sin(np.linspace(0, math.pi, n)) ** 1.1) * 0.5

    def laser(self):
        n = secs(0.18)
        return osc("tri", glide(1900.0, 380.0, n), n) * perc(n, 0.001, 0.06) * 0.5

    def alarm(self):
        m = Mix(0.1)
        for i in range(3):
            n = secs(0.13)
            m.add(lowpass(osc("square", glide(620.0, 880.0, n), n), 4000.0) * perc(n, 0.004, 0.1), i * 0.16, -4.0)
        return m.dry.mean(axis=1) * math.sqrt(2.0)

    def horn(self):
        """Distant ship / train horn."""
        n = secs(0.9)
        x = lowpass(osc("saw", 147.0, n) + osc("saw", 185.0, n), 900.0)
        env = adsr(secs(0.55), a=0.08, d=0.3, s=0.85, r=0.34)[:n]
        return x[: len(env)] * env * 0.5

    def bellring(self):
        return inst_bell(hz(self.key - 12), 0.2, bright=1.0, tau=0.75)

    def shutter(self):
        a = drum_wood(1500.0)
        return np.concatenate([a, np.zeros(secs(0.05)), drum_rim() * 0.8])

    def rewind(self):
        n = secs(0.45)
        t = np.arange(n) / SR
        return osc("tri", glide(1400.0, 300.0, n), n) * (0.6 + 0.4 * np.sin(TAU * 22.0 * t)) * (np.sin(np.linspace(0, math.pi, n)) ** 0.8) * 0.4

    def heartbeat(self):
        k = drum_kick(0.1, 46.0)
        return np.concatenate([k, np.zeros(secs(0.03)), k * 0.7])

    def chime(self, i=0):
        """Single pentatonic bell note - use i = 0..9 for musical sequences."""
        return inst_bell(hz(self.deg(i)), 0.1, bright=0.7, tau=0.3)

    def mallet(self, i=0):
        return inst_marimba(hz(self.deg(i)), 0.1)

    def wind(self, dur=1.2):
        n = secs(dur)
        t = np.arange(n) / SR
        fc = 700.0 + 500.0 * np.sin(TAU * 0.9 * t)
        return svf(noise(n, 51), fc, q=1.3, mode="bp") * (np.sin(np.linspace(0, math.pi, n)) ** 1.2) * 0.8


# --------------------------------------------------------------------------
# 6. output
# --------------------------------------------------------------------------
def finish_sfx(x: np.ndarray, loud_db=-15.0, peak_db=-1.5, verb=0.0, max_len=None, seed=2) -> np.ndarray:
    """Trim, de-click, optionally add a touch of room, then level.  Mono out.

    Levelling targets the RMS of the loudest 60 ms (so a sustained squeak and a
    sharp click feel equally loud) and never lets the peak exceed peak_db."""
    x = np.asarray(x, dtype=np.float64)
    if verb > 0.0:
        ir = make_ir(0.6, 0.6, 0.004, seed).mean(axis=1)
        x = np.concatenate([x, np.zeros(len(ir))])
        x = x + signal.fftconvolve(x, ir)[: len(x)] * verb
    x = highpass(x, 60.0)
    env = np.abs(x)
    keep = np.nonzero(env > env.max() * 0.008)[0]
    if len(keep):
        x = x[: min(len(x), keep[-1] + secs(0.03))]
    if max_len is not None:
        x = x[: secs(max_len)]
    x = fade(x, 0.001, min(0.03, len(x) / SR * 0.3))
    win = min(len(x), secs(0.06))
    power = np.convolve(x ** 2, np.ones(win) / win, mode="valid").max()
    gain = db(loud_db) / (math.sqrt(power) + 1e-12)
    gain = min(gain, db(peak_db) / (np.abs(x).max() + 1e-12))
    return x * gain


def save_wav(path: str, x: np.ndarray):
    import soundfile as sf
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    sf.write(path, np.clip(x, -1.0, 1.0), SR, subtype="PCM_16")


def save_ogg(path: str, x: np.ndarray, quality=0.4):
    import soundfile as sf
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    sf.write(path, np.clip(x, -1.0, 1.0), SR, format="OGG", subtype="VORBIS", compression_level=1.0 - quality)


def stats(x: np.ndarray) -> dict:
    """Numeric sanity report used by the render scripts (no listening tests here)."""
    m = x if x.ndim == 1 else x.mean(axis=1)
    spec = np.abs(np.fft.rfft(m * np.hanning(len(m))))
    freqs = np.fft.rfftfreq(len(m), 1.0 / SR)
    tot = spec.sum() + 1e-12
    return {
        "sec": round(len(m) / SR, 3),
        "peak_db": round(20 * math.log10(np.abs(x).max() + 1e-12), 2),
        "rms_db": round(20 * math.log10(math.sqrt(float((m ** 2).mean())) + 1e-12), 2),
        "dc": round(float(m.mean()), 5),
        "centroid_hz": int((spec * freqs).sum() / tot),
        "edge": round(float(max(abs(m[0]), abs(m[-1]))), 4),
    }
