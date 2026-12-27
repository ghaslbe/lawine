#!/usr/bin/env python3
"""Ansagen der Tricknamen: lokaler Sprachserver -> tief, langsam, fett (audio/voice/*.m4a).
Aufruf: gen_voice.py [name ...]   Vorhandene Rohdateien werden wiederverwendet. VOICE_URL und VOICE sind einstellbar."""
import json, os, subprocess, sys, urllib.request
from concurrent.futures import ThreadPoolExecutor
URL = os.environ.get("VOICE_URL", "http://127.0.0.1:8199/generate"); VOICE = os.environ.get("VOICE", "en_brian")
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "audio"); RAW = os.path.join(ROOT, "raw", "voice"); OUT = os.path.join(ROOT, "voice")
SPIN = {360: "Three sixty", 540: "Five forty", 720: "Seven twenty", 900: "Nine hundred", 1080: "Ten eighty", 1260: "Twelve sixty", 1440: "Fourteen forty",
        1620: "Sixteen twenty", 1800: "Eighteen hundred", 1980: "Nineteen eighty", 2160: "Twenty one sixty"}
SAY = {"g1": "Indy", "g2": "Melon", "g3": "Nose grab", "g4": "Tail grab", "g5": "Mute grab", "g6": "Stalefish", "g7": "Crail", "g8": "Seatbelt", "g9": "Truck driver", "g10": "Rocket air",
       "u1": "Propeller", "u2": "Super flight", "u3": "Orbit", "u4": "Air walker", "b1": "Backflip", "b2": "Double backflip", "b3": "Triple backflip", "f1": "Frontflip", "f2": "Double frontflip", "f3": "Triple frontflip",
       "bigair": "Big air", "slide": "Boardslide", "grind": "Fifty fifty", "perfect": "Perfect", "boost": "Boost", "endless": "Endless boost", "insane": "Insane"}
SAY.update({f"s{k}": v for k, v in SPIN.items()})
os.makedirs(RAW, exist_ok=True); os.makedirs(OUT, exist_ok=True)
names = [n for n in SAY if not sys.argv[1:] or n in sys.argv[1:]]
for n in names:
    p = os.path.join(RAW, n + ".wav")
    if os.path.exists(p): continue
    body = {"text": SAY[n] + "!", "voice": VOICE, "nbest": 5, "seed": 7}
    try:
        with urllib.request.urlopen(urllib.request.Request(URL, json.dumps(body).encode(), {"Content-Type": "application/json"}), timeout=300) as r:
            open(p, "wb").write(r.read()); print(f"{n}: {r.headers['X-Seconds']} s, Warnungen {r.headers['X-Warnings']}, {r.headers['X-Took']} s Rechenzeit", flush=True)
    except Exception as e: print(f"{n}: FEHLER {e} {getattr(e, 'read', lambda: b'')()[:200]}", flush=True)
def cook(n):
    # Bandmaschine langsamer (tiefer und gedehnt), darunter eine zweite Lage noch tiefer
    rate, tempo = (0.78, 0.62) if n in ("boost", "endless") else (0.88, 1.08)
    f = (f"[0]aresample=48000,silenceremove=start_periods=1:start_threshold=-42dB,areverse,silenceremove=start_periods=1:start_threshold=-42dB,areverse,asplit=2[a][b];"
         f"[a]asetrate={int(48000*rate)},aresample=48000,atempo={tempo}[x];[b]asetrate={int(48000*rate*0.7)},aresample=48000,atempo={tempo/0.7:.4f},lowpass=f=1800,volume=0.45[y];"
         "[x][y]amix=inputs=2:duration=longest:normalize=0,highpass=f=45,bass=g=6:f=130,treble=g=3:f=4500,acompressor=threshold=-22dB:ratio=5:attack=3:release=80:makeup=5,"
         "loudnorm=I=-13:TP=-1.5:LRA=5,apad=pad_dur=0.05,aformat=channel_layouts=stereo")
    return n, subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", os.path.join(RAW, n + ".wav"), "-filter_complex", f, "-ar", "44100", "-c:a", "aac_at", "-b:a", "128k", os.path.join(OUT, n + ".m4a")], capture_output=True, text=True).stderr
with ThreadPoolExecutor(4) as ex:
    for n, e in ex.map(cook, [n for n in names if os.path.exists(os.path.join(RAW, n + ".wav"))]):
        if e: print(n, "ffmpeg:", e[:300])
print(len(os.listdir(OUT)), "Ansagen in audio/voice")
