extends RefCounted

## What the effects add to the loading screen, see WarmUp: every kind of clay bit, a
## trail's, and a broken tile that is really flying. The effects built from these alone
## (hits, blasts, dust, flag moments) need nothing more.

const STILL := 5.0


static func things() -> Array[Callable]:
	var things: Array[Callable] = [_debris, _puffs]
	for kind: ClayBurst.Kind in [ClayBurst.Kind.PUFF, ClayBurst.Kind.CRUMB, ClayBurst.Kind.SLIVER]:
		things.append(_bits.bind(kind))
	return things


# A few bits hanging still for as long as the loading screen looks at them. ClayBurst
# goes into the world by itself, so here it hangs under a holder that starts it.
static func _bits(kind: ClayBurst.Kind) -> Node3D:
	var holder := Node3D.new()
	holder.ready.connect(
		func() -> void:
			var burst := ClayBurst.of(kind)
			for i in 3:
				var at := Vector3.RIGHT * (i - 1) * 0.3
				burst.add(at, Vector3.UP * 0.01, Vector3.ONE * 0.25, STILL, Color.WHITE)
			burst.go(holder, holder.global_position)
	)
	return holder


static func _debris() -> Node3D:
	var debris := TileDebris.make(Transform3D.IDENTITY, BuildFx.CLAY)
	debris.ready.connect(debris.knock.bind(Vector3.ZERO))
	return debris


static func _puffs() -> Node3D:
	return SmokePuffs.new()
