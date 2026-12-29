class_name Connection
extends RefCounted

## Makes the network peer a game is hosted on or joined with [NETWORK]. Main is the only
## caller and only knows it as a MultiplayerPeer, so a Steam peer can take
## ENet's place here without touching the rest: the host is peer 1 either way.

const DEFAULT_PORT := 9999
const MAX_PORT := 65535
## Seconds a join may take before it counts as failed.
const JOIN_TIMEOUT := 10.0


## The host's peer, or null when the port is taken.
static func host(port: int) -> MultiplayerPeer:
	var peer := ENetMultiplayerPeer.new()
	return peer if peer.create_server(port) == OK else null


## A joining peer (still connecting), or null for an address that can't be one.
static func join(address: String, port: int) -> MultiplayerPeer:
	var target := parse(address, port)
	if target.is_empty():
		return null
	var peer := ENetMultiplayerPeer.new()
	return peer if peer.create_client(target["host"] as String, target["port"] as int) == OK else null


## "host" or "host:port" as {host, port}, or {} when it is neither.
static func parse(address: String, default_port := DEFAULT_PORT) -> Dictionary:
	var parts := address.strip_edges().split(":")
	if parts.size() > 2 or parts[0].is_empty() or parts[0].contains(" "):
		return {}
	var port := default_port
	if parts.size() == 2:
		if not parts[1].is_valid_int():
			return {}
		port = parts[1].to_int()
	return {"host": parts[0], "port": port} if port > 0 and port <= MAX_PORT else {}


## What a friend types to reach `ip`: the port only when it isn't the usual one.
static func text(ip: String, port: int) -> String:
	return ip if port == DEFAULT_PORT else "%s:%d" % [ip, port]
