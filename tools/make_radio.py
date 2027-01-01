"""Writes audio/radio/lines.json and one radio-filtered clip per line (Windows voices).

Run: python tools/make_radio.py
"""

import array
import json
import math
import os
import random
import subprocess
import sys
import tempfile
import wave

OUT = os.path.join(os.path.dirname(__file__), "..", "audio", "radio")
# Speaker: Windows voice, speaking rate, pitch.
VOICES = {
    "SERGEANT": ("Mark", 1.15, 0.85),
    "DRIVER": ("David", 1.05, 0.95),
    "COMMAND": ("Zira", 1.05, 0.95),
}
NAMES = [
    "breakwater", "warehouses", "quay", "sidings", "pumps", "control", "crossing", "market",
    "offices", "outerworks", "gatehouse", "keep", "apron", "hangars", "tower",
]
LINES = {
    "order_form": ("SERGEANT", "Form up on me!"),
    "order_suppress": ("SERGEANT", "Keep their heads down!"),
    "order_fall_back": ("SERGEANT", "Fall back!"),
    "dismount": ("SERGEANT", "This is as far as the truck goes. Dismount. We go in on foot."),
    "too_fast": ("SERGEANT", "Stay put. We're still moving."),
    "blocked": ("SERGEANT", "Not here. Wait until we stop and the tailgate is clear."),
    "assigned": ("SERGEANT", "We already have our orders. Take the base first."),
    "no_base": ("SERGEANT", "Can't plot that from out here. Get us closer to a base."),
    "no_route": ("SERGEANT", "There's no open road to there."),
    "route_set": ("SERGEANT", "New route. Mount up."),
    "no_sleep": ("SERGEANT", "Nobody sleeps while there's shooting."),
    "wake_arrived": ("DRIVER", "Wake up. We're here."),
    "wake_rested": ("DRIVER", "You're awake. We're still on the road."),
    "wake_base_lost": ("DRIVER", "Wake up! The base has fallen. We're stopping."),
    "wake_road_closed": ("DRIVER", "Wake up! They've taken the pass ahead."),
    "staging": ("COMMAND", "Staging point reached. Dismount and form up."),
    "site_taken": ("COMMAND", "The base is ours. Good work."),
    "attack_failed": ("COMMAND", "The attack has failed. Pull back."),
    "air_ours": ("COMMAND", "Friendly aircraft running in. Keep your distance."),
    "air_theirs": ("SERGEANT", "Aircraft! Take cover!"),
    "air_down": ("SERGEANT", "Aircraft going down!"),
    "man_down": ("COMMAND", "Soldier down. A replacement is standing by."),
    "replacement": ("COMMAND", "Replacement assigned. Your truck leaves from the landing zone."),
}
for name in NAMES:
    LINES["order_move_" + name] = ("SERGEANT", "Move up on %s!" % name.capitalize())
    LINES["order_hold_" + name] = ("SERGEANT", "Hold %s!" % name.capitalize())
    LINES["order_push_" + name] = ("SERGEANT", "Push! Everyone into %s!" % name.capitalize())
    LINES["taken_" + name] = ("COMMAND", "%s is ours. Keep moving." % name.capitalize())

SPEAK = r"""
Add-Type -AssemblyName System.Runtime.WindowsRuntime
[void][Windows.Media.SpeechSynthesis.SpeechSynthesizer,Windows.Media.SpeechSynthesis,ContentType=WindowsRuntime]
$task = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and
    $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
$synth = New-Object Windows.Media.SpeechSynthesis.SpeechSynthesizer
foreach ($job in (Get-Content -Raw -Encoding UTF8 $args[0] | ConvertFrom-Json)) {
    $synth.Voice = [Windows.Media.SpeechSynthesis.SpeechSynthesizer]::AllVoices |
        Where-Object { $_.DisplayName -eq "Microsoft $($job.voice)" } | Select-Object -First 1
    $synth.Options.SpeakingRate = $job.rate
    $synth.Options.AudioPitch = $job.pitch
    $call = $task.MakeGenericMethod([Windows.Media.SpeechSynthesis.SpeechSynthesisStream]).Invoke(
        $null, @($synth.SynthesizeTextToStreamAsync($job.text)))
    $call.Wait()
    $file = [IO.File]::Create($job.path)
    [System.IO.WindowsRuntimeStreamExtensions]::AsStreamForRead($call.Result).CopyTo($file)
    $file.Close()
}
"""


# Shouted by soldiers, one voice to a side so friend and foe can be told apart by ear.
SHOUT_VOICES = [("Mark", 1.3, 1.1), ("David", 1.2, 0.75)]
BEARINGS = ["north", "north east", "east", "south east", "south", "south west", "west", "north west"]
SHOUTS = {
    "pinned": "I'm pinned!",
    "fallback": "Fall back!",
    "grenade": "Frag out!",
    "man_down": "Man down!",
    "reloading": "Reloading!",
    "no_ammo": "I'm out! Need ammo!",
}
for bearing, name in enumerate(BEARINGS):
    SHOUTS["contact_%d" % bearing] = "Contact %s!" % name


def shout(source, target):
    """Trims the silence and pushes the voice, without the radio's narrow band."""
    with wave.open(source, "rb") as clip:
        rate = clip.getframerate()
        data = array.array("h", clip.readframes(clip.getnframes()))
    voice = [s / 32768.0 for s in data]
    loud = [i for i, s in enumerate(voice) if abs(s) > 0.02]
    voice = voice[max(loud[0] - rate // 50, 0) : loud[-1] + rate // 30]
    peak = max(abs(s) for s in voice)
    out = [math.tanh(s / peak * 2.0) * 0.9 for s in voice]
    with wave.open(target, "wb") as clip:
        clip.setnchannels(1)
        clip.setsampwidth(2)
        clip.setframerate(rate)
        clip.writeframes(array.array("h", [int(s * 32000) for s in out]).tobytes())


def biquad(samples, rate, freq, high):
    w = 2 * math.pi * freq / rate
    alpha = math.sin(w) / (2 * 0.707)
    cos = math.cos(w)
    edge = (1 + cos) / 2 if high else (1 - cos) / 2
    b0, b1, b2 = edge, -(1 + cos) if high else 1 - cos, edge
    a0, a1, a2 = 1 + alpha, -2 * cos, 1 - alpha
    x1 = x2 = y1 = y2 = 0.0
    out = []
    for x in samples:
        y = (b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2) / a0
        x2, x1, y2, y1 = x1, x, y1, y
        out.append(y)
    return out


def radio(source, target, seed):
    """Narrow band, clipped, with hiss and the click of the transmit key."""
    with wave.open(source, "rb") as clip:
        rate = clip.getframerate()
        data = array.array("h", clip.readframes(clip.getnframes()))
    voice = [s / 32768.0 for s in data]
    loud = [i for i, s in enumerate(voice) if abs(s) > 0.02]
    voice = voice[max(loud[0] - rate // 40, 0) : loud[-1] + rate // 20]
    for high, freq in ((True, 380), (True, 380), (False, 3100), (False, 3100)):
        voice = biquad(voice, rate, freq, high)
    peak = max(abs(s) for s in voice)
    noise = random.Random(seed)

    def burst(seconds, level):
        n = int(rate * seconds)
        return [noise.uniform(-level, level) * (1 - i / n) for i in range(n)]

    body = [math.tanh(s / peak * 2.6) * 0.62 + noise.uniform(-0.012, 0.012) for s in voice]
    out = burst(0.07, 0.35) + body + burst(0.11, 0.3)
    with wave.open(target, "wb") as clip:
        clip.setnchannels(1)
        clip.setsampwidth(2)
        clip.setframerate(rate)
        clip.writeframes(array.array("h", [int(s * 32000) for s in out]).tobytes())


def main():
    os.makedirs(OUT, exist_ok=True)
    with tempfile.TemporaryDirectory() as work:
        jobs = []
        for key, (speaker, text) in LINES.items():
            voice, rate, pitch = VOICES[speaker]
            path = os.path.join(work, key + ".wav")
            jobs.append(dict(voice=voice, rate=rate, pitch=pitch, text=text, path=path))
        for side, (voice, rate, pitch) in enumerate(SHOUT_VOICES):
            for key, text in SHOUTS.items():
                path = os.path.join(work, "%d_%s.wav" % (side, key))
                jobs.append(dict(voice=voice, rate=rate, pitch=pitch, text=text, path=path))
        listing = os.path.join(work, "jobs.json")
        script = os.path.join(work, "speak.ps1")
        with open(listing, "w", encoding="utf-8") as file:
            json.dump(jobs, file)
        with open(script, "w", encoding="utf-8") as file:
            file.write(SPEAK)
        subprocess.run(
            ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", script, listing],
            check=True,
        )
        for seed, key in enumerate(LINES):
            radio(os.path.join(work, key + ".wav"), os.path.join(OUT, key + ".wav"), seed)
        shouts = os.path.join(OUT, "..", "callouts")
        for side in range(len(SHOUT_VOICES)):
            for key in SHOUTS:
                name = "%d_%s.wav" % (side, key)
                shout(os.path.join(work, name), os.path.join(shouts, name))
    table = {key: {"speaker": s, "text": t} for key, (s, t) in LINES.items()}
    with open(os.path.join(OUT, "lines.json"), "w", encoding="utf-8") as file:
        json.dump(table, file, indent=1)
    print(len(table), "lines")


if __name__ == "__main__":
    sys.exit(main())
