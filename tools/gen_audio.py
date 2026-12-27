#!/usr/bin/env python3
"""Erzeugt Musik und Effekte ueber den lokalen Stable-Audio-Server (nacheinander).
Aufruf: gen_audio.py [name ...]   Vorhandene Dateien werden uebersprungen."""
import base64, json, os, sys, time, urllib.request
URL = os.environ.get("AUDIO_URL", "http://127.0.0.1:8177/generate")
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "audio", "raw")
NEG = "music, melody, voice, speech"
S = "sm-sfx"
JOBS = [
 ("carve",  S, 8, 11, "snowboard carving hard on packed snow, continuous scraping hiss, close-up, steady loop", NEG),
 ("glide",  S, 8, 12, "snowboard gliding fast over smooth snow, soft continuous hiss, steady loop", NEG),
 ("ice",    S, 8, 41, "sharp steel edge scraping across hard blue ice, gritty icy scratching and crackling, bright, close-up, continuous steady loop", NEG),
 ("wind",   S, 10, 13, "strong wind rushing past ears at high speed, continuous, steady loop", NEG),
 ("grind",  S, 6, 14, "snowboard grinding along a metal rail, continuous metallic scraping, steady loop", NEG),
 ("jump",   S, 2, 15, "snowboard ollie pop off snow, short snappy whoosh", NEG),
 ("land",   S, 2, 16, "heavy snowboard landing on snow, deep thump with snow spray", NEG),
 ("crash",  S, 3, 17, "person tumbling and crashing into deep snow, thuds and snow burst", NEG),
 ("boost",  S, 5, 18, "jet turbo boost whoosh, roaring energetic, continuous", NEG),
 ("uber",   S, 3, 19, "epic rising power up whoosh with sparkling energy impact, arcade game", "voice, speech"),
 ("trick",  S, 1.5, 20, "bright short arcade game score chime", "voice, speech"),
 ("railhit",S, 1.5, 21, "metal clank, snowboard hits steel rail, short", NEG),
 ("crowd",  S, 8, 22, "outdoor crowd cheering and applauding with cowbells at a ski race", "music"),
 ("musik1", "medium", 150, 31, "high energy big beat breakbeat, distorted funky bass, turntable scratches, 126 bpm, extreme sports video game soundtrack, punchy drums, instrumental", "vocals, slow, calm"),
 ("musik2", "medium", 150, 32, "fast melodic punk rock instrumental, driving distorted guitars, energetic drums, 168 bpm, snowboarding soundtrack", "vocals, slow, calm"),
 ("musik3", "medium", 150, 33, "liquid drum and bass, icy synth pads, rolling bass, 174 bpm, night snowboarding, uplifting, instrumental", "vocals, slow"),
 ("menue",  "medium", 60, 34, "laid back funky breakbeat groove, warm bass, vinyl texture, 100 bpm, video game menu music, instrumental", "vocals"),
]
os.makedirs(OUT, exist_ok=True)
for name, model, sec, seed, prompt, neg in JOBS:
    path = os.path.join(OUT, name + ".wav")
    if (sys.argv[1:] and name not in sys.argv[1:]) or os.path.exists(path): continue
    t = time.time()
    body = {"prompt": prompt, "seconds": sec, "model": model, "seed": seed, "negative_prompt": neg, "cfg": 3.0}
    try:
        r = urllib.request.Request(URL, json.dumps(body).encode(), {"Content-Type": "application/json"})
        data = base64.b64decode(json.load(urllib.request.urlopen(r, timeout=900))["audio_base64"])
        assert data[:4] == b"RIFF", "keine WAV-Datei"
        open(path, "wb").write(data); print(f"{name}: ok, {len(data)//1024} KB in {time.time()-t:.1f}s", flush=True)
    except Exception as e:
        print(f"{name}: FEHLER {e} {getattr(e, 'read', lambda: b'')()[:300]}", flush=True)
