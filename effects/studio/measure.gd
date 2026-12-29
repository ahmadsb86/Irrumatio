extends "res://effects/studio/film.gd"

## Dev only: what a busy moment costs. Run without --fixed-fps:
##   Summer.exe --path . --script res://effects/studio/measure.gd -- busy size=1920x1080
## Prints the usual frame time with nothing going on and with three smokes up while
## something breaks, lands a hit or goes off four times a second, turn about.

const ROUNDS := 3
const FRAMES := 400
const EVERY := 0.25

var _made := 0


func _film_busy() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	camera.position = Vector3(1.6, 0.9, 3.0)
	camera.look_at(Vector3(5, -0.6, 0))
	camera.current = true
	await wait(200)
	for i in ROUNDS:
		print("measured: quiet %s" % await _measure(false))
		print("measured: busy %s" % await _measure(true))


func _measure(busy: bool) -> String:
	var clouds: Array[SmokeCloud] = []
	if busy:
		for at: Vector3 in [Vector3(4, -1, -1), Vector3(6, -1, 0), Vector3(3, -1, 1)]:
			var cloud := SmokeCloud.new()
			me.add_child(cloud)
			cloud.pop(at)
			clouds.append(cloud)
	var times: Array[float] = []
	var next := 0.0
	var last := Time.get_ticks_usec()
	for i in FRAMES:
		await process_frame
		var now := Time.get_ticks_usec()
		times.append((now - last) / 1000.0)
		next -= (now - last) / 1000000.0
		last = now
		if busy and next <= 0.0:
			next = EVERY
			_set_off()
	for cloud: Variant in clouds:
		if is_instance_valid(cloud):
			cloud.queue_free()
	await wait(200)
	times.sort()
	return "%.2f ms, worst in a hundred %.2f ms" % [times[FRAMES >> 1], times[FRAMES * 99 / 100]]


func _set_off() -> void:
	_made += 1
	var cell := Vector3(5, 0, _made % 3)
	world.add_piece(cell, PlacementRules.FLOOR, 1)
	me.delete_piece(cell)
	me.impulse_blast(Vector3(4, -1, _made % 2))
	me.play_hit_effects(Vector3(4.6, -0.5, 0.7))
