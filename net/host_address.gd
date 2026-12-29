class_name HostAddress
extends Node

## Host only: the addresses others can join at. Those of this PC are known at
## once (home network, and a VPN such as Radmin). For the internet it asks the
## home router (UPnP) to pass the game's port on to this PC, on a thread since
## routers answer slowly, and takes that back when the game is left. It sends
## no RPCs and asks nobody but the router.

signal changed

enum Internet { OFF, ASKING, OPEN, FAILED }

const DISCOVER_MS := 2500
const PROTOCOL := "UDP"
## Seconds the router keeps the port open if the game never closes it (a crash).
const LEASE := 21600
const MAPPING_NAME := "Irrumatio"

var internet := Internet.OFF
var port := Connection.DEFAULT_PORT
var _internet_ip := ""
var _thread: Thread
var _upnp: UPNP


func _init(p_port: int) -> void:
	name = "HostAddress"
	port = p_port


## Starts asking the router; `changed` follows.
func open_to_internet() -> void:
	internet = Internet.ASKING
	_thread = Thread.new()
	_thread.start(_ask_router)


## [label, address] rows; an empty address is still being asked for, or failed.
func rows() -> Array[PackedStringArray]:
	var out: Array[PackedStringArray] = []
	if internet != Internet.OFF:
		out.append(PackedStringArray(["Internet", Connection.text(_internet_ip, port) if _internet_ip else ""]))
	for ip in IP.get_local_addresses():
		var label := kind(ip)
		if label == "VPN" or label == "LAN":
			out.append(PackedStringArray([label, Connection.text(ip, port)]))
	return out


## What an IPv4 address is good for: "VPN", "LAN", "Internet", or "" for none.
static func kind(ip: String) -> String:
	if not ip.is_valid_ip_address() or ip.contains(":"):
		return ""
	var parts := ip.split(".")
	var a := parts[0].to_int()
	var b := parts[1].to_int()
	if a == 0 or a == 127 or (a == 169 and b == 254):
		return ""
	# Radmin and Hamachi use 26.* and 25.*, Tailscale (and providers' shared addresses) 100.64-127.*
	if a == 26 or a == 25 or (a == 100 and b >= 64 and b < 128):
		return "VPN"
	if a == 10 or (a == 192 and b == 168) or (a == 172 and b >= 16 and b < 32):
		return "LAN"
	return "Internet"


## On the thread: [UPNP, public address], or [] when it can't be opened.
func _ask_router() -> Array:
	var upnp := UPNP.new()
	var ip := ""
	if upnp.discover(DISCOVER_MS) == UPNP.UPNP_RESULT_SUCCESS and upnp.get_gateway():
		if upnp.get_gateway().is_valid_gateway():
			ip = upnp.query_external_address()
	# Behind a provider's shared address the open port would lead nowhere.
	var open := kind(ip) == "Internet"
	if open:
		open = false
		for lease: int in [LEASE, 0]:  # some routers only know 0, "until told otherwise"
			if upnp.add_port_mapping(port, port, MAPPING_NAME, PROTOCOL, lease) == UPNP.UPNP_RESULT_SUCCESS:
				open = true
				break
	_finish.call_deferred()
	return [upnp, ip] if open else []


# Also when leaving before the router answered, or its port would stay open.
func _finish() -> void:
	if _thread == null:
		return
	var answer := _thread.wait_to_finish() as Array
	_thread = null
	if not answer.is_empty():
		_upnp = answer[0]
		_internet_ip = answer[1]
	internet = Internet.OPEN if _upnp else Internet.FAILED
	changed.emit()


func _exit_tree() -> void:
	_finish()
	if _upnp:
		_upnp.delete_port_mapping(port, PROTOCOL)
