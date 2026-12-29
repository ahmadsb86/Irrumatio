class_name ConnectionTests
extends RefCounted

## Addresses, i.e. what a friend types (Connection) and what the host is shown
## (HostAddress), and the pause menu taking the mouse and the buttons. Opens
## no connection and asks no router. Run by tests/test_runner.gd.

const TESTS: Array[String] = [
	"test_join_address",
	"test_address_kinds",
	"test_host_address_rows",
	"test_failed_router_is_asked_again",
	"test_pause_menu_blocks_the_buttons",
]

var t: TestRunner


## A router that can't be reached the first time, and gives another outside port.
class LateRouter:
	extends RouterPort
	var asked := 0

	func open() -> void:
		asked += 1
		if asked > 1:
			outside = port + 1
			address = "8.8.8.8"

	func close() -> bool:
		return true


func _init(runner: TestRunner) -> void:
	t = runner


func test_join_address() -> bool:
	var port := Connection.DEFAULT_PORT
	t.check_eq(Connection.parse("26.1.2.3"), {"host": "26.1.2.3", "port": port}, "an address alone uses the usual port")
	t.check_eq(Connection.parse(" 26.1.2.3:77 "), {"host": "26.1.2.3", "port": 77}, "address and port, spaces ignored")
	for bad: String in ["", "  ", ":9999", "1.2.3.4:", "1.2.3.4:x", "1.2.3.4:0", "1.2.3.4:70000", "a b", "1:2:3"]:
		t.check_eq(Connection.parse(bad), {}, "'%s' is no address" % bad)
	t.check_eq(Connection.text("1.2.3.4", port), "1.2.3.4", "the usual port isn't shown")
	t.check_eq(Connection.text("1.2.3.4", 77), "1.2.3.4:77", "another port is")
	return true


func test_address_kinds() -> bool:
	var kinds := {
		"26.10.0.1": "VPN",
		"100.64.0.1": "VPN",
		"192.168.1.5": "LAN",
		"10.0.0.2": "LAN",
		"172.16.0.1": "LAN",
		"172.32.0.1": "Internet",
		"8.8.8.8": "Internet",
		"127.0.0.1": "",
		"169.254.3.3": "",
		"fe80::1": "",
		"": "",
	}
	for ip: String in kinds:
		t.check_eq(HostAddress.kind(ip), kinds[ip], "kind of '%s'" % ip)
	return true


func test_host_address_rows() -> bool:
	var addresses := HostAddress.new(Connection.DEFAULT_PORT)
	for row in addresses.rows():
		t.check(row[0] == "VPN" or row[0] == "LAN", "only this PC's own addresses before the router is asked")
		t.check(not row[1].is_empty(), "and each of them is known")
	addresses.internet = HostAddress.Internet.FAILED
	t.check_eq(addresses.rows()[0], PackedStringArray(["Internet", ""]), "a refusal leaves the internet address empty")
	addresses.free()
	return true


func test_failed_router_is_asked_again() -> bool:
	var addresses := HostAddress.new(Connection.DEFAULT_PORT)
	var router := LateRouter.new(Connection.DEFAULT_PORT)
	addresses._router = router
	addresses.open_to_internet()
	addresses._finish()
	t.check_eq(addresses.internet, HostAddress.Internet.FAILED, "the first try fails")
	addresses._process(HostAddress.RETRY_FIRST * 0.5)
	t.check(addresses._thread == null, "it waits a little")
	addresses._process(HostAddress.RETRY_FIRST)
	addresses._finish()
	t.check_eq(router.asked, 2, "then asks again")
	t.check_eq(addresses.rows()[0], PackedStringArray(["Internet", "8.8.8.8:10000"]), "and shows the port it got")
	addresses.free()
	return true


func test_pause_menu_blocks_the_buttons() -> bool:
	var player := t.player
	var menu := PauseMenu.new()
	t.root.add_child(menu)
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	player.player_hud.shop.close()
	player.player_input.handle(escape)
	t.check(menu.visible, "Escape opens the pause menu")
	t.check(player.player_input.blocked(), "nothing is built or swung behind it")
	player.player_input.handle(escape)
	t.check(not menu.visible, "Escape again closes it")
	t.check(not player.player_input.blocked(), "and the buttons work again")
	menu.free()
	return true
