#!/usr/bin/env python3
"""Cuts the recorded clips into one film: trims, crossfades, lower-third captions, closing title."""
import os, subprocess, sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))

SRC = os.path.join(ROOT, "temp", "teaser-recordings")
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "temp", "islandia-teaser.mp4")
FONT = "/System/Library/Fonts/SFNS.ttf"
XF = 0.3  # crossfade length

# (clip, start, end, speed, caption)
CUTS = [
    ("clip1", 0.8, 4.4, 1.5, None),
    ("clip2", 1.0, 5.0, 1.6, "One pill. Everything at a glance."),
    ("clip3", 1.2, 5.0, 1.5, "Music, the moment it plays."),
    ("clip10", 1.2, 7.0, 1.6, "Seek. Volume. Output."),
    ("clip13", 0.3, 7.5, 1.6, "On the lock screen too."),
    ("clip4", 1.0, 7.0, 1.7, "Downloads, timers, music. All at once."),
    ("clip7", 0.8, 6.6, 1.6, "Finished? One click to Finder."),
    ("clip11", 0.6, 6.6, 1.6, "Drag screenshots straight out."),
    ("clip5", 0.3, 7.0, 1.8, "A shelf for what you carry."),
    ("clip6", 0.8, 7.0, 1.8, "Quiet alerts."),
    ("clip9", 0.6, 7.0, 1.7, "Your call, at a glance."),
    ("clip12", 0.2, 4.4, 1.0, None),
]


def caption(text, dur, base='h-190'):
    if not text:
        return ""
    a, b = 0.3, dur - 0.5
    alpha = f"if(lt(t\\,{a})\\,0\\,if(lt(t\\,{a}+0.35)\\,(t-{a})/0.35\\,if(lt(t\\,{b})\\,1\\,if(lt(t\\,{b}+0.35)\\,1-(t-{b})/0.35\\,0))))"
    y = f"{base}+8*(1-min(1\\,max(0\\,(t-{a})/0.35)))"
    esc = text.replace("'", "\u2019").replace(":", "\\:")
    return (
        f",drawtext=fontfile={FONT}:text='{esc}':fontsize=64:fontcolor=white:alpha='{alpha}'"
        f":x=(w-text_w)/2:y='{y}':shadowcolor=black@0.6:shadowx=0:shadowy=2"
    )


inputs, chains, durs = [], [], []
for i, (clip, a, b, speed, text) in enumerate(CUTS):
    inputs += ["-i", f"{SRC}/{clip}.mp4"]
    d = (b - a) / speed
    durs.append(d)
    chains.append(
        f"[{i}:v]trim=start={a}:end={b},setpts=(PTS-STARTPTS)/{speed},fps=30,format=yuv420p{caption(text, d, '300' if clip == 'clip13' else 'h-190')}[v{i}]"
    )

# xfade chain
acc = "v0"
t = durs[0]
parts = []
for i in range(1, len(CUTS)):
    off = t - XF
    out = f"x{i}"
    parts.append(f"[{acc}][v{i}]xfade=transition=fade:duration={XF}:offset={off:.3f}[{out}]")
    acc = out
    t = off + durs[i]
total = t
graph = ";".join(chains + parts)
# a short fade in from black at the very start
graph += f";[{acc}]fade=t=in:st=0:d=0.4,format=yuv420p[final]"

cmd = [
    "ffmpeg", "-v", "error", "-y", *inputs, "-filter_complex", graph, "-map", "[final]",
    "-c:v", "libx264", "-preset", "slow", "-crf", "14", "-pix_fmt", "yuv420p", "-movflags", "+faststart", OUT,
]
subprocess.run(cmd, check=True)
print("total", round(total, 1), "s ->", OUT)
