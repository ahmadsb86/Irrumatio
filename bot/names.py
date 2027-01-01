"""What each number a bot sees means, in the order bot_vec (sim/cpp/bot/bot_obs.cpp) writes them."""

ITEMS = ["bat", "build tool", "smoke", "impulse", "cross", "ortho", "zone"]
GOODS = ["bat", "slide", "impulse", "smoke", "cross", "ortho", "zone"]
KINDS = ["cross", "ortho", "zone"]
PLACE = ["to the right", "above", "ahead", "distance", "nearness", "turn: right", "turn: ahead", "look up by"]
MOTION = ["speed right", "speed up", "speed ahead"]


def names() -> list[tuple[str, str]]:
    """(group, name) for every number."""
    out: list[tuple[str, str]] = []

    def add(group: str, *what: str) -> None:
        out.extend((group, w) for w in what)

    def many(group: str, front: str, what: list[str]) -> None:
        add(group, *(f"{front} {w}" for w in what))

    me = "itself"
    add(me, "along the arena", "across the arena", "height", "place in its cell, along", "place in its cell, across", "height over the floor",
        "facing (sin)", "facing (cos)", "looking up", "facing x2 (sin)", "facing x2 (cos)", "facing x4 (sin)", "facing x4 (cos)", *MOTION,
        "on the ground", "health", "stun left", "heavy stun", "swing cooldown", "being knocked back")
    many(me, "holds", ITEMS)
    bag = "what it has"
    add(bag, "bat in hand", "owns a bat", "credits", "bricks", "build price", "builds it can pay", "match time", "slides", "slide cooldown")
    add(me, "sliding")
    add(bag, "impulses", "smokes")
    add(me, "charging a throw", "charge")
    many(bag, "bought:", GOODS)
    many(bag, "in stock:", KINDS)
    add(me, "hops in a row", "time on the ground", "impulse flight", "on a wall", "wall used up", "spawn protection", "respawn wait",
        "just respawned", "a bat hit teleports now")
    ray = "under the crosshair"
    add(ray, "nothing", "a build", "a wall", "along", "up", "across", "is a ramp", "is its own", "is damaged")
    foe = "the opponent"
    add(foe, "in sight", "has the flag", "seconds since seen", *PLACE, *MOTION, "facing (sin)", "facing (cos)", "along the arena",
        "across the arena", "height")
    many(foe, "holds", ITEMS)
    add(foe, "bare fists", "stun left", "charging a throw")
    for flag in ("its own flag", "the flag to take"):
        add(flag, "at home", "carried", "dropped", *PLACE, "goes home in")
    add("home", *PLACE, "own captures", "their captures")
    for i in range(4):
        add(f"mint {i + 1}", *PLACE, "is its own", "is theirs")
    for whose in ("own teleporters", "their teleporters"):
        for i in range(6):
            many(whose, f"{i + 1}", ["there", *KINDS, "along", "across", "up"])
    add("captures of teleporters", "it captures", "its time", "they capture", "their time", "one in reach")
    for whose in ("its throws", "their throws"):
        many(whose, "bat", ["flies", *PLACE, *MOTION])
        for g in ("smoke", "impulse"):
            many(whose, g, ["flies", *PLACE])
    for i in range(3):
        many("smoke clouds", f"{i + 1}", ["there", "along", "across", "up", "age"])
    add("the game", "practice", "reaction delay")
    go = "teleporting"
    add(go, "own one that leads on", *PLACE, "it leads along", "it leads across", "it leads up", "how many lead on")
    add(go, "floor for one", "floor along", "floor across", "floor up", "one fits there")
    many(go, "would connect:", KINDS)
    add("mint 5", *PLACE, "is its own", "is theirs")
    return out


MOVES = ["stay", "forward", "back", "left", "right", "forward left", "forward right", "back left", "back right"]
JUMP = ["no", "jump"]
CAPTURE = ["no", "capture"]
USES = ["nothing", "light swing", "heavy swing", "floor", "ramp", "charge bat", "charge smoke", "charge impulse", "let go", "drop smoke",
        "cross", "ortho", "zone", "pick up", "slide", *(f"buy {g}" for g in GOODS)]
YAWS = [0, 1.5, -1.5, 4, -4, 8, -8, 15, -15, 25, -25, 40, -40, 60, -60, 90, -90, 130, -130, 180, "ahead", "back", "side +", "side -"]
PITCHES = [-85, -70, -55, -45, -37, -30, -23, -17, -11, -5, 0, 5, 11, 18, 28, 42, 65]
