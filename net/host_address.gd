class_name HostAddress
extends Node

## Host only: the addresses others can join at. Those of this PC are known at
## once (home network, and a VPN such as Radmin). For the internet it asks the
## home router to pass the game's port on to this PC (RouterPort), on a thread
## since routers answer slowly, asks again now and then, and takes that back when
## the game is left. It sends no RPCs and asks nobody but the router.

signal changed

enum Internet { OFF, ASKING, OPEN, FAILED }

const INTERNET := "Internet"

var internet := Internet.OFF
var port := Connection.DEFAULT_PORT
var _router: RouterPort
var _thread: Thread
var _renew_left := RouterPort.RENEW_EVERY


func _init(p_port: int) -> void:
	name = "HostAddress"
	port = p_port


## Starts asking the router; `changed` follows.
func open_to_internet() -> void:
	internet = Internet.ASKING
	_router = RouterPort.new(port)
	_thread = Thread.new()
	_thread.start(_open_port)


func _process(delta: float) -> void:
	if internet != Internet.OPEN or _thread:
		return
	_renew_left -= delta
	if _renew_left <= 0.0:
		_renew_left = RouterPort.RENEW_EVERY
		_thread = Thread.new()
		_thread.start(_keep_port_open)


## [label, address] rows; an empty address is still being asked for, or failed.
func rows() -> Array[PackedStringArray]:
	var out: Array[PackedStringArray] = []
	if internet != Internet.OFF:
		var ip := _router.address if internet == Internet.OPEN else ""
		out.append(PackedStringArray([INTERNET, Connection.text(ip, port) if ip else ""]))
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
	return INTERNET


# On the thread, like the next one.
func _open_port() -> void:
	_router.open()
	_finish.call_deferred()


func _keep_port_open() -> void:
	_router.keep_open()
	_finish.call_deferred()


# Also when leaving before the router answered, or its port would stay open.
func _finish() -> void:
	if _thread == null:
		return
	_thread.wait_to_finish()
	_thread = null
	if internet == Internet.ASKING:
		internet = Internet.OPEN if _router.address else Internet.FAILED
		changed.emit()


func _exit_tree() -> void:
	_finish()
	if _router and not _router.close():
		push_warning("HostAddress: the router didn't close port %d" % port)
