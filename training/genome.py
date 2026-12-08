"""The AI's genome: the weights of one small neural network, and the genetic
operators (random start, crossover, mutation) the trainer uses on it.

The layout must match the game: INPUTS is AiSenses.INPUT_SIZE and OUTPUTS is
AiActions.OUTPUT_SIZE (ai/ai_senses.gd, ai/ai_actions.gd). The game checks the
sizes when it loads a genome and refuses one that doesn't fit.
"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np

INPUTS = 233
HIDDEN = 32
OUTPUTS = 10
# Output slots, in ai/ai_actions.gd's Out order.
OUT_FORWARD = 0

SIZES = (HIDDEN * INPUTS, HIDDEN, OUTPUTS * HIDDEN, OUTPUTS)
GENOME_SIZE = sum(SIZES)


def _offsets() -> list[tuple[int, int]]:
    out: list[tuple[int, int]] = []
    at = 0
    for s in SIZES:
        out.append((at, at + s))
        at += s
    return out


W1, B1, W2, B2 = _offsets()


def random_genome(rng: np.random.Generator) -> np.ndarray:
    """Small random weights (scaled per layer so tanh units start un-saturated).

    The forward output gets a small push, so a fresh AI tends to walk toward the
    goal instead of standing still: that gives the first generations something
    to tell apart.
    """
    g = np.zeros(GENOME_SIZE, dtype=np.float32)
    g[W1[0]:W1[1]] = rng.normal(0.0, 1.0 / np.sqrt(INPUTS), SIZES[0])
    g[W2[0]:W2[1]] = rng.normal(0.0, 1.0 / np.sqrt(HIDDEN), SIZES[2])
    g[B2[0] + OUT_FORWARD] = 0.5
    return g


def crossover(a: np.ndarray, b: np.ndarray, rng: np.random.Generator) -> np.ndarray:
    """Child takes each hidden neuron (its input weights, bias and output
    weights) whole from one parent, so working features aren't torn apart."""
    child = a.copy()
    for j in range(HIDDEN):
        if rng.random() < 0.5:
            child[W1[0] + j * INPUTS:W1[0] + (j + 1) * INPUTS] = b[W1[0] + j * INPUTS:W1[0] + (j + 1) * INPUTS]
            child[B1[0] + j] = b[B1[0] + j]
            child[W2[0] + j:W2[1]:HIDDEN] = b[W2[0] + j:W2[1]:HIDDEN]
    if rng.random() < 0.5:
        child[B2[0]:B2[1]] = b[B2[0]:B2[1]]
    return child


def mutate(g: np.ndarray, sigma: float, rate: float, rng: np.random.Generator) -> np.ndarray:
    """Gaussian noise on a random share (`rate`) of the weights."""
    mask = rng.random(GENOME_SIZE) < rate
    out = g.copy()
    out[mask] += rng.normal(0.0, sigma, int(mask.sum())).astype(np.float32)
    return out


def save_json(g: np.ndarray, path: Path) -> None:
    data = {"layers": [INPUTS, HIDDEN, OUTPUTS], "weights": [round(float(w), 5) for w in g]}
    path.write_text(json.dumps(data, separators=(",", ":")), encoding="utf-8")


def load_json(path: Path) -> np.ndarray:
    data = json.loads(path.read_text(encoding="utf-8"))
    if data["layers"] != [INPUTS, HIDDEN, OUTPUTS]:
        raise ValueError(f"{path}: genome layers {data['layers']} don't match {[INPUTS, HIDDEN, OUTPUTS]}")
    return np.asarray(data["weights"], dtype=np.float32)
