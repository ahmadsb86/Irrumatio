# Training the AI opponent

The AI is a small neural network. A genetic algorithm trains it by self-play:
every generation, each AI in the population plays the real game (headless,
10x speed) against other AIs and against champions of earlier generations.
The best survive, and the rest are replaced by mutated mixes of the winners.

## One-time setup

```powershell
python -m pip install -r training\requirements.txt
```

## Train (for example, overnight)

```powershell
python training\train.py --run night1
```

- It saves after every generation, so Ctrl+C (or a reboot) loses at most one.
- To carry on later: `python training\train.py --run night1 --resume`
- The newest champion is always copied to `training\best.json`.
- Progress is printed and written to `training\runs\night1\history.csv`.
  `vs baseline` is the champion's point difference against a fixed
  walk-and-swing bot over two matches (positive = it beats it).
- Every champion is kept in `training\runs\night1\champions\`.
- Keep the PC awake (no sleep) while it runs. One generation takes about
  1.5 minutes on a 24-thread CPU with `--parallel 12`. Use `--parallel 6` to
  leave the PC usable while it trains. The GPU is not used: the networks are tiny.

## Play against it

```powershell
powershell -ExecutionPolicy Bypass -File tools\play_vs_ai.ps1
```

You host in a window and the AI joins. Pass `-Genome` to play an older
champion, for example `-Genome training\runs\night1\champions\gen_0050.json`.

## Useful options

| Option | Default | What it does |
| --- | --- | --- |
| `--population` | 32 | AIs per generation (even number) |
| `--matches` | 3 | matches per AI against the population each generation |
| `--hof-matches` | 1 | matches per AI against old champions |
| `--seconds` | 60 | game seconds per match |
| `--speed` | 10 | game speed while training |
| `--parallel` | 12 | matches at once (each uses 2 game processes) |
| `--baseline-matches` | 1 | matches per AI against a fixed walk-and-swing bot |
| `--sigma` / `--rate` | 0.08 / 0.15 | mutation size / share of weights mutated |

If you change what the AI sees or does (`ai/ai_senses.gd`, `ai/ai_actions.gd`),
update the sizes in `training/genome.py` and start a new run: old genomes
won't fit.
