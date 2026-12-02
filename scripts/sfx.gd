class_name Sfx
extends Node
## Prosedurale lydeffekter som lages ved oppstart (ingen lydfiler trengs ennå):
## sverd-sus, treff mot tre/dukke, kjøttkutt, avkapping (knas + kutt), fottrinn og vakt-klang.

const RATE := 22050

var _whoosh: AudioStreamWAV
var _hit: AudioStreamWAV
var _flesh: AudioStreamWAV
var _sever: AudioStreamWAV
var _thud: AudioStreamWAV
var _step: AudioStreamWAV
var _guard: AudioStreamWAV
var _players: Array[AudioStreamPlayer] = []
var _next := 0


func _ready() -> void:
	_whoosh = _make_whoosh()
	_hit = _make_hit()
	_flesh = _make_flesh()
	_sever = _make_sever()
	_thud = _make_thud()
	_step = _make_step()
	_guard = _make_guard()
	for i in 10:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)


## Lyden av sverdet som svinges. styrke 0..1.
func whoosh(strength: float) -> void:
	_play(_whoosh, lerpf(-14.0, -4.0, strength), lerpf(0.82, 1.38, strength) * randf_range(0.95, 1.05))


## Lyden av et hugg som treffer tre/dukke. styrke 0..1.
func hit(strength: float) -> void:
	_play(_hit, lerpf(-8.0, 0.0, strength), lerpf(1.15, 0.85, strength) * randf_range(0.95, 1.05))


## Saftig kutt-lyd når sverdet skjærer i et monster. styrke 0..1.
func flesh_hit(strength: float) -> void:
	_play(_flesh, lerpf(-6.0, 1.0, strength), lerpf(1.12, 0.86, strength) * randf_range(0.93, 1.07))


## Tungt knas + kutt når en arm, et bein eller et hode kappes av.
func sever() -> void:
	_play(_sever, 2.0, randf_range(0.92, 1.06))


## Dump lyd når sverdet dunker rolig borti noe eller helten blir truffet.
func thud() -> void:
	_play(_thud, -14.0, randf_range(0.88, 1.12))


## Dempet fottrinn på bakken (høyere og litt raskere når man løper).
func footstep(running: bool) -> void:
	_play(_step, -18.0 if running else -24.0, randf_range(0.88, 1.15) * (1.08 if running else 0.94))


## Diskret stål-lyd når helten løfter/låser sverdet inn i aktiv angrepsvakt.
func guard_ready() -> void:
	_play(_guard, -22.0, randf_range(0.95, 1.08))


## Lett fraspark-lyd ved hopp.
func jump() -> void:
	_play(_whoosh, -18.0, randf_range(1.25, 1.45))


## Tungt, mykt nedslag når helten lander etter hopp. impact 0..1.
func land(impact: float) -> void:
	_play(_step, lerpf(-16.0, -7.0, impact), lerpf(0.82, 0.66, impact))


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
		var x := rng.randf_range(-1.0, 1.0)
		low += cutoff * band
		var high := x - low - 0.6 * band
		band += cutoff * high
		out[i] = band * env * 0.72
	return _wav(out)


func _make_hit() -> AudioStreamWAV:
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


func _make_flesh() -> AudioStreamWAV:
	# Skarp skjære-lyd + mykt, dypt støt.
	var n := int(RATE * 0.24)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	var low := 0.0
	var band := 0.0
	for i in n:
		var t := float(i) / float(RATE)
		var x := rng.randf_range(-1.0, 1.0)
		var cut := lerpf(0.55, 0.14, minf(t / 0.12, 1.0))
		low += cut * band
		var high := x - low - 0.45 * band
		band += cut * high
		var slice := band * exp(-t * 26.0) * 0.95
		var thump := sin(TAU * (125.0 - 380.0 * t) * t) * exp(-t * 24.0) * 0.75
		out[i] = clampf(slice + thump, -1.0, 1.0)
	return _wav(out)


func _make_sever() -> AudioStreamWAV:
	# Dobbelt-smell: bein-knas + tungt vått kutt + svak stålklang.
	var n := int(RATE * 0.34)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var lp := 0.0
	for i in n:
		var t := float(i) / float(RATE)
		var x := rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, x, 0.48)
		var crunch1 := lp * exp(-t * 32.0) * 0.85
		var crunch2 := (lp * exp(-maxf(t - 0.035, 0.0) * 28.0) * 0.7) if t > 0.035 else 0.0
		var sub := sin(TAU * (98.0 - 220.0 * t) * t) * exp(-t * 14.0) * 0.85
		var steel := sin(TAU * 1850.0 * t) * exp(-t * 22.0) * 0.14
		out[i] = clampf(crunch1 + crunch2 + sub + steel, -1.0, 1.0)
	return _wav(out)


func _make_thud() -> AudioStreamWAV:
	var n := int(RATE * 0.12)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / float(RATE)
		out[i] = sin(TAU * 110.0 * t) * exp(-t * 40.0) * 0.8
	return _wav(out)


func _make_step() -> AudioStreamWAV:
	var n := int(RATE * 0.09)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var lp := 0.0
	for i in n:
		var t := float(i) / float(RATE)
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.18)
		var env := sin(minf(t / 0.015, 1.0) * PI * 0.5) * exp(-t * 38.0)
		out[i] = (lp * 0.85 + sin(TAU * 75.0 * t) * 0.35) * env
	return _wav(out)


func _make_guard() -> AudioStreamWAV:
	var n := int(RATE * 0.16)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 53
	var hp := 0.0
	var prev := 0.0
	for i in n:
		var t := float(i) / float(RATE)
		var x := rng.randf_range(-1.0, 1.0)
		hp = 0.75 * (hp + x - prev)
		prev = x
		var env := sin(minf(t / 0.03, 1.0) * PI * 0.5) * exp(-t * 24.0)
		var shimmer := (sin(TAU * 3200.0 * t) * 0.25 + sin(TAU * 4650.0 * t) * 0.15) * env
		out[i] = clampf(hp * env * 0.45 + shimmer, -1.0, 1.0)
	return _wav(out)
