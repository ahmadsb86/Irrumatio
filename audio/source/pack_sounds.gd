class_name PackSounds
extends SceneTree

## Turns the rendered WAV files into the game's sounds (audio/sounds/*.res), a fifth of
## the size. Files are only read here, so the WAVs stay out of the repository.
##   Summer.exe --headless --path . --script res://audio/source/pack_sounds.gd -- FOLDER [FOLDER...]
## See audio/README.md.

const OUT := "res://audio/sounds/"
## The sounds that go round without end.
const LOOPS: Array[String] = ["bat_whirl_1", "fall_wind_1", "ambience_wind"]
const QOA := 2


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var packed := 0
	for folder in OS.get_cmdline_user_args():
		for file in DirAccess.get_files_at(folder):
			var title := file.get_basename()
			if file.get_extension() != "wav" or title == "mix_preview":
				continue
			var stream := AudioStreamWAV.load_from_file(folder.path_join(file), {"compress/mode": QOA})
			if title in LOOPS or title in SoundBank.STEMS:
				stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
				stream.loop_begin = 0
				stream.loop_end = roundi(stream.get_length() * stream.mix_rate)
			ResourceSaver.save(stream, OUT + title + ".res")
			packed += 1
	print("packed %d sounds" % packed)
	quit()
