class_name MatchState
extends Node

## What this machine knows about the match: both flags and who holds each
## mint. One per machine at /root/MatchState, on every peer; it never sends or
## receives RPCs. PlayerMatchNet's broadcasts write it, the HUD and MatchView
## read it. Captures are the players' `points`; credits and bricks are on each player
## (PlayerShopNet).

## A flag was taken, dropped, sent home or captured.
signal flag_changed(team: int)
signal mint_changed(cell: Vector3)
## A held mint just paid (each peer times it itself, for show).
signal mint_paid(cell: Vector3)

enum Flag { HOME, CARRIED, DROPPED }

const NODE_NAME := "MatchState"

## By team: where its flag is (Flag), who carries it (peer id, 0 = nobody),
## where it stands (the middle of its row) or lies, and the seconds until a dropped one goes home.
var flag_state: Array[int] = [Flag.HOME, Flag.HOME]
var flag_carrier: Array[int] = [0, 0]
var flag_position: Array[Vector3] = [MatchRules.flag_home(0), MatchRules.flag_home(1)]
var flag_return_left: Array[float] = [0.0, 0.0]
## Mint cell -> the team holding it, or MatchRules.NO_TEAM.
var mint_owner: Dictionary[Vector3, int] = {}
## Mint cell -> seconds since it was taken or last paid.
var mint_clock: Dictionary[Vector3, float] = {}
## Seconds since the match started, which sets the build price. Each peer counts
## for itself; it stands still until a match starts.
var match_time := 0.0
var match_running := false


## This machine's MatchState, created on first use.
static func of(tree: SceneTree) -> MatchState:
	var state := tree.root.get_node_or_null(NODE_NAME) as MatchState
	if state == null or state.is_queued_for_deletion():
		if state:
			state.name = NODE_NAME + "_old"  # free the name for the new one
		state = MatchState.new()
		state.name = NODE_NAME
		tree.root.add_child(state)
	return state


func _init() -> void:
	for cell: Vector3 in SeedLayout.mint_cells():
		mint_owner[cell] = MatchRules.NO_TEAM
		mint_clock[cell] = 0.0


func _physics_process(delta: float) -> void:
	if match_running:
		match_time += delta
	for team in MatchRules.TEAMS:
		if flag_state[team] == Flag.DROPPED:
			flag_return_left[team] = maxf(flag_return_left[team] - delta, 0.0)
	for cell: Vector3 in mint_owner:
		if mint_owner[cell] == MatchRules.NO_TEAM:
			continue
		mint_clock[cell] += delta
		if mint_clock[cell] >= MatchRules.MINT_PAY_TIME:
			mint_clock[cell] -= MatchRules.MINT_PAY_TIME
			mint_paid.emit(cell)


func start_clock() -> void:
	match_time = 0.0
	match_running = true


## Bricks a build costs now, and breaking one pays.
func build_price() -> int:
	return MatchRules.build_price(match_time)


func set_flag(team: int, state: int, carrier: int, position: Vector3, return_left: float) -> void:
	flag_state[team] = state
	flag_carrier[team] = carrier
	flag_position[team] = position
	flag_return_left[team] = return_left
	flag_changed.emit(team)


func set_mint(cell: Vector3, team: int) -> void:
	mint_owner[cell] = team
	mint_clock[cell] = 0.0
	mint_changed.emit(cell)


## The team whose flag this peer carries, or MatchRules.NO_TEAM.
func carried_by(peer_id: int) -> int:
	for team in MatchRules.TEAMS:
		if flag_state[team] == Flag.CARRIED and flag_carrier[team] == peer_id:
			return team
	return MatchRules.NO_TEAM


## The team that has won, or MatchRules.NO_TEAM while the match goes on.
func winner() -> int:
	var totals: Array[int] = [0, 0]
	for node: Node in get_tree().get_nodes_in_group("players"):
		totals[SeedLayout.team_of(str(node.name).to_int())] += (node as Player).points
	for team in MatchRules.TEAMS:
		if totals[team] >= MatchRules.CAPTURES_TO_WIN:
			return team
	return MatchRules.NO_TEAM
