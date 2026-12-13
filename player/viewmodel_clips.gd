class_name ViewmodelClips
extends RefCounted

## Builds the hand's heavy swing at run time from the KayKit diagonal slice:
## the slice's slow wind-up is cut off, so the bat is already coming through
## when the click lands (the hit is applied on the click itself). The hand's
## AnimationLibrary and state machine are resources shared by every player
## instance, so this runs once. Owning peer only; never sends RPCs.

const LIBRARY := "RightArm"
const SOURCE_CLIP := "Melee_1H_Attack_Slice_Diagonal"
const SWING_CLIP := "HeavySwing"
## Seconds of the source clip dropped from the front: its wind-up ends here
## (the arm turns fastest from 0.35 s to 0.5 s).
const WINDUP_CUT := 0.3
## Blend from idle into the swing: short, so the first frame is already the strike.
const INTO_SWING_BLEND := 0.04
## Blend from the swing's last frame back to idle.
const OUT_OF_SWING_BLEND := 0.1
## Real seconds the trimmed swing plays over: with the blend back to idle it
## ends exactly when the heavy cooldown does, so the hand is home just as the
## next swing is allowed.
const SWING_TIME := AttackRules.HEAVY_COOLDOWN - OUT_OF_SWING_BLEND


static func setup(anim_player: AnimationPlayer, machine: AnimationNodeStateMachine) -> void:
	var library := anim_player.get_animation_library(LIBRARY)
	if library.has_animation(SWING_CLIP):
		return
	library.add_animation(SWING_CLIP, trimmed(library.get_animation(SOURCE_CLIP), WINDUP_CUT))
	var swing := machine.get_node(AttackRules.SWING_ANIM) as AnimationNodeAnimation
	swing.animation = StringName("%s/%s" % [LIBRARY, SWING_CLIP])
	swing.use_custom_timeline = true
	swing.timeline_length = SWING_TIME
	swing.stretch_time_scale = true
	swing.start_offset = 0.0
	for i in machine.get_transition_count():
		if machine.get_transition_to(i) == StringName(AttackRules.SWING_ANIM):
			machine.get_transition(i).xfade_time = INTO_SWING_BLEND
		elif machine.get_transition_from(i) == StringName(AttackRules.SWING_ANIM):
			machine.get_transition(i).xfade_time = OUT_OF_SWING_BLEND


## A copy of `source` starting `cut` seconds in: each track gets the pose at
## the cut as its first key, then its later keys moved earlier by `cut`.
static func trimmed(source: Animation, cut: float) -> Animation:
	var clip := Animation.new()
	clip.length = source.length - cut
	for track in source.get_track_count():
		var type := source.track_get_type(track)
		var copy := clip.add_track(type)
		clip.track_set_path(copy, source.track_get_path(track))
		clip.track_set_interpolation_type(copy, source.track_get_interpolation_type(track))
		clip.track_insert_key(copy, 0.0, _value_at(source, track, type, cut))
		for key in source.track_get_key_count(track):
			var time := source.track_get_key_time(track, key)
			if time > cut:
				clip.track_insert_key(copy, time - cut, source.track_get_key_value(track, key))
	return clip


static func _value_at(source: Animation, track: int, type: Animation.TrackType, time: float) -> Variant:
	match type:
		Animation.TYPE_ROTATION_3D:
			return source.rotation_track_interpolate(track, time)
		Animation.TYPE_POSITION_3D:
			return source.position_track_interpolate(track, time)
		Animation.TYPE_SCALE_3D:
			return source.scale_track_interpolate(track, time)
		_:
			return source.value_track_interpolate(track, time)
