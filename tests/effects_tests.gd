class_name EffectsTests
extends RefCounted

## The effects are looks only: they never collide, and they clean up after themselves.
## Run by tests/test_runner.gd.

const TESTS: Array[String] = [
	"test_burst_plays_and_frees_itself",
	"test_debris_never_collides",
	"test_fewer_bits_on_weak_chips",
	"test_loading_screen_gets_every_effect",
]
const WARM := preload("res://loading/warm/effects.gd")
const LIFE := 0.1
const FRAMES := 30

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


func test_burst_plays_and_frees_itself() -> bool:
	var burst := ClayBurst.of(ClayBurst.Kind.PUFF)
	burst.add(Vector3.ZERO, Vector3.UP, Vector3.ONE * 0.1, LIFE, Color.WHITE)
	burst.go(t.root, Vector3(3, 1, 0))
	t.check_eq(burst.multimesh.instance_count, 1, "one bit was added")
	burst._process(LIFE * 0.5)
	t.check(not burst.is_queued_for_deletion(), "it stays while the bit flies")
	burst._process(LIFE)
	t.check(burst.is_queued_for_deletion(), "and goes when the bit is gone")
	return true


func test_debris_never_collides() -> bool:
	var debris := TileDebris.make(Transform3D.IDENTITY, BuildFx.CLAY)
	t.root.add_child(debris)
	debris.knock(Vector3.RIGHT)
	t.check_eq(debris.find_children("*", "CollisionObject3D", true, false).size(), 0, "nothing to bump into")
	debris.queue_free()
	return true


func test_fewer_bits_on_weak_chips() -> bool:
	var before := Graphics.level
	Graphics.level = Graphics.Level.LOW
	t.check_eq(ClayBurst.share_of(10), 5, "half the bits")
	t.check_eq(ClayBurst.share_of(1), 1, "but never none")
	Graphics.level = before
	return true


func test_loading_screen_gets_every_effect() -> bool:
	for make: Callable in WARM.things():
		var thing := make.call() as Node3D
		t.check(thing != null, "the loading screen can make it")
		t.root.add_child(thing)
		thing.queue_free()
	await t.process_frame
	return true
