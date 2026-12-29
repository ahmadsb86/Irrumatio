class_name RouterPort
extends RefCounted

## One UDP port the home router passes on to this PC, by UPnP. HostAddress owns
## it. Every call waits for the router (up to seconds), so use a thread, except
## close(), which must be done before the game quits. Talks to nobody else.

const DISCOVER_MS := 2500
const PROTOCOL := "UDP"
## Seconds the router keeps the port open if the game never closes it (a crash).
## It may choose less, so keep_open() asks again every RENEW_EVERY.
const LEASE := 21600
const RENEW_EVERY := 600.0
const NAME := "Irrumatio"
## Outside ports to try when another PC at home already has the usual one.
const OUTSIDE_TRIES := 4
## Longest wait (ms) for the answer to our own request in close().
const ANSWER_MS := 1500
const HTTP_PORT := 80
const HTTP_OK := 200
const CLOSE_REQUEST := """<?xml version="1.0"?>
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"
s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body>
<u:DeletePortMapping xmlns:u="%s"><NewRemoteHost>*</NewRemoteHost>
<NewExternalPort>%d</NewExternalPort><NewProtocol>UDP</NewProtocol></u:DeletePortMapping>
</s:Body></s:Envelope>"""

var port := 0
## The port friends use: `port`, or one of the next when that was taken.
var outside := 0
## The router's public address once open, else "".
var address := ""
var _upnp := UPNP.new()
## What the router accepted.
var _lease := LEASE


func _init(p_port: int) -> void:
	port = p_port
	outside = p_port


## Finds the router and opens the port; `address` says whether it worked.
func open() -> void:
	if _upnp.discover(DISCOVER_MS) != UPNP.UPNP_RESULT_SUCCESS or _upnp.get_gateway() == null:
		return
	if not _upnp.get_gateway().is_valid_gateway():
		return
	var ip := _upnp.query_external_address()
	if HostAddress.kind(ip) != HostAddress.INTERNET:
		return  # behind a provider's shared address the open port would lead nowhere
	for i in mini(OUTSIDE_TRIES, Connection.MAX_PORT - port + 1):
		outside = port + i
		var result := _ask_to_open()
		if result == UPNP.UPNP_RESULT_SUCCESS:
			address = ip
			return
		if result != UPNP.UPNP_RESULT_CONFLICT_WITH_OTHER_MAPPING:
			return


## Asks for the port again, so it doesn't run out in a long game.
func keep_open() -> bool:
	return _map() == UPNP.UPNP_RESULT_SUCCESS


## Closes the port again. False when the router refused.
func close() -> bool:
	if address.is_empty():
		return true
	address = ""
	return _ask_to_close() or _upnp.delete_port_mapping(outside, PROTOCOL) == UPNP.UPNP_RESULT_SUCCESS


# Some routers only know a lease of 0, "until told otherwise".
func _ask_to_open() -> int:
	var result := UPNP.UPNP_RESULT_SUCCESS as int
	for lease: int in [LEASE, 0]:
		_lease = lease
		result = _map()
		if result == UPNP.UPNP_RESULT_SUCCESS or result == UPNP.UPNP_RESULT_CONFLICT_WITH_OTHER_MAPPING:
			break
	return result


func _map() -> int:
	return _upnp.add_port_mapping(outside, port, NAME, PROTOCOL, _lease)


# Some routers (Haiqa's) refuse the engine's own request, which leaves the remote
# host empty: they want "*" there. So this one is sent by hand, before that.
func _ask_to_close() -> bool:
	var device := _upnp.get_gateway()
	var url := device.igd_control_url.trim_prefix("http://")
	var slash := url.find("/")
	if slash < 0:
		return false
	var host := url.left(slash).split(":")
	var http := HTTPClient.new()
	var deadline := Time.get_ticks_msec() + ANSWER_MS
	http.connect_to_host(host[0], host[1].to_int() if host.size() > 1 else HTTP_PORT)
	if not _wait_while(http, [HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING], deadline):
		return false
	if http.get_status() != HTTPClient.STATUS_CONNECTED:
		return false
	var headers: PackedStringArray = [
		'Content-Type: text/xml; charset="utf-8"',
		'SOAPAction: "%s#DeletePortMapping"' % device.igd_service_type,
	]
	http.request(HTTPClient.METHOD_POST, url.substr(slash), headers, CLOSE_REQUEST % [device.igd_service_type, outside])
	if not _wait_while(http, [HTTPClient.STATUS_REQUESTING], deadline):
		return false
	return http.get_response_code() == HTTP_OK


func _wait_while(http: HTTPClient, states: Array[int], deadline: int) -> bool:
	while http.get_status() in states:
		if Time.get_ticks_msec() > deadline:
			return false
		http.poll()
		OS.delay_msec(5)
	return true
