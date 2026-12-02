class_name Sfx
extends Node
## Enkle lydeffekter som lages med kode når spillet starter (ingen lydfiler
## trengs ennå). Kan byttes ut med ekte lydfiler senere.

const RATE := 22050

var _whoosh: AudioStreamWAV
var _hit: AudioStreamWAV
var _thud: AudioStreamWAV
var _players: Array[AudioStreamPlayer] = []
var _next := 0


func _ready() -> void:
	_whoosh = _make_whoosh()
	_hit = _make_hit()
	_thud = _make_thud()
	for i in 6:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)


## Lyden av sverdet som svinges. styrke 0..1.
func whoosh(strength: float) -> void:
	_play(_whoosh, lerpf(-14.0, -4.0, strength), lerpf(0.8, 1.35, strength))


## Lyden av et hugg som treffer. styrke 0..1.
func hit(strength: float) -> void:
	_play(_hit, lerpf(-8.0, 0.0, strength), lerpf(1.15, 0.85, strength) * randf_range(0.95, 1.05))


## Dump lyd når sverdet dunker rolig borti noe.
func thud() -> void:
	_play(_thud, -16.0, randf_range(0.9, 1.1))


func _play(stream: AudioStream, volume_db: float, pitch: float) -> void:
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = pitch
	p.play()


func _wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = bytes
	return wav


func _make_whoosh() -> AudioStreamWAV:
	# Sus: støy gjennom et filter som sveiper opp og ned i tone.
	var n := int(RATE * 0.28)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var low := 0.0
	var band := 0.0
	for i in n:
		var t := float(i) / float(n)
		var env := sin(t * PI)
		env *= env
		var cutoff := lerpf(0.08, 0.5, sin(t * PI))
		# Enkelt tilstandsfilter (båndpass).
		var x := rng.randf_range(-1.0, 1.0)
		low += cutoff * band
		var high := x - low - 0.6 * band
		band += cutoff * high
		out[i] = band * env * 0.7
	return _wav(out)


func _make_hit() -> AudioStreamWAV:
	# Treff: kort smell av støy + dyp tone som dør raskt ut.
	var n := int(RATE * 0.22)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var lp := 0.0
	for i in n:
		var t := float(i) / float(RATE)
		var noise := rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.35)
		var crack := lp * exp(-t * 45.0)
		var body := sin(TAU * (150.0 - 500.0 * t) * t) * exp(-t * 22.0)
		var ring := sin(TAU * 2300.0 * t) * exp(-t * 30.0) * 0.12
		out[i] = crack * 0.8 + body * 0.7 + ring
	return _wav(out)


func _make_thud() -> AudioStreamWAV:
	var n := int(RATE * 0.12)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / float(RATE)
		out[i] = sin(TAU * 110.0 * t) * exp(-t * 40.0) * 0.8
	return _wav(out)
