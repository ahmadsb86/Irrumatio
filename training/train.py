"""Trains the game's AI with a genetic algorithm and self-play.

Every generation, each genome in the population plays several matches of the
real game (headless, sped up) against other genomes and against champions of
earlier generations (the hall of fame, so it can't forget how to beat old
tricks). Fitness comes from those matches; the best genomes survive and the
rest are replaced by mutated crossovers of the winners.

    python training/train.py                       # new run in training/runs/default
    python training/train.py --run night1          # named run
    python training/train.py --run night1 --resume # carry on after a stop
    python training/train.py --generations 5       # stop after 5 generations

Stop it any time with Ctrl+C: it saves after every generation. The newest
champion is always copied to training/best.json (what tools/play_vs_ai.ps1 plays).
"""

from __future__ import annotations

import argparse
import csv
import queue
import random
import shutil
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np

import genome
from match import MatchConfig, find_godot, run_match

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parent
HALL_OF_FAME_SIZE = 20
BASE_PORT = 21000

# Fitness weights (Haiqa's reward plan, 2026-12-08). Points matter most;
# knockouts and deaths a fair amount; walking off the edge costs more than
# dying. Small hints: progress toward the goal, building and breaking (each
# capped at about what progress can give), looking at the opponent, speed
# above a plain walk (bunny hops), and a small cost for standing within 0.1 m
# of a cliff (ai/ai_shaping.gd).
W_POINT = 100.0
W_CONCEDED = -100.0
W_KNOCKOUT = 30.0
W_DEATH = -30.0
W_FALL = -60.0
W_DAMAGE = 0.2
W_PROGRESS = 10.0
W_BUILD = 0.5
W_BREAK = 0.5
PIECE_REWARD_CAP = 10.0
W_LOOK = 3.0
W_EDGE = -5.0
W_SPEED = 10.0


def fitness(r: dict) -> float:
    return (
        W_POINT * r["points"] + W_CONCEDED * r["conceded"]
        + W_KNOCKOUT * r["knockouts"] + W_DEATH * r["deaths"] + W_FALL * r["falls"]
        + W_DAMAGE * r["damage"] + W_PROGRESS * r["progress"]
        + min(W_BUILD * r["builds"], PIECE_REWARD_CAP) + min(W_BREAK * r["breaks"], PIECE_REWARD_CAP)
        + W_LOOK * r["look_share"] + W_EDGE * r["edge_share"]
        + W_SPEED * max(0.0, r["speed_ratio"] - 1.0)
    )


def baseline_genome() -> np.ndarray:
    """Fixed yardstick: always walks toward the goal and swings. Not trained."""
    g = np.zeros(genome.GENOME_SIZE, dtype=np.float32)
    g[genome.B2[0] + genome.OUT_FORWARD] = 1.0
    g[genome.B2[0] + 5] = 1.0  # attack
    return g


class Trainer:
    def __init__(self, args: argparse.Namespace) -> None:
        self.args = args
        self.run_dir = HERE / "runs" / args.run
        self.tmp = self.run_dir / "tmp"
        self.champions_dir = self.run_dir / "champions"
        for d in (self.tmp, self.champions_dir):
            d.mkdir(parents=True, exist_ok=True)
        self.cfg = MatchConfig(find_godot(), PROJECT, args.seconds, args.speed, not args.no_shuffle)
        self.rng = np.random.default_rng(args.seed)
        self.ports: queue.Queue[int] = queue.Queue()
        for i in range(args.parallel):
            self.ports.put(BASE_PORT + i * 3)
        self.generation = 0
        self.baseline = self.tmp / "baseline.json"
        genome.save_json(baseline_genome(), self.baseline)
        self.population = [genome.random_genome(self.rng) for _ in range(args.population)]
        self.hall_of_fame: list[Path] = []
        if args.resume:
            self._load()

    # --- saving ---------------------------------------------------------------

    def _save(self) -> None:
        np.savez(self.run_dir / "state.npz", population=np.stack(self.population), generation=self.generation)

    def _load(self) -> None:
        state = self.run_dir / "state.npz"
        if not state.exists():
            print(f"nothing to resume in {self.run_dir}, starting fresh")
            return
        data = np.load(state)
        self.population = list(data["population"])
        self.generation = int(data["generation"])
        self.hall_of_fame = sorted(self.champions_dir.glob("gen_*.json"))[-HALL_OF_FAME_SIZE:]
        print(f"resumed {self.run_dir.name} at generation {self.generation}")

    # --- matches --------------------------------------------------------------

    def _play(self, host: Path, client: Path) -> tuple[dict, dict] | None:
        port = self.ports.get()
        try:
            for attempt in range(2):
                result = run_match(self.cfg, host, client, port + attempt, self.tmp / f"port_{port}")
                if result is not None:
                    return result
            return None
        finally:
            self.ports.put(port)

    def _schedule(self, files: list[Path]) -> list[tuple[int, Path, int, Path]]:
        """(host index, host file, client index, client file); index -1 = not trained."""
        n = len(files)
        games: list[tuple[int, Path, int, Path]] = []
        for _ in range(self.args.matches):
            order = list(self.rng.permutation(n))
            for a, b in zip(order[0::2], order[1::2]):
                a, b = (a, b) if self.rng.random() < 0.5 else (b, a)
                games.append((int(a), files[a], int(b), files[b]))
        for _ in range(self.args.baseline_matches):
            # The fixed walk-and-swing bot keeps up pressure to fight, not only race.
            for i in range(n):
                b = self.baseline
                games.append((i, files[i], -1, b) if self.rng.random() < 0.5 else (-1, b, i, files[i]))
        if self.hall_of_fame:
            for _ in range(self.args.hof_matches):
                for i in range(n):
                    old = random.choice(self.hall_of_fame)
                    games.append((i, files[i], -1, old) if self.rng.random() < 0.5 else (-1, old, i, files[i]))
        return games

    def _evaluate(self, files: list[Path]) -> tuple[np.ndarray, list[list[dict]]]:
        games = self._schedule(files)
        scores: list[list[float]] = [[] for _ in files]
        results: list[list[dict]] = [[] for _ in files]
        with ThreadPoolExecutor(self.args.parallel) as pool:
            outcomes = list(pool.map(lambda g: self._play(g[1], g[3]), games))
        broken = 0
        for (hi, _, ci, _), out in zip(games, outcomes):
            if out is None:
                broken += 1
                continue
            for idx, res in ((hi, out[0]), (ci, out[1])):
                if idx >= 0:
                    scores[idx].append(fitness(res))
                    results[idx].append(res)
        if broken:
            print(f"  {broken} of {len(games)} matches broke down and were skipped")
        fit = np.array([np.mean(s) if s else -1e9 for s in scores])
        return fit, results

    def _benchmark(self, champion: Path) -> float:
        """Champion's point difference against the fixed baseline, both ends."""
        diff = 0.0
        for host, client, mine in ((champion, self.baseline, 0), (self.baseline, champion, 1)):
            out = self._play(host, client)
            if out:
                diff += out[mine]["points"] - out[mine]["conceded"]
        return diff

    # --- evolution ------------------------------------------------------------

    def _tournament(self, fit: np.ndarray) -> np.ndarray:
        picks = self.rng.choice(len(fit), self.args.tournament, replace=False)
        return self.population[int(picks[np.argmax(fit[picks])])]

    def _next_population(self, fit: np.ndarray) -> list[np.ndarray]:
        ranked = np.argsort(-fit)
        nxt = [self.population[int(i)].copy() for i in ranked[: self.args.elites]]
        while len(nxt) < self.args.population:
            child = self._tournament(fit)
            if self.rng.random() < self.args.crossover:
                child = genome.crossover(child, self._tournament(fit), self.rng)
            nxt.append(genome.mutate(child, self.args.sigma, self.args.rate, self.rng))
        return nxt

    def step(self) -> None:
        started = time.monotonic()
        files = []
        for i, g in enumerate(self.population):
            path = self.tmp / f"pop_{i:03d}.json"
            genome.save_json(g, path)
            files.append(path)
        fit, results = self._evaluate(files)
        best = int(np.argmax(fit))
        self.generation += 1
        champ = self.champions_dir / f"gen_{self.generation:04d}.json"
        shutil.copy(files[best], champ)
        shutil.copy(files[best], HERE / "best.json")
        self.hall_of_fame = (self.hall_of_fame + [champ])[-HALL_OF_FAME_SIZE:]
        bench = self._benchmark(champ)
        mine = results[best]
        avg = {k: float(np.mean([r[k] for r in mine])) if mine else 0.0 for k in ("points", "conceded", "damage")}
        valid = fit[fit > -1e8]
        row = {
            "generation": self.generation, "seconds": round(time.monotonic() - started, 1),
            "best": round(float(fit[best]), 2), "mean": round(float(valid.mean()) if len(valid) else 0.0, 2),
            "champ_points": round(avg["points"], 2), "champ_conceded": round(avg["conceded"], 2),
            "champ_damage": round(avg["damage"], 1), "vs_baseline": bench,
        }
        self._log(row)
        self.population = self._next_population(fit)
        self._save()

    def _log(self, row: dict) -> None:
        path = self.run_dir / "history.csv"
        new = not path.exists()
        with open(path, "a", newline="", encoding="utf-8") as f:
            w = csv.DictWriter(f, fieldnames=list(row))
            if new:
                w.writeheader()
            w.writerow(row)
        print(
            f"gen {row['generation']:4d}  {row['seconds']:6.1f}s  best {row['best']:8.1f}  mean {row['mean']:8.1f}"
            f"  champ pts {row['champ_points']:.2f}/{row['champ_conceded']:.2f}  dmg {row['champ_damage']:.0f}"
            f"  vs baseline {row['vs_baseline']:+.0f}",
            flush=True,
        )


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--run", default="default", help="run name (folder under training/runs)")
    p.add_argument("--resume", action="store_true", help="carry on from the run's last saved generation")
    p.add_argument("--generations", type=int, default=0, help="stop after this many (0 = until Ctrl+C)")
    p.add_argument("--population", type=int, default=32)
    p.add_argument("--matches", type=int, default=3, help="matches per genome against the population")
    p.add_argument("--hof-matches", type=int, default=1, help="matches per genome against old champions")
    p.add_argument("--seconds", type=float, default=60.0, help="game seconds per match")
    p.add_argument("--speed", type=float, default=10.0, help="how many times faster than real time")
    p.add_argument("--parallel", type=int, default=12, help="matches at once (each uses 2 game processes)")
    p.add_argument("--baseline-matches", type=int, default=1, help="matches per genome against the walk-and-swing bot")
    p.add_argument("--no-shuffle", action="store_true", help="keep the arena fixed (no random piece swaps)")
    p.add_argument("--elites", type=int, default=4)
    p.add_argument("--tournament", type=int, default=3)
    p.add_argument("--crossover", type=float, default=0.5)
    p.add_argument("--sigma", type=float, default=0.08, help="mutation size")
    p.add_argument("--rate", type=float, default=0.15, help="share of weights each mutation changes")
    p.add_argument("--seed", type=int, default=None)
    args = p.parse_args()
    if args.population % 2:
        p.error("--population must be even")
    trainer = Trainer(args)
    print(f"training run '{args.run}': population {args.population}, {args.parallel} matches at once, "
          f"{args.seconds:.0f} s matches at {args.speed:.0f}x", flush=True)
    try:
        while args.generations <= 0 or trainer.generation < args.generations:
            trainer.step()
    except KeyboardInterrupt:
        print(f"stopped; saved through generation {trainer.generation}")


if __name__ == "__main__":
    main()
