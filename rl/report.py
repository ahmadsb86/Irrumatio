"""A one-page HTML report of a run: python -m rl.report --run test30

Reads runs/<run>/log.jsonl (and eval.json when present) and writes
runs/<run>/report.html with small SVG line charts. No plotting library needed.
"""

import argparse
import json

from .train import RUNS

W, H, PAD = 460, 170, 34


def _chart(title: str, xs: list, series: dict) -> str:
    vals = [v for ys in series.values() for v in ys if v is not None]
    if not xs or not vals:
        return ""
    lo, hi = min(vals + [0.0]), max(vals + [1e-9])
    x0, x1 = min(xs), max(xs) if max(xs) > min(xs) else min(xs) + 1
    sx = lambda x: PAD + (x - x0) / (x1 - x0) * (W - 2 * PAD)  # noqa: E731
    sy = lambda y: H - PAD + 6 - (y - lo) / (hi - lo or 1) * (H - 2 * PAD)  # noqa: E731
    colors = ["#2a78d6", "#d64f2a", "#2aa876", "#9a4fd6", "#c9a21b", "#555"]
    parts = [f'<svg viewBox="0 0 {W} {H}" width="{W}" height="{H}"><text x="{PAD}" y="16" class="t">{title}</text>']
    parts.append(f'<line x1="{PAD}" y1="{sy(lo)}" x2="{W - PAD}" y2="{sy(lo)}" class="ax"/>')
    parts.append(f'<text x="4" y="{sy(hi) + 4}" class="s">{hi:.3g}</text><text x="4" y="{sy(lo) + 4}" class="s">{lo:.3g}</text>')
    parts.append(f'<text x="{W - PAD}" y="{H - 4}" class="s" text-anchor="end">{x1:.0f} min</text>')
    for i, (name, ys) in enumerate(series.items()):
        pts = " ".join(f"{sx(x):.1f},{sy(y):.1f}" for x, y in zip(xs, ys) if y is not None)
        c = colors[i % len(colors)]
        parts.append(f'<polyline points="{pts}" fill="none" stroke="{c}" stroke-width="1.6"/>')
        parts.append(f'<text x="{PAD + 8 + i * 74}" y="{H - 4}" class="s" fill="{c}">{name}</text>')
    parts.append("</svg>")
    return "".join(parts)


def build(run: str) -> str:
    rows = [json.loads(line) for line in open(RUNS / run / "log.jsonl")]
    xs = [r["minutes"] for r in rows]
    per_round = lambda k: [r[k] / max(1, r["rounds"]) if r["rounds"] else None for r in rows]  # noqa: E731
    names = ["idle", "runner", "chaser", "breaker"]
    charts = [
        _chart("Learner score vs bots (win 1, draw 0.5)", xs, {n: [r["win_rate"].get(n) for r in rows] for n in names}),
        _chart("Reward per learner decision", xs, {"reward": [r["reward_per_decision"] for r in rows]}),
        _chart("Rounds ending in a point (share)", xs, {"scored": [r["scored"] / max(1, r["rounds"]) for r in rows]}),
        _chart("Per finished round", xs, {k: per_round(k) for k in ("hits", "builds", "builds_used", "suicides", "ring_outs")}),
        _chart("Policy entropy", xs, {"entropy": [r["entropy"] for r in rows]}),
        _chart("Sim ticks per second", xs, {"ticks/s": [r["ticks_per_s"] for r in rows]}),
    ]
    ev = RUNS / run / "eval.json"
    table = ""
    if ev.exists():
        res = json.loads(ev.read_text())["results"]
        keys = ["win", "draw", "loss", "hits", "slams", "kills", "ring_outs", "suicides", "builds", "builds_used"]
        head = "".join(f"<th>{k}</th>" for k in keys)
        body = "".join(
            f"<tr><td>{n}</td>" + "".join(f"<td>{r[k]:.2f}</td>" for k in keys) + "</tr>" for n, r in res.items()
        )
        table = f"<h2>Test set (one round each, policy's own counts)</h2><table><tr><th>bot</th>{head}</tr>{body}</table>"
    last = rows[-1]
    return f"""<!DOCTYPE html><html><head><meta charset="utf-8"><title>RL run {run}</title><style>
body{{font:14px system-ui;margin:24px;color:#222}} .t{{font:600 13px system-ui}} .s{{font:11px system-ui;fill:#666}}
.ax{{stroke:#bbb}} .g{{display:flex;flex-wrap:wrap;gap:12px}} table{{border-collapse:collapse}}
td,th{{border:1px solid #ddd;padding:4px 8px;text-align:right}}</style></head><body>
<h1>RL run {run}</h1><p>{last['minutes']:.0f} min, {last['update']} updates, {last['decisions']:,} learner decisions,
stage {last['stage']}, shaping x{last['shaping']}, {last['snapshots']} snapshots.</p>{table}
<div class="g">{''.join(charts)}</div></body></html>"""


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--run", required=True)
    a = ap.parse_args()
    out = RUNS / a.run / "report.html"
    out.write_text(build(a.run), encoding="utf-8")
    print(out)


if __name__ == "__main__":
    main()
