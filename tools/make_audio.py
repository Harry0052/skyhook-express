"""Renders every sound in assets/audio for Skyhook Express.

All audio is synthesised from scratch by tools/audiokit.py (no samples, no
third-party recordings), so it is original and reproducible:

    python3 tools/make_audio.py          # needs numpy, scipy, soundfile

Sound effects are 16-bit mono WAV; the music loop is stereo Ogg Vorbis.
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np

import audiokit as ak

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "audio")
KEY = 74  # D5 - the theme is in D mixolydian, so every chime agrees with the music
fx = ak.SFX(key=KEY, voice="bell", scale="major")
chip = ak.SFX(key=KEY, voice="xylo", scale="major")


def mono(parts):
    return ak._mono(parts)


SOUNDS = {
    # --- interface
    "tap": (fx.tap(), dict(loud_db=-19)),
    "back": (fx.back(), dict(loud_db=-19)),
    "toggle_on": (fx.toggle(True), dict(loud_db=-19, max_len=0.25)),
    "toggle_off": (fx.toggle(False), dict(loud_db=-19, max_len=0.25)),
    "equip": (chip.pickup(1), dict(loud_db=-17, max_len=0.3)),
    "buy": (fx.unlock(), dict(loud_db=-15, verb=0.25)),
    "new_best": (fx.win(), dict(loud_db=-15, verb=0.3)),
    # --- the run
    "attach": (fx.zip(), dict(loud_db=-16)),
    "release": (fx.whoosh(True), dict(loud_db=-20)),
    "perfect_release": (fx.perfect(), dict(loud_db=-15, verb=0.2)),
    "land": (fx.land(), dict(loud_db=-16)),
    "perfect_land": (mono([(fx.land(), 0.0, -8.0), (fx.chime(2), 0.0, 0.0), (fx.chime(4), 0.05, -2.0)]), dict(loud_db=-15, max_len=0.6)),
    "pickup": (fx.pickup(2), dict(loud_db=-16, max_len=0.32)),
    "deliver": (fx.success(), dict(loud_db=-15, verb=0.2)),
    "tier": (mono([(fx.star(0), 0.0, 0.0), (fx.star(1), 0.09, 0.0), (fx.star(2), 0.18, 0.0)]), dict(loud_db=-15, max_len=0.9, verb=0.2)),
    "block": (mono([(chip.mallet(2), 0.0, 0.0), (chip.mallet(4), 0.1, 0.0), (chip.mallet(7), 0.2, 0.0)]), dict(loud_db=-16, max_len=0.8)),
    "miss": (fx.error(), dict(loud_db=-21, max_len=0.35)),
    "fastdrop": (fx.whoosh(False), dict(loud_db=-17)),
    "bonk": (mono([(fx.thud(), 0.0, 0.0), (fx.clank(), 0.0, -9.0)]), dict(loud_db=-15, max_len=0.4)),
    "die": (fx.lose(), dict(loud_db=-15, verb=0.2)),
}

THEME = dict(
    bpm=124, root=62, mode="mixolydian", bars=16, seed=11, prog=[0, 0, 3, 4, 0, 5, 3, 4],
    reverb=dict(decay=1.1, bright=0.6, wet_db=-9), peak_db=-4.0,
    tracks=[
        dict(type="pad", gain=-25, send=0.5, kw=dict(cutoff=1800.0)),
        dict(type="bass", pattern="bounce", gain=-11),
        dict(type="arp", inst="pluck", pattern="broken16", gain=-17, oct=1, send=0.25, kw=dict(bright=0.7, t60=0.7)),
        dict(type="melody", inst="chip", style="busy", gain=-15, oct=1, send=0.3),
        dict(type="drums", pattern="bounce", gain=-13),
    ],
)


def main():
    os.makedirs(OUT, exist_ok=True)
    print(f"{'sound':16s} {'sec':>5s} {'peak':>7s} {'rms':>7s} {'centroid':>9s}")
    for name, (raw, opts) in SOUNDS.items():
        x = ak.finish_sfx(raw, **opts)
        assert np.isfinite(x).all() and len(x) > 200, name
        ak.save_wav(os.path.join(OUT, name + ".wav"), x)
        st = ak.stats(x)
        print(f"{name:16s} {st['sec']:5.2f} {st['peak_db']:7.1f} {st['rms_db']:7.1f} {st['centroid_hz']:9d}")
    song = ak.Song(THEME).render()
    assert np.isfinite(song).all()
    ak.save_ogg(os.path.join(OUT, "theme.ogg"), song)
    st = ak.stats(song)
    print(f"{'theme (music)':16s} {st['sec']:5.2f} {st['peak_db']:7.1f} {st['rms_db']:7.1f} {st['centroid_hz']:9d}")


if __name__ == "__main__":
    main()
