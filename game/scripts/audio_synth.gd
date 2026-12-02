class_name ShowcaseAudio
extends Node
## Процедурный 16-битный PCM-синтезатор для шоукейса «Ниже звона»:
## шаги по камню, бронзовый камертон, удары малого и Восьмого колокола, звон железа и ворота.

const SAMPLE_RATE := 22050

var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _next_player: int = 0


func _ready() -> void:
	for i in 8:
		var p := AudioStreamPlayer.new()
		p.name = "Sfx%d" % i
		p.volume_db = -8.0
		add_child(p)
		_players.append(p)
	_build_all_sounds()


func play(sfx_name: String, pitch_jitter: float = 0.06, vol_db: float = -7.0) -> void:
	if not _streams.has(sfx_name) or _players.is_empty():
		return
	var p: AudioStreamPlayer = _players[_next_player]
	_next_player = (_next_player + 1) % _players.size()
	p.stream = _streams[sfx_name] as AudioStreamWAV
	p.volume_db = vol_db
	p.pitch_scale = randf_range(1.0 - pitch_jitter, 1.0 + pitch_jitter)
	p.play()


func _build_all_sounds() -> void:
	_streams["step"] = _make_noise_tap(0.055, 420.0, 0.35)
	_streams["land"] = _make_noise_tap(0.095, 220.0, 0.55)
	_streams["dash"] = _make_whoosh(0.14, 520.0, 190.0, 0.42)
	_streams["fork_swing"] = _make_whoosh(0.16, 760.0, 290.0, 0.46)
	_streams["hit_clang"] = _make_bell_chord([440.0, 659.2, 1180.0], 0.32, 0.65)
	_streams["pier_bell"] = _make_bell_chord([293.66, 587.33, 880.0, 1318.5], 1.45, 0.72)
	_streams["great_bell"] = _make_bell_chord([146.83, 220.0, 293.66, 440.0, 739.99], 2.2, 0.85)
	_streams["gate_open"] = _make_noise_tap(0.55, 135.0, 0.50)
	_streams["watchman_swing"] = _make_whoosh(0.24, 240.0, 110.0, 0.58)
	_streams["hurt"] = _make_bell_chord([185.0, 233.0], 0.25, 0.60)


func _make_pcm(samples: PackedFloat32Array) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		var v: int = clampi(int(roundf(samples[i] * 32767.0)), -32768, 32767)
		bytes[i * 2] = v & 0xFF
		bytes[i * 2 + 1] = (v >> 8) & 0xFF
	wav.data = bytes
	return wav


func _make_bell_chord(freqs: Array, dur: float, gain: float) -> AudioStreamWAV:
	var n: int = int(float(SAMPLE_RATE) * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	for i in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		var env: float = exp(-t * (2.6 / maxf(0.25, dur)))
		var atk: float = minf(1.0, t / 0.008)
		var sum: float = 0.0
		for k in freqs.size():
			var f: float = float(freqs[k])
			var w: float = 1.0 / (1.0 + float(k) * 0.55)
			sum += sin(TAU * f * t) * w * exp(-t * float(k) * 0.9)
		buf[i] = clampf(sum * 0.36 * env * atk * gain, -0.95, 0.95)
	return _make_pcm(buf)


func _make_noise_tap(dur: float, tone_hz: float, gain: float) -> AudioStreamWAV:
	var n: int = int(float(SAMPLE_RATE) * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(tone_hz * 17.0)
	var lp: float = 0.0
	for i in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		var env: float = exp(-t * (7.5 / maxf(0.05, dur)))
		var raw: float = rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, raw, 0.25)
		var thud: float = sin(TAU * tone_hz * t * exp(-t * 8.0)) * 0.55
		buf[i] = clampf((lp * 0.6 + thud) * env * gain, -0.95, 0.95)
	return _make_pcm(buf)


func _make_whoosh(dur: float, f_start: float, f_end: float, gain: float) -> AudioStreamWAV:
	var n: int = int(float(SAMPLE_RATE) * dur)
	var buf := PackedFloat32Array()
	buf.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(f_start * 13.0)
	var lp: float = 0.0
	for i in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = t / maxf(0.01, dur)
		var env: float = sin(u * PI)
		var freq: float = lerpf(f_start, f_end, u)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.18)
		var tone: float = sin(TAU * freq * t) * 0.32
		buf[i] = clampf((lp * 0.72 + tone) * env * gain, -0.95, 0.95)
	return _make_pcm(buf)
