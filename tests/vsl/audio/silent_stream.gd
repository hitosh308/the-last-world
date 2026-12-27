extends RefCounted


static func wav(frames := 48_000, stereo := false) -> AudioStreamWAV:
	var stream := AudioStreamWAV.new()
	stream.mix_rate = 48_000
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.stereo = stereo
	var data := PackedByteArray()
	data.resize(frames * (4 if stereo else 2))
	stream.data = data
	return stream
