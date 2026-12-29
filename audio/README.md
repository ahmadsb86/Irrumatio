# Sound

Everything heard in the game is made by the code in `audio/source/`: no recordings, no
samples, no sound libraries, no generators. So there is nothing to license beyond
the game itself. If a sound from somewhere else is ever added, list it here with its
source and license.

## Changing a sound

Needs Python with numpy. Make the WAVs somewhere outside the project, then pack them:

    python audio/source/make_effects.py OUT/effects [name ...]
    python audio/source/make_music.py OUT/music [name ...]
    Summer.exe --headless --path . --script res://audio/source/pack_sounds.gd -- OUT/effects OUT/music

`audio/sounds/` then has the new files. A sound with several recordings is
`name_1`, `name_2`, ...; the game picks one at random, never the same twice in a row.
How loud sounds are against each other is decided in the Python; how far they carry
and which gives way is in `sound_bank.gd`.

A new sound also needs a line in `SoundBank.PLAYED`.

## How it fits together

`GameSound.start` (one line in `main.gd`) makes `/root/GameSound`, which only listens to
what each player's own game already knows. It sends nothing. A headless game has no sound.

| File | What it does |
| --- | --- |
| `game_sound.gd` | Starts everything and calls the rest every frame |
| `sound_bank.gd` | The recordings, loaded at launch, and how each is played |
| `sound_voices.gd` | A fixed set of players: distance, direction, dull behind builds, what gives way |
| `sound_mixer.gd` | The buses, volumes, ducking, muffling, echo |
| `sound_settings.gd` | The volumes, in `user://sound.cfg` |
| `player_sounds.gd`, `foot_ground.gd` | Steps, hops, landings and slides of every player, and what they walk on |
| `own_sounds.gd` | The player's own hands, fall, money and countdown |
| `combat_sounds.gd` | Hits and knockouts, from `CombatWatcher` |
| `arena_sounds.gd` | Builds, teleporters, thrown things, smoke, blasts |
| `match_sounds.gd` | Flags, captures, mints, winning and losing |
| `music_director.gd` | Which parts of the tune play, by what the match is doing |
| `ambience.gd` | Wind, and far sounds now and then |

The tests are in `tests/sound_tests.gd`.
