class_name PlayerMatchNet
extends PlayerShopNet

## The match's networking: flags, mints, captures and starting a match. Player
## (player.gd) extends this, so these RPCs live on the player nodes, and every
## peer runs it. Split out of player.gd only to keep files small; see CLAUDE.md
## rule 1.
##
## The server alone decides, from the players' synced positions: the HOST's
## player node ticks the match (_server_match_tick) and sends every broadcast
## (set_flag, set_mint), so they arrive in order. Every peer keeps the result
## in its MatchState. Clients never ask for anything here.

## Captures this player made (set_points shares them; a team's score is the sum).
var points := 0
## Server, host's node: seconds the winner is still shown for.
var _win_left := 0.0
## Server, host's node: the BuildWorld.version mints were last settled at.
var _settled_version := -1


## The host's player node, which speaks for the match.
func _match_host() -> PlayerMatchNet:
	for p: PlayerMatchNet in _players():
		if str(p.name).to_int() == SeedLayout.HOST_PEER:
			return p
	return null


func _players() -> Array[Node]:
	return get_tree().get_nodes_in_group("players")


func _peer() -> int:
	return str(name).to_int()


# --- Server: starting a match ---------------------------------------------------


## Server: the peer that owns this node has loaded the arena. The second player
## starts the match; a later one is told how it stands and buys, then spawns.
func _server_welcome(peer_id: int) -> void:
	if SeedLayout.with_line:
		return  # a dev run: no match, just the old line
	var host := _match_host()
	if multiplayer.get_peers().size() <= 1:
		host._server_start_match()
		return
	var state := MatchState.of(get_tree())
	for team in MatchRules.TEAMS:
		host.set_flag.rpc_id(
			peer_id,
			team,
			state.flag_state[team],
			state.flag_carrier[team],
			state.flag_position[team],
			state.flag_return_left[team]
		)
	for cell: Vector3 in state.mint_owner:
		host.set_mint.rpc_id(peer_id, cell, state.mint_owner[cell])
	host.set_teleports.rpc_id(peer_id, _to_data(TeleportWorld.of(get_tree()).all()))
	for p: PlayerMatchNet in _players():
		p.set_points.rpc_id(peer_id, p.points)
	_server_respawn(true, MatchRules.buy_time)


## Server, host's node: a clean arena, no captures, starting credits and bricks, and time
## to buy before everyone spawns together.
func _server_start_match() -> void:
	_win_left = 0.0
	BuildWorld.of(get_tree()).apply_snapshot(SeedLayout.pieces())
	receive_world_state.rpc(SeedLayout.pieces(), {})
	_on_match_started()
	set_teleports.rpc([])
	for team in MatchRules.TEAMS:
		_server_send_flag_home(team)
	for cell: Vector3 in SeedLayout.mint_cells():
		set_mint.rpc(cell, MatchRules.NO_TEAM)
	for p: PlayerMatchNet in _players():
		p.set_points.rpc(0)
		p._server_reset_wallet()
		p._server_respawn(true, MatchRules.buy_time)


func _on_match_started() -> void:
	MatchState.of(get_tree()).start_clock()


# --- Server: the match ------------------------------------------------------------


## Server, host's node, every physics frame.
func _server_match_tick(delta: float) -> void:
	if _win_left > 0.0:
		_win_left -= delta
		if _win_left <= 0.0:
			_server_start_match()
		return
	_server_settle_mints()
	for p: PlayerMatchNet in _players():
		if not p.respawn_pending:
			_server_touch_flags(p)
	_server_watch_flags()


func _server_touch_flags(p: PlayerMatchNet) -> void:
	var state := MatchState.of(get_tree())
	var team := SeedLayout.team_of(p._peer())
	var enemy := MatchRules.other_team(team)
	var at := p._server_position()
	if state.flag_state[team] == MatchState.Flag.DROPPED and MatchRules.touches(at, state.flag_position[team]):
		_server_send_flag_home(team)
	if state.flag_state[enemy] != MatchState.Flag.CARRIED:
		var home := state.flag_state[enemy] == MatchState.Flag.HOME
		var lies := state.flag_position[enemy]
		if MatchRules.touches_home_flag(at, enemy) if home else MatchRules.touches(at, lies):
			set_flag.rpc(enemy, MatchState.Flag.CARRIED, p._peer(), at, 0.0)
	elif state.flag_carrier[enemy] == p._peer() and MatchRules.touches(at, MatchRules.flag_home(team)):
		_server_capture(p)


## Dropped flags go home when their time is up or nothing holds them any more,
## and fall when the piece under them is broken. A carrier who left the game
## lets go.
func _server_watch_flags() -> void:
	var state := MatchState.of(get_tree())
	for team in MatchRules.TEAMS:
		if state.flag_state[team] == MatchState.Flag.CARRIED:
			if not _is_here(state.flag_carrier[team]):
				_server_send_flag_home(team)
		elif state.flag_state[team] == MatchState.Flag.DROPPED:
			var lies := state.flag_position[team]
			var rests := MatchRules.resting_place(lies, BuildWorld.of(get_tree()).registry)
			if state.flag_return_left[team] <= 0.0 or not rests.is_finite():
				_server_send_flag_home(team)
			elif not rests.is_equal_approx(lies):
				set_flag.rpc(team, MatchState.Flag.DROPPED, 0, rests, state.flag_return_left[team])


func _is_here(peer_id: int) -> bool:
	return peer_id == SeedLayout.HOST_PEER or multiplayer.get_peers().has(peer_id) or multiplayer.get_peers().is_empty()


func _server_send_flag_home(team: int) -> void:
	set_flag.rpc(team, MatchState.Flag.HOME, 0, MatchRules.flag_home(team), 0.0)


## Server: this player dies, falls or is sent back: it lets go of a flag, which
## lands under it, or goes home from over the void.
func _server_drop_flag() -> void:
	var state := MatchState.of(get_tree())
	var team := state.carried_by(_peer())
	if team == MatchRules.NO_TEAM:
		return
	var rests := MatchRules.resting_place(_server_position(), BuildWorld.of(get_tree()).registry)
	var host := _match_host()
	if rests.is_finite():
		host.set_flag.rpc(team, MatchState.Flag.DROPPED, 0, rests, MatchRules.FLAG_RETURN_TIME)
	else:
		host._server_send_flag_home(team)


## A capture: everyone starts again from their spawn, builds, credits and
## mints stay. The last one ends the match.
func _server_capture(p: PlayerMatchNet) -> void:
	for team in MatchRules.TEAMS:
		_server_send_flag_home(team)
	p.set_points.rpc(p.points + 1)
	var wait := PlayerHealth.respawn_delay
	if MatchState.of(get_tree()).winner() != MatchRules.NO_TEAM:
		_win_left = MatchRules.WIN_TIME
		wait = MatchRules.WIN_TIME * 2.0  # outlasts the banner; the next match restarts it
	for other: PlayerMatchNet in _players():
		other._server_respawn(true, wait)


func _server_settle_mints() -> void:
	var world := BuildWorld.of(get_tree())
	if world.version == _settled_version:
		return
	_settled_version = world.version
	var state := MatchState.of(get_tree())
	var now := MintNetwork.settle(world.registry, world.owners, state.mint_owner)
	for cell: Vector3 in now:
		if now[cell] != state.mint_owner[cell]:
			set_mint.rpc(cell, now[cell])


## Server, host's node: a mint paid; every player of the team holding it gets it.
func _server_on_mint_paid(cell: Vector3) -> void:
	var team := MatchState.of(get_tree()).mint_owner[cell]
	for p: PlayerMatchNet in _players():
		if SeedLayout.team_of(p._peer()) == team and _is_here(p._peer()):
			p._server_mint_paid()


# --- Broadcasts -------------------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func set_flag(team: int, state: int, carrier: int, at: Vector3, return_left: float) -> void:
	MatchState.of(get_tree()).set_flag(team, state, carrier, at, return_left)


@rpc("authority", "call_local", "reliable")
func set_mint(cell: Vector3, team: int) -> void:
	MatchState.of(get_tree()).set_mint(cell, team)


@rpc("authority", "call_local", "reliable")
func set_points(value: int) -> void:
	points = value
