extends RefCounted
## Resolves VSL asset IDs and applies the loop metadata to a private stream resource.

const SAMPLE_RATE := 48_000


class Entry:
	var source: AudioStream
	var path: String
	var begin_frame: int
	var end_frame: int

	func _init(audio: AudioStream, resource_path: String, begin: int, end: int) -> void:
		source = audio
		path = resource_path
		begin_frame = begin
		end_frame = end


var _entries: Dictionary[StringName, Entry] = {}


func register_path(id: StringName, path: String, begin_frame := -1, end_frame := -1) -> bool:
	if not path.begins_with("res://") or path.get_extension().to_lower() not in ["ogg", "wav"]:
		return false
	return _register(id, Entry.new(null, path, begin_frame, end_frame))


func register_stream(
	id: StringName, source: AudioStream, begin_frame := -1, end_frame := -1
) -> bool:
	if source == null:
		return false
	return _register(id, Entry.new(source, "", begin_frame, end_frame))


func _register(id: StringName, entry: Entry) -> bool:
	if id.is_empty() or _entries.has(id):
		return false
	var whole_stream := entry.begin_frame == -1 and entry.end_frame == -1
	if not whole_stream and (entry.begin_frame < 0 or entry.end_frame <= entry.begin_frame):
		return false
	_entries[id] = entry
	return true


## A missing or unsupported asset returns null. Imported loop settings are ignored.
func resolve(id: StringName, looping: bool) -> AudioStream:
	var entry := _entries.get(id) as Entry
	if entry == null:
		return null
	var source := entry.source
	if source == null and ResourceLoader.exists(entry.path, "AudioStream"):
		source = ResourceLoader.load(entry.path, "AudioStream") as AudioStream

	var frame_count: int
	if source is AudioStreamWAV:
		var wav := source as AudioStreamWAV
		if wav.mix_rate != SAMPLE_RATE or wav.format not in [
			AudioStreamWAV.FORMAT_8_BITS, AudioStreamWAV.FORMAT_16_BITS
		]:
			return null
		var bytes_per_frame := 2 if wav.format == AudioStreamWAV.FORMAT_16_BITS else 1
		if wav.stereo:
			bytes_per_frame *= 2
		var byte_count := wav.data.size()
		if byte_count % bytes_per_frame != 0:
			return null
		@warning_ignore("integer_division")
		frame_count = byte_count / bytes_per_frame
	elif source is AudioStreamOggVorbis:
		var packets := (source as AudioStreamOggVorbis).packet_sequence
		if packets == null or packets.sampling_rate != SAMPLE_RATE:
			return null
		var granules := packets.granule_positions
		if granules.is_empty():
			return null
		frame_count = granules[-1]
	if frame_count <= 0:
		return null

	var begin := maxi(0, entry.begin_frame)
	var end := frame_count if entry.end_frame == -1 else entry.end_frame
	if looping and end > frame_count:
		return null

	if source is AudioStreamWAV:
		var wav := source.duplicate() as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD if looping else AudioStreamWAV.LOOP_DISABLED
		if looping:
			wav.loop_begin = begin
			wav.loop_end = end
		return wav

	# Godot's Vorbis stream loops at EOF. Beat-based looping mixes samples after
	# the boundary into the next iteration, so exact loops require a trimmed Ogg.
	if looping and end != frame_count:
		return null
	var ogg := source.duplicate() as AudioStreamOggVorbis
	ogg.beat_count = 0
	ogg.loop = looping
	if looping:
		ogg.loop_offset = float(begin) / SAMPLE_RATE
		# Vorbis seek truncates seconds * rate to a frame. Correct downward rounding.
		if ogg.loop_offset * SAMPLE_RATE < begin:
			ogg.loop_offset += 0.000001 / SAMPLE_RATE
	return ogg
