extends Node
## Sound effects (Kenney CC0) plus a procedurally generated warning siren.

const SFX := {
	"chop": ["res://assets/kenney/sounds-impact/Audio/impactWood_medium_00%d.ogg", 0, 4],
	"mine": ["res://assets/kenney/sounds-impact/Audio/impactMining_00%d.ogg", 0, 4],
	"scrap": ["res://assets/kenney/sounds-impact/Audio/impactMetal_light_00%d.ogg", 0, 4],
	"pickup": ["res://assets/kenney/sounds-interface/Audio/pluck_00%d.ogg", 1, 2],
	"deposit": ["res://assets/kenney/sounds-interface/Audio/tick_00%d.ogg", 1, 2],
	"build": ["res://assets/kenney/sounds-interface/Audio/confirmation_00%d.ogg", 1, 4],
	"oxygen": ["res://assets/kenney/sounds-scifi/Audio/forceField_00%d.ogg", 0, 4],
	"splash": ["res://assets/kenney/sounds-scifi/Audio/slime_00%d.ogg", 0, 1],
	"caught": ["res://assets/kenney/sounds-scifi/Audio/lowFrequency_explosion_00%d.ogg", 0, 1],
	"launch": ["res://assets/kenney/sounds-scifi/Audio/thrusterFire_00%d.ogg", 0, 4],
	"error": ["res://assets/kenney/sounds-interface/Audio/error_00%d.ogg", 1, 4],
	"click": ["res://assets/kenney/sounds-interface/Audio/click_00%d.ogg", 1, 4],
	"warn": ["res://assets/kenney/sounds-interface/Audio/glitch_00%d.ogg", 1, 4],
}
const VOICES := 12

var sfx_volume := 0.8
var _players: Array[AudioStreamPlayer] = []
var _next := 0
var _cache := {}
var _siren: AudioStreamPlayer
var _siren_on := false
var _siren_phase := 0.0
var _siren_t := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		add_child(p)
		_players.append(p)
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050.0
	gen.buffer_length = 0.15
	_siren = AudioStreamPlayer.new()
	_siren.stream = gen
	_siren.volume_db = -14.0
	add_child(_siren)


## Play a named effect with a little pitch variation so repeats don't grate.
func play(name: String, volume_db := 0.0, pitch := 1.0) -> void:
	if not SFX.has(name):
		return
	var spec: Array = SFX[name]
	var path: String = spec[0] % randi_range(spec[1], spec[2])
	if not _cache.has(path):
		if not ResourceLoader.exists(path):
			return
		_cache[path] = load(path)
	var p := _players[_next]
	_next = (_next + 1) % VOICES
	p.stream = _cache[path]
	p.volume_db = volume_db + linear_to_db(sfx_volume)
	p.pitch_scale = pitch * randf_range(0.92, 1.08)
	p.play()


func set_siren(on: bool) -> void:
	if on == _siren_on:
		return
	_siren_on = on
	if on:
		_siren.play()
	else:
		_siren.stop()


func _process(delta: float) -> void:
	if not _siren_on or not _siren.playing:
		return
	var pb := _siren.get_stream_playback() as AudioStreamGeneratorPlayback
	if pb == null:
		return
	var rate := 22050.0
	var frames := pb.get_frames_available()
	for i in frames:
		_siren_t += 1.0 / rate
		# Two-tone wail sweeping 520 <-> 780 Hz, pulsing on and off.
		var sweep := 0.5 + 0.5 * sin(_siren_t * TAU * 0.7)
		var freq := lerpf(520.0, 780.0, sweep)
		_siren_phase = fmod(_siren_phase + freq / rate, 1.0)
		var gate := 1.0 if fmod(_siren_t, 1.4) < 1.0 else 0.0
		var s: float = (sin(_siren_phase * TAU) * 0.6 + signf(sin(_siren_phase * TAU)) * 0.15) * gate * 0.5
		pb.push_frame(Vector2(s, s))
