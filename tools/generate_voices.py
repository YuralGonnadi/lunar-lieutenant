#!/usr/bin/env python3
"""
Lunar Lieutenant — Futuristic Ship-AI Voice Generator & Studio Mastering Pipeline
Persona: Warm, deeper alto ship/tactical helper AI (FRIDAY / Killjoys Lucy / Moonbase Commander)
with deep bass warmth and sleek low-passed futuristic stereo echo.

Provider priority:
  1. Groq API (`canopylabs/orpheus-v1-english`, voice `diana`) when GROQ_API_KEY env var is set
     and org terms have been accepted on console.groq.com.
  2. Graceful fallback to `edge-tts` (`en-US-AvaMultilingualNeural`, deep warm alto pitch=-12Hz,
     relaxed rate=-3%, American English "LOO-tenant" pronunciation).

Security: NEVER hardcode API keys in this file. Pass GROQ_API_KEY via environment only.
"""

import asyncio
import io
import json
import math
import os
import tempfile
import urllib.error
import urllib.request
from pathlib import Path

import edge_tts
import numpy as np
import soundfile as sf
from scipy import signal

REPO_ROOT = Path(__file__).resolve().parent.parent
VOICE_DIR = REPO_ROOT / "assets" / "audio" / "voice"
TARGET_SR = 44100

GROQ_TTS_URL = "https://api.groq.com/openai/v1/audio/speech"
GROQ_TTS_MODEL = "canopylabs/orpheus-v1-english"
GROQ_TTS_VOICE = "diana"

FALLBACK_VOICE = "en-US-AvaMultilingualNeural"

VOICE_SPECS = [
    # --- 6 Crisp Iconic Opening / Menu Voices (FRIDAY / Lucy / Moonbase Commander style) ---
    {
        "file": "single_player.mp3",
        "role": "Ship AI (Single Player)",
        "groq_voice": GROQ_TTS_VOICE,
        "fallback_voice": FALLBACK_VOICE,
        "rate": "-3%",
        "pitch": "-12Hz",
        "flavor": "bridge",
        "text": "Single Player.",
    },
    {
        "file": "multiplayer.mp3",
        "role": "Ship AI (Multiplayer)",
        "groq_voice": GROQ_TTS_VOICE,
        "fallback_voice": FALLBACK_VOICE,
        "rate": "-3%",
        "pitch": "-12Hz",
        "flavor": "bridge",
        "text": "Multiplayer.",
    },
    {
        "file": "map_editor.mp3",
        "role": "Ship AI (Map Editor)",
        "groq_voice": GROQ_TTS_VOICE,
        "fallback_voice": FALLBACK_VOICE,
        "rate": "-3%",
        "pitch": "-12Hz",
        "flavor": "bridge",
        "text": "Map Editor.",
    },
    {
        "file": "options.mp3",
        "role": "Ship AI (Options)",
        "groq_voice": GROQ_TTS_VOICE,
        "fallback_voice": FALLBACK_VOICE,
        "rate": "-3%",
        "pitch": "-12Hz",
        "flavor": "bridge",
        "text": "Options.",
    },
    {
        "file": "replay_theatre.mp3",
        "role": "Ship AI (Replay Theatre)",
        "groq_voice": GROQ_TTS_VOICE,
        "fallback_voice": FALLBACK_VOICE,
        "rate": "-3%",
        "pitch": "-12Hz",
        "flavor": "bridge",
        "text": "Replay Theatre.",
    },
    {
        "file": "launching_game.mp3",
        "role": "Ship AI (Launching Game)",
        "groq_voice": GROQ_TTS_VOICE,
        "fallback_voice": FALLBACK_VOICE,
        "rate": "-5%",
        "pitch": "-13Hz",
        "flavor": "bridge",
        "text": "Launching game...",
    },
    # --- 4 Concise, Warm Faction Turn Voices (American "LOO-tenant") ---
    {
        "file": "turn_ironworks.mp3",
        "role": "Ship AI — Ironworks Turn",
        "groq_voice": GROQ_TTS_VOICE,
        "fallback_voice": FALLBACK_VOICE,
        "rate": "-4%",
        "pitch": "-14Hz",
        "flavor": "ironworks",
        "text": "Ironworks online. Your turn, Lieutenant.",
    },
    {
        "file": "turn_biosphere.mp3",
        "role": "Ship AI — Biosphere Turn",
        "groq_voice": GROQ_TTS_VOICE,
        "fallback_voice": FALLBACK_VOICE,
        "rate": "-3%",
        "pitch": "-11Hz",
        "flavor": "biosphere",
        "text": "Biosphere online. Your turn, Lieutenant.",
    },
    {
        "file": "turn_aetherium.mp3",
        "role": "Ship AI — Aetherium Turn",
        "groq_voice": GROQ_TTS_VOICE,
        "fallback_voice": FALLBACK_VOICE,
        "rate": "-2%",
        "pitch": "-10Hz",
        "flavor": "aetherium",
        "text": "Aetherium online. Your turn, Lieutenant.",
    },
    {
        "file": "turn_rustbelt.mp3",
        "role": "Ship AI — Rustbelt Turn",
        "groq_voice": GROQ_TTS_VOICE,
        "fallback_voice": FALLBACK_VOICE,
        "rate": "-4%",
        "pitch": "-15Hz",
        "flavor": "rustbelt",
        "text": "Rustbelt online. Your turn, Lieutenant.",
    },
    # --- 6 Concise Urgent Bridge-AI Cataclysmic Weather Callouts ---
    {
        "file": "weather_solar_flare.mp3",
        "role": "Ship AI Alert (Solar Flare)",
        "groq_voice": GROQ_TTS_VOICE,
        "fallback_voice": FALLBACK_VOICE,
        "rate": "-1%",
        "pitch": "-11Hz",
        "flavor": "alert",
        "text": "Solar flare incoming.",
    },
    {
        "file": "weather_meteor_shower.mp3",
        "role": "Ship AI Alert (Meteor Shower)",
        "groq_voice": GROQ_TTS_VOICE,
        "fallback_voice": FALLBACK_VOICE,
        "rate": "-1%",
        "pitch": "-11Hz",
        "flavor": "alert",
        "text": "Meteor shower detected.",
    },
    {
        "file": "weather_storm_squall.mp3",
        "role": "Ship AI Alert (Storm Squall)",
        "groq_voice": GROQ_TTS_VOICE,
        "fallback_voice": FALLBACK_VOICE,
        "rate": "-1%",
        "pitch": "-11Hz",
        "flavor": "alert",
        "text": "Storm front inbound.",
    },
    {
        "file": "weather_lightning_storm.mp3",
        "role": "Ship AI Alert (Lightning Storm)",
        "groq_voice": GROQ_TTS_VOICE,
        "fallback_voice": FALLBACK_VOICE,
        "rate": "-1%",
        "pitch": "-11Hz",
        "flavor": "alert",
        "text": "Ion storm striking sector.",
    },
    {
        "file": "weather_seismic_quake.mp3",
        "role": "Ship AI Alert (Seismic Quake)",
        "groq_voice": GROQ_TTS_VOICE,
        "fallback_voice": FALLBACK_VOICE,
        "rate": "-1%",
        "pitch": "-11Hz",
        "flavor": "alert",
        "text": "Seismic tremor detected.",
    },
    {
        "file": "weather_cryo_geyser.mp3",
        "role": "Ship AI Alert (Cryo Geyser)",
        "groq_voice": GROQ_TTS_VOICE,
        "fallback_voice": FALLBACK_VOICE,
        "rate": "-1%",
        "pitch": "-11Hz",
        "flavor": "alert",
        "text": "Cryo geyser erupting.",
    },
]


def peaking_biquad(sr: int, freq: float, q: float, gain_db: float):
    """Audio EQ Cookbook peaking filter (returns b, a)."""
    a_lin = 10.0 ** (gain_db / 40.0)
    w0 = 2.0 * math.pi * freq / sr
    cw = math.cos(w0)
    sw = math.sin(w0)
    alpha = sw / (2.0 * max(0.1, q))
    b0 = 1.0 + alpha * a_lin
    b1 = -2.0 * cw
    b2 = 1.0 - alpha * a_lin
    a0 = 1.0 + alpha / a_lin
    a1 = -2.0 * cw
    a2 = 1.0 - alpha / a_lin
    return np.array([b0 / a0, b1 / a0, b2 / a0]), np.array([1.0, a1 / a0, a2 / a0])


def apply_peaking(x: np.ndarray, sr: int, freq: float, q: float, gain_db: float) -> np.ndarray:
    b, a = peaking_biquad(sr, freq, q, gain_db)
    return signal.lfilter(b, a, x)


def trim_silence(x: np.ndarray, sr: int, thresh: float = 0.010, lead_ms: float = 18.0, trail_ms: float = 65.0) -> np.ndarray:
    mag = np.abs(x)
    idx = np.where(mag > thresh)[0]
    if idx.size == 0:
        return x
    lead = int(sr * lead_ms / 1000.0)
    trail = int(sr * trail_ms / 1000.0)
    i0 = max(0, int(idx[0]) - lead)
    i1 = min(len(x), int(idx[-1]) + trail)
    y = x[i0:i1].copy()
    fi = min(len(y), int(sr * 0.008))
    fo = min(len(y), int(sr * 0.022))
    if fi > 1:
        y[:fi] *= np.linspace(0.0, 1.0, fi, dtype=np.float32)
    if fo > 1:
        y[-fo:] *= np.linspace(1.0, 0.0, fo, dtype=np.float32)
    return y


def compress_vocal(x: np.ndarray, sr: int, thresh_db: float = -16.5, ratio: float = 2.8, attack_ms: float = 9.0, release_ms: float = 105.0) -> np.ndarray:
    """Smooth warm vocal compressor preserving natural human breath and smooth phrasing."""
    atk_c = math.exp(-1.0 / max(1.0, sr * attack_ms / 1000.0))
    rel_c = math.exp(-1.0 / max(1.0, sr * release_ms / 1000.0))
    thresh_lin = 10.0 ** (thresh_db / 20.0)
    env = 0.0
    out = np.empty_like(x)
    abs_x = np.abs(x)
    for i in range(len(x)):
        v = float(abs_x[i])
        if v > env:
            env = atk_c * env + (1.0 - atk_c) * v
        else:
            env = rel_c * env + (1.0 - rel_c) * v
        if env > thresh_lin:
            over_db = 20.0 * math.log10(env / thresh_lin)
            gain_red_db = over_db * (1.0 - 1.0 / ratio)
            g = 10.0 ** (-gain_red_db / 20.0)
        else:
            g = 1.0
        out[i] = x[i] * g
    return out


def measure_median_f0(mono: np.ndarray, sr: int) -> float:
    """Estimate voiced median fundamental pitch (Hz) for objective warmth verification."""
    f0s = []
    win = int(sr * 0.04)
    hop = int(sr * 0.02)
    lo, hi = int(sr / 340.0), int(sr / 75.0)
    for i in range(0, max(0, len(mono) - win), hop):
        seg = mono[i : i + win]
        if float(np.sqrt(np.mean(seg ** 2))) < 0.03:
            continue
        seg = seg - float(np.mean(seg))
        ac = np.correlate(seg, seg, mode="full")[len(seg) - 1 :]
        if hi < len(ac) and ac[0] > 1e-8:
            pk = lo + int(np.argmax(ac[lo:hi]))
            if ac[pk] > 0.35 * ac[0]:
                f0s.append(sr / float(pk))
    return float(np.median(f0s)) if f0s else 0.0


def master_ship_ai_voice(mono: np.ndarray, sr: int, flavor: str) -> np.ndarray:
    """
    FRIDAY / Killjoys Lucy / Moonbase Commander mastering chain:
    - Deep, velvety bass warmth (65Hz HPF, rich 135Hz/240Hz chest bloom, smooth non-harsh highs)
    - Sleek, low-passed futuristic stereo ship-AI echo (zero muddy slapback, zero telephone tin)
    """
    if sr != TARGET_SR:
        g = math.gcd(TARGET_SR, sr)
        mono = signal.resample_poly(mono, TARGET_SR // g, sr // g).astype(np.float32)
        sr = TARGET_SR
    else:
        mono = mono.astype(np.float32)

    mono = trim_silence(mono, sr)

    # 1. Clean sub-rumble filter at 65 Hz (retains full deep bass warmth)
    sos_hp = signal.butter(2, 65.0, btype="highpass", fs=sr, output="sos")
    y = signal.sosfiltfilt(sos_hp, mono).astype(np.float32)

    # 2. Deep bass warmth + silky non-harsh futuristic EQ
    bass_boost = 3.8
    body_boost = 2.6
    pres_boost = 1.0
    echo_wet = 0.24
    drive = 1.18

    if flavor == "ironworks":
        bass_boost, body_boost, pres_boost, drive = 4.4, 2.9, 1.0, 1.24
    elif flavor == "biosphere":
        bass_boost, body_boost, pres_boost, echo_wet, drive = 3.4, 2.4, 1.2, 0.26, 1.14
    elif flavor == "aetherium":
        bass_boost, body_boost, pres_boost, echo_wet, drive = 3.0, 2.2, 1.6, 0.28, 1.14
    elif flavor == "rustbelt":
        bass_boost, body_boost, pres_boost, drive = 4.6, 3.0, 0.8, 1.30
    elif flavor == "alert":
        bass_boost, body_boost, pres_boost, echo_wet, drive = 3.6, 2.5, 1.8, 0.22, 1.22

    y = apply_peaking(y, sr, 135.0, 0.85, bass_boost)   # deep bass warmth
    y = apply_peaking(y, sr, 240.0, 1.00, body_boost)   # velvety vocal chest body
    y = apply_peaking(y, sr, 480.0, 1.30, -1.6)         # remove cardboard boxiness
    y = apply_peaking(y, sr, 2600.0, 1.20, pres_boost)  # smooth intelligibility
    y = apply_peaking(y, sr, 5800.0, 1.40, -2.2)        # tame sibilant/harsh edge
    y = apply_peaking(y, sr, 9500.0, 1.10, -3.2)        # silky warm upper rolloff

    # 3. Gentle vocal compression + warm analog harmonic sheen
    pk0 = float(np.max(np.abs(y))) if len(y) else 0.0
    if pk0 > 1e-6:
        y = y / pk0 * 0.84
    y = compress_vocal(y, sr)
    y = np.tanh(y * drive) / math.tanh(drive)

    # 4. Sleek futuristic stereo ship-AI echo + tight orbital bridge room air
    pad = int(sr * 0.340)
    y_pad = np.pad(y, (0, pad), mode="constant")
    n = len(y_pad)

    # Low-passed warm echo source (160Hz - 2500Hz) so echo floats smoothly behind voice
    sos_echo_hp = signal.butter(2, 160.0, btype="highpass", fs=sr, output="sos")
    sos_echo_lp = signal.butter(2, 2500.0, btype="lowpass", fs=sr, output="sos")
    echo_src = signal.sosfilt(sos_echo_lp, signal.sosfilt(sos_echo_hp, y_pad)).astype(np.float32)

    echo_l = np.zeros(n, dtype=np.float32)
    echo_r = np.zeros(n, dtype=np.float32)
    # Asymmetric sleek stereo futuristic delay taps (crisp holographic halo, never muddy!)
    taps_echo_l = [(0.112, 0.42), (0.228, 0.20), (0.310, 0.08)]
    taps_echo_r = [(0.142, 0.38), (0.268, 0.18), (0.325, 0.07)]
    for d_sec, g in taps_echo_l:
        d = int(sr * d_sec)
        if d < n:
            echo_l[d:] += echo_src[: n - d] * g
    for d_sec, g in taps_echo_r:
        d = int(sr * d_sec)
        if d < n:
            echo_r[d:] += echo_src[: n - d] * g

    # Subtle early-reflection orbital bridge room shimmer
    room_l = np.zeros(n, dtype=np.float32)
    room_r = np.zeros(n, dtype=np.float32)
    for d_sec, g in [(0.012, 0.48), (0.024, 0.30), (0.043, 0.18)]:
        d = int(sr * d_sec)
        room_l[d:] += echo_src[: n - d] * g
    for d_sec, g in [(0.015, 0.46), (0.029, 0.28), (0.049, 0.16)]:
        d = int(sr * d_sec)
        room_r[d:] += echo_src[: n - d] * g

    # Smooth tail fade-out to exact zero
    fo = int(sr * 0.055)
    fade = np.linspace(1.0, 0.0, fo, dtype=np.float32)
    echo_l[-fo:] *= fade
    echo_r[-fo:] *= fade
    room_l[-fo:] *= fade
    room_r[-fo:] *= fade

    left = y_pad + echo_l * echo_wet + room_l * 0.085
    right = y_pad + echo_r * echo_wet + room_r * 0.085
    stereo = np.stack([left, right], axis=1).astype(np.float32)

    # 5. Normalize cleanly to -1.5 dBFS peak (~0.841), zero NaNs/clipping
    stereo = np.nan_to_num(stereo, nan=0.0, posinf=0.0, neginf=0.0)
    pk = float(np.max(np.abs(stereo))) if stereo.size else 0.0
    target_pk = 10.0 ** (-1.5 / 20.0)
    if pk > 1e-6:
        stereo = stereo * (target_pk / pk)
    stereo = np.clip(stereo, -0.95, 0.95)
    return stereo


def try_groq_tts(api_key: str, text: str, voice: str) -> tuple[np.ndarray | None, int, str]:
    """Attempt synthesis via Groq Orpheus TTS. Returns (mono, sr, status_msg)."""
    body = json.dumps(
        {
            "model": GROQ_TTS_MODEL,
            "input": text,
            "voice": voice,
            "response_format": "wav",
        }
    ).encode("utf-8")
    req = urllib.request.Request(
        GROQ_TTS_URL,
        data=body,
        headers={
            "Authorization": f"Bearer {api_key}",
            "Content-Type": "application/json",
            "User-Agent": "curl/8.0",
        },
    )
    try:
        resp = urllib.request.urlopen(req, timeout=30)
        raw = resp.read()
        data, sr = sf.read(io.BytesIO(raw), dtype="float32")
        mono = np.mean(data, axis=1) if data.ndim > 1 else data
        return mono, sr, f"HTTP {resp.status} ({GROQ_TTS_MODEL}:{voice})"
    except urllib.error.HTTPError as exc:
        err_body = exc.read().decode("utf-8", errors="replace").strip()
        return None, 0, f"HTTP {exc.code}: {err_body}"
    except Exception as exc:
        return None, 0, f"ERROR: {exc}"


async def synth_edge_tts(spec: dict, tmp_dir: Path, max_retries: int = 4) -> tuple[np.ndarray, int]:
    raw_mp3 = tmp_dir / f"raw_{spec['file']}"
    last_err = None
    for attempt in range(max_retries):
        try:
            comm = edge_tts.Communicate(
                text=spec["text"],
                voice=spec["fallback_voice"],
                rate=spec["rate"],
                pitch=spec["pitch"],
            )
            await comm.save(str(raw_mp3))
            if raw_mp3.exists() and raw_mp3.stat().st_size > 1024:
                last_err = None
                break
        except Exception as exc:
            last_err = exc
        await asyncio.sleep(0.9 + attempt * 1.1)
    if last_err is not None:
        raise last_err
    data, sr = sf.read(str(raw_mp3), dtype="float32")
    mono = np.mean(data, axis=1) if data.ndim > 1 else data
    return mono, sr


async def main() -> None:
    VOICE_DIR.mkdir(parents=True, exist_ok=True)
    groq_key = os.environ.get("GROQ_API_KEY", "").strip()
    groq_enabled = bool(groq_key)
    provider_used = ""

    if groq_enabled:
        probe_mono, _, probe_msg = try_groq_tts(groq_key, "Options.", GROQ_TTS_VOICE)
        if probe_mono is not None:
            print(f"[GROQ] Connected cleanly: {probe_msg}", flush=True)
            provider_used = f"groq:{GROQ_TTS_MODEL}:{GROQ_TTS_VOICE}"
        else:
            print(f"[GROQ] Unavailable ({probe_msg}) -> falling back gracefully to {FALLBACK_VOICE}", flush=True)
            groq_enabled = False
            provider_used = f"edge-tts:{FALLBACK_VOICE}"
    else:
        print(f"[INFO] GROQ_API_KEY not set -> using {FALLBACK_VOICE}", flush=True)
        provider_used = f"edge-tts:{FALLBACK_VOICE}"

    with tempfile.TemporaryDirectory(prefix="ll_voices_") as td:
        tmp_dir = Path(td)
        results = []
        for idx, spec in enumerate(VOICE_SPECS):
            if idx > 0:
                await asyncio.sleep(0.40)

            mono = None
            sr = 0
            used_actor = spec["fallback_voice"]
            if groq_enabled:
                mono, sr, gmsg = try_groq_tts(groq_key, spec["text"], spec["groq_voice"])
                if mono is not None:
                    used_actor = f"{GROQ_TTS_MODEL}/{spec['groq_voice']}"
                else:
                    print(f"[GROQ] Falling back on {spec['file']}: {gmsg}", flush=True)
                    groq_enabled = False

            if mono is None:
                mono, sr = await synth_edge_tts(spec, tmp_dir)
                used_actor = f"{spec['fallback_voice']} ({spec['pitch']}, {spec['rate']})"

            f0_hz = measure_median_f0(mono, sr)
            mastered = master_ship_ai_voice(mono, sr, spec["flavor"])
            out_path = VOICE_DIR / spec["file"]
            sf.write(str(out_path), mastered, TARGET_SR, format="MP3")

            verify_data, verify_sr = sf.read(str(out_path), dtype="float32")
            pk = float(np.max(np.abs(verify_data)))
            rms = float(np.sqrt(np.mean(verify_data ** 2)))
            dur_s = len(verify_data) / float(verify_sr)
            has_nan = bool(np.isnan(verify_data).any() or np.isinf(verify_data).any())
            peak_db = 20.0 * math.log10(max(1e-9, pk))
            rms_db = 20.0 * math.log10(max(1e-9, rms))
            results.append(
                {
                    "file": spec["file"],
                    "dur_s": dur_s,
                    "peak_db": peak_db,
                    "rms_db": rms_db,
                    "f0_hz": f0_hz,
                    "actor": used_actor,
                }
            )
            print(
                f"[OK] {spec['file']:<28} {dur_s:4.2f}s | F0={f0_hz:5.1f}Hz | "
                f"peak={peak_db:+5.1f}dB rms={rms_db:+5.1f}dB | {out_path.stat().st_size:>6d}B | "
                f"{used_actor} -> \"{spec['text']}\"",
                flush=True,
            )
            assert not has_nan, f"NaN detected in {spec['file']}"
            assert -6.0 < peak_db <= -0.1, f"Peak out of range in {spec['file']}"
            assert rms_db > -28.0, f"RMS too quiet in {spec['file']}"

    print(f"\nGenerated and verified {len(results)} ship-AI voice files via [{provider_used}] in {VOICE_DIR}")


if __name__ == "__main__":
    asyncio.run(main())
