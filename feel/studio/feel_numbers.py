"""Dev only: python feel/studio/feel_numbers.py build/feel/NAME ... (folders of feel_reel.sh)

Prints how far the drawn picture strays from the player's true eye, how long it takes to
settle after each event, and how evenly it moves in a straight run. Draws curves.png if
matplotlib is installed.
"""

import csv
import math
import statistics
import sys
from pathlib import Path

AXES = ("x", "y", "z")
SETTLED = 0.05  # of the peak
SMALLEST_PEAK = 0.02  # cm or degrees: below this nothing happened
LOOK_FOR_PEAK = 0.4  # seconds after an event
SAME_SPEED = 0.005  # share the speed may change by in a steady run
SAME_AIM = 1e-4
SHORTEST_RUN = 0.5  # seconds
CUT = 0.3  # metres the eye moves in one frame: a teleport or a new life, never a run
TEXT = ("events", "camera")
# Script words that move nothing by themselves (or whose effect is logged as its own event).
QUIET = (">+", ">-", ">turn", ">look", ">foe", ">ko", ">hop", ">slide", ">fall", ">hurt")


def read(folder):
    with open(folder / "frames.csv", newline="", encoding="utf-8") as file:
        rows = [{k: v if k in TEXT else float(v) for k, v in r.items()} for r in csv.DictReader(file)]
    for r in rows:
        # A camera of its own is meant to lag by up to a tick; that part is not shake.
        lag = 0.0 if r["camera"] == "eye" else 1.0
        r["feel"] = [r[f"off_{a}_cm"] - lag * r[f"lag_{a}_cm"] for a in AXES]
    return rows


def drop_cuts(rows):
    """Without the frames the eye teleported in; says how far off the picture was in them."""
    kept, words = [rows[0]], []
    for a, b in zip(rows, rows[1:]):
        if math.dist([a[f"eye_{x}"] for x in AXES], [b[f"eye_{x}"] for x in AXES]) > CUT:
            off = math.hypot(*b["feel"])
            print(f"  {b['time']:6.3f} teleported: picture {off:.1f} cm and {b['aim_deg']:.1f} deg off in that frame")
            words.append(b["events"])
        else:
            if words:
                b = dict(b, events="; ".join(w for w in [*words, b["events"]] if w))
                words = []
            kept.append(b)
    return kept


def biggest(values):
    return max(values, key=abs)


def print_offsets(rows):
    for i, axis in enumerate(("x right", "y up", "z back")):
        raw = biggest([r[f"off_{AXES[i]}_cm"] for r in rows])
        feel = [r["feel"][i] for r in rows]
        print(f"  offset {axis:8} peak {biggest(feel):+7.3f} cm   (with tick lag {raw:+7.3f})")
    print(f"  roll             peak {biggest([r['roll_deg'] for r in rows]):+7.3f} deg")
    aim = max(r["aim_deg"] for r in rows)
    print(f"  aim angle error  peak {aim:7.4f} deg  {'ok' if aim < 0.001 else 'MUST BE 0'}")
    fov = [r["cam_fov"] for r in rows]
    print(f"  fov {min(fov):.2f} to {max(fov):.2f}, off the eye's by {max(abs(r['cam_fov'] - r['eye_fov']) for r in rows):.4f}")
    jumps = [(math.dist(a["feel"], b["feel"]), b["time"]) for a, b in zip(rows, rows[1:])]
    if jumps:
        size, when = max(jumps)
        turn, turned = max((abs(b["roll_deg"] - a["roll_deg"]), b["time"]) for a, b in zip(rows, rows[1:]))
        print(f"  biggest jump in one frame {size:.3f} cm at {when:.3f} s, {turn:.3f} deg roll at {turned:.3f} s")


def settle(values, times):
    """(peak, seconds to it, seconds until it stays under SETTLED of it or None) from values[0]."""
    early = [abs(v) for v, t in zip(values, times) if t - times[0] <= LOOK_FOR_PEAK]
    peak = max(early)
    at = early.index(peak)
    if peak < SMALLEST_PEAK:
        return peak, 0.0, 0.0
    last = max(i for i, v in enumerate(values) if abs(v) >= SETTLED * peak)
    done = times[last + 1] - times[0] if last + 1 < len(values) else None
    return peak, times[at] - times[0], done


def print_events(rows):
    marks = []
    for i, r in enumerate(rows):
        words = [w for w in r["events"].split("; ") if w and not w.startswith(QUIET)]
        if words:
            marks.append((i, "; ".join(words)))
    for n, (start, words) in enumerate(marks):
        end = marks[n + 1][0] if n + 1 < len(marks) else len(rows)
        part = rows[start:end]
        times = [r["time"] for r in part]
        # From where the picture already was: the last event may not have died away.
        out = [f"  {times[0]:6.3f} {words[:44]:44}"]
        for unit, values in (
            ("cm", [math.hypot(*r["feel"]) for r in part]),
            ("deg", [r["roll_deg"] for r in part]),
        ):
            peak, rise, done = settle(values, times)
            if peak < SMALLEST_PEAK:
                out.append(f"{unit}: still")
            else:
                over = f"settled after {done:.3f} s" if done is not None else "not settled before the next event"
                out.append(f"{peak:.3f} {unit} at {rise:.3f} s, {over}")
        print(" | ".join(out))


def steady_run(rows):
    """The longest stretch on the ground at one speed, looking one way, with nothing happening."""
    best, start = (0, 0), 0
    for i in range(1, len(rows) + 1):
        if i < len(rows):
            r, first = rows[i], rows[start]
            same = (
                r["on_floor"] == 1.0
                and first["on_floor"] == 1.0
                and first["speed"] > 1.0
                and abs(r["speed"] / first["speed"] - 1.0) < SAME_SPEED
                and all(abs(r[f"eye_f{a}"] - first[f"eye_f{a}"]) < SAME_AIM for a in AXES)
                and not r["events"]
            )
            if same:
                continue
        if i - start > best[1] - best[0]:
            best = (start, i)
        start = i
    return rows[best[0] : best[1]]


def forward_speeds(run, kind):
    flat = math.hypot(run[0]["eye_fx"], run[0]["eye_fz"])
    ahead = (run[0]["eye_fx"] / flat, run[0]["eye_fz"] / flat)
    out = []
    for a, b in zip(run, run[1:]):
        gone = (b[f"{kind}_x"] - a[f"{kind}_x"]) * ahead[0] + (b[f"{kind}_z"] - a[f"{kind}_z"]) * ahead[1]
        out.append(gone / (b["time"] - a["time"]))
    return out


def print_judder(rows):
    run = steady_run(rows)
    if len(run) < 3 or run[-1]["time"] - run[0]["time"] < SHORTEST_RUN:
        return
    fps = (len(run) - 1) / (run[-1]["time"] - run[0]["time"])
    print(f"  steady run {run[0]['time']:.2f} to {run[-1]['time']:.2f} s, body {run[0]['speed']:.3f} m/s, {fps:.0f} fps")
    for kind, name in (("cam", "drawn camera"), ("eye", "true eye")):
        speeds = forward_speeds(run, kind)
        mean, spread = statistics.fmean(speeds), statistics.pstdev(speeds)
        print(
            f"    {name:12} mean {mean:.3f} m/s, frame to frame {min(speeds):.3f} to {max(speeds):.3f},"
            f" judder (std/mean) {100 * spread / mean:.2f} %"
        )


def draw(rows, folder):
    try:
        import matplotlib
    except ImportError:
        print("  no matplotlib: numbers only")
        return
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    times = [r["time"] for r in rows]
    figure, plots = plt.subplots(4, 1, sharex=True, figsize=(12, 10), constrained_layout=True)
    for i, name in enumerate(("x right", "y up", "z back")):
        plots[0].plot(times, [r["feel"][i] for r in rows], label=name)
    plots[0].set_ylabel("offset, cm")
    plots[0].legend(loc="upper right")
    plots[1].plot(times, [r["roll_deg"] for r in rows])
    plots[1].set_ylabel("roll, deg")
    plots[2].plot(times, [r["cam_fov"] for r in rows])
    plots[2].set_ylabel("fov, deg")
    plots[3].plot(times, [r["speed"] for r in rows], label="along")
    plots[3].plot(times, [r["vertical_speed"] for r in rows], label="up")
    plots[3].set_ylabel("speed, m/s")
    plots[3].set_xlabel("seconds")
    plots[3].legend(loc="upper right")
    for r in rows:
        if r["events"]:
            for plot in plots:
                plot.axvline(r["time"], color="0.8", linewidth=0.8, zorder=0)
            plots[0].text(r["time"], 1.0, " " + r["events"], rotation=30, fontsize=7, transform=plots[0].get_xaxis_transform())
    figure.savefig(folder / "curves.png", dpi=110)
    plt.close(figure)
    print(f"  drew {folder / 'curves.png'}")


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    for name in sys.argv[1:]:
        folder = Path(name)
        rows = read(folder)
        print(f"{folder.name}: {len(rows)} frames, drawn by {', '.join(sorted({r['camera'] for r in rows}))}")
        kept = drop_cuts(rows)
        print_offsets(kept)
        print_events(kept)
        print_judder(rows)
        draw(kept, folder)


if __name__ == "__main__":
    main()
