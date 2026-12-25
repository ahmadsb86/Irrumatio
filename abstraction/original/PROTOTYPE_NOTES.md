# GRID

A two-player abstract strategy prototype. Single-file HTML/CSS/JS, no build step. Open `grid.html` in a browser.

## The game (current state)

A 12×12 board. Two teams (blue, red) place pieces that project **influence** onto tiles. Either side may move any piece at any time — there are no turns yet. The whole game is currently a sandbox for experimenting with rules.

**Piece types** (each team starts with 3 zones, 2 crosses, 1 ortho):
- **O — Ortho**: holds its entire row and column.
- **X — Cross**: holds both diagonals.
- **Z — Zone**: holds the 8 tiles in radius 1.

**Highlights**: every tile a piece holds is tinted that team's color. Tiles held by both teams show as purple.

**Connections** form between any two same-team pieces when one sits on a tile the other holds. They render as glowy white lines.

**Modes** (mutually exclusive, optional; chosen via side-panel buttons):
- *Mutual annihilation* — any two opposing connections that cross both disappear.
- *Blocking* — older connections win. A new connection can't form across an existing opposing one.
- *Shorter wins* — shorter connections beat longer ones; ties broken by recency.
- *New connection wins* — newer connections beat older ones. A new connection crossing an older opposing one severs and replaces it. Exception: a **slide move** that re-establishes a previously-severed connection cannot cut back the connection that severed it. However, if the slide moves the piece clear of the intersection, the connection reforms freely (and the cutter is unaffected).
- *Restrict mode* (independent toggle) — you can only drop a piece on a tile already held by your team.
- *Interference — friendly pieces* (independent toggle) — a team's own pieces block its connections. If piece A and B have a connection whose line passes through a same-team piece C, the A-B connection stops at C (A-C can form instead).
- *Interference — all pieces* (independent toggle, stronger) — both friendly and opposing pieces block connections. An opposing piece on the line severs it.

**Interference + new connection wins**: Moving a blocker piece out of the way to unblock a connection gives that connection a freshness boost equal to `moveCounter` (the blocker's stamp). In `new-wins` mode, the newly-unblocked connection is therefore treated as freshly formed and can cut any older crossing opponents.

**Board size**: Adjustable in even increments (6–20). Changing the size resets the board with pieces placed proportionally (at ¼, ½, ¾ of the board width for row 0; one step offset for row 1 zones). Implemented via `buildBoard()` which rebuilds the cell DOM and updates `grid` template columns/rows.

**Slide moves**: A move is a *slide* when the piece moves along the line of control of a same-team piece it is currently geometrically connected to. Lines of control by type:
- **Ortho** pivot: slide along its row (same row throughout) or its column (same column throughout).
- **Cross** pivot: slide along one of its diagonals (keeping the invariant r−c or r+c constant).
- **Zone** pivot: zones have no lines of control; no piece can slide along a zone.

Example: a cross piece on column 4 that is connected to an ortho piece also on column 4 can slide vertically (up or down column 4) — that is a slide along the ortho's column. Slide moves are mechanically significant only in *new connection wins* mode, where the cut-back exception applies.

**Controls**: drag pieces freely. Right-click for chess.com-style planning marks (click = orange tile, drag = arrow, shift snaps to 45°). Left-click clears planning. Arrow keys step through move history. `f` toggles fullscreen. Double-click a piece to swap its team (debug convenience).

## Architecture

Everything is in `grid.html`. The script is organized into clearly-commented sections — search for the `// ============ ` banners:

- **State**: `pieces[]` (id, team, type, row, col, stamp, slideTarget, slideFromRow, slideFromCol, slideFromStamp, movedFromRow, movedFromCol), `mode`, `interferenceMode`, `restrictMode`, `draggingId`, `moveCounter`, `history[]`. The `slide*` fields are set when a piece's last move was a slide (`new-wins` mode). `movedFrom*` is set on every move and used by interference mode to detect clearance freshness boosts.
- **Highlights** (`computeHighlights`, `pieceHighlightTiles`): pure functions of `pieces`.
- **Connections** (`computeConnections`, `resolveConnections`, `drawConnections`): pure functions of `pieces` + `mode`. Each render builds the list of all *potential* connections, then the resolver picks which actually exist under the current mode.
- **Rendering** (`render`, `renderHighlights`): `render` rebuilds piece DOM and highlights; `renderHighlights` only updates highlight classes and connection SVG (safe to call mid-drag, when rebuilding piece DOM would cancel the browser's drag).
- **Drag & drop**: standard HTML5 DnD. During drag the dragged piece is excluded from `computeHighlights` and `computeConnections` so you see "the board without this piece."
- **Planning**: right-click highlights and arrows, drawn on the same SVG overlay as connection lines.
- **History**: each successful drop snapshots `{pieces, nextId, moveCounter}`. Arrow keys navigate; making a new move from the past truncates the future.
- **Fullscreen, modes, restrict, planning** are each their own small section.

## The state principle (don't break this)

**All board state visible on screen is derivable from `pieces[]` + `mode` + `moveCounter`.** There is no hidden cut state, no "this pair was severed and we remember why," no per-connection metadata that persists across renders. A previous iteration tried to track severed pairs and produced invisible-line bugs that were impossible to reason about. The current design replaces that with: each render, compute all potential connections, then deterministically resolve which ones render based purely on current state.

If you find yourself wanting to add a `Map<pairKey, somethingPersistent>`, stop and ask whether the same effect can be achieved by a piece-level field that snapshots cleanly into history. The `stamp` field on pieces is the model — it's per-piece, it round-trips through undo, and the resolver reads it without needing to remember anything about past renders.

## The vision

This prototype is the seed of a real two-player game. The intended trajectory:

**Player tokens.** Add a fourth piece type: a single **player marker** per team. The player moves a fixed budget per turn (e.g., 3 tiles, Chebyshev distance).

**Pieces become flags.** What are currently called Ortho/Cross/Zone become **flags** the player can pick up or drop on the tile they're standing on. A team's projected influence comes only from flags currently on the board; picked-up flags project nothing. This makes piece placement a deliberate action, not a god-mode drag.

**Connections become teleporters.** Two flags joined by a connection link a teleporter pair. A player standing on one flag can spend movement to instantly traverse to the other. The strategic depth comes from building, defending, and severing teleporter networks. The cutting modes (and any new ones) determine how networks break.

**Turn structure.** Real turns (alternating, with a movement budget), replacing the current "either side moves anything anytime" sandbox.

**Win condition.** TBD — probably some king-of-the-hill or territory-capture mechanic that uses teleporter mobility meaningfully.

**Eventually: an AI.** Once the rules stabilize, build a simple agent (likely MCTS or minimax with a hand-crafted eval) to play against and to validate that the rules produce a deep game.

The prototype is the playground for finding out which combination of cutting rules, piece economy, and movement budget produces interesting strategy. Mechanisms get added, tried, discarded; the goal is a game worth playing, not a finished feature set. Keep the codebase simple enough that throwing pieces out is cheap.

## Working on this code

- One file. No build. Edit and refresh.
- Section banners (`// ============`) are load-bearing for navigation — preserve them.
- Touch the state principle with care. New rule ideas should fit into `resolveConnections` if possible.
- Test by playing. There's no test suite; the loop is "make a change, open the file, try to break it."