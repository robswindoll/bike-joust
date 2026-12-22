class_name TrainerLink
extends RefCounted
## Receives smart-trainer data from tools/trainer_bridge.py, which sends JSON
## datagrams to UDP 127.0.0.1:47800:
##   {"power_w": 212, "cadence_rpm": 87.4, "connected": true}
## Call open() to start listening, poll() every tick, close() when done.

const PORT := 47800
const STALE_AFTER := 1.5   # s; data older than this counts as a lost connection

var power_w := 0.0         # W, 0 when not connected
var cadence_rpm := 0.0     # crank rpm, 0 when not connected
var connected := false     # the bridge reports a trainer and its data is fresh
var bridge_seen := false   # the bridge is sending, with or without a trainer
var listening := false     # the UDP port is open
var bind_failed := false   # the port could not be opened (already in use)

var _udp: PacketPeerUDP
var _last_packet_msec := 0
var _got_packet := false
var _bridge_connected := false


## Starts listening. Returns false if the port is taken, e.g. by a second copy
## of the game.
func open() -> bool:
	if listening:
		return true
	_udp = PacketPeerUDP.new()
	listening = _udp.bind(PORT, "127.0.0.1") == OK
	bind_failed = not listening
	if not listening:
		_udp = null
	return listening


func close() -> void:
	if _udp != null:
		_udp.close()
	_udp = null
	listening = false
	bind_failed = false
	_got_packet = false
	_lose()
	bridge_seen = false


## Reads every datagram that has arrived and applies the staleness rule.
func poll() -> void:
	if not listening:
		return
	var json := JSON.new()
	while _udp.get_available_packet_count() > 0:
		var text := _udp.get_packet().get_string_from_utf8()
		if json.parse(text) != OK or typeof(json.data) != TYPE_DICTIONARY:
			continue
		var msg: Dictionary = json.data
		_got_packet = true
		_last_packet_msec = Time.get_ticks_msec()
		_bridge_connected = msg.get("connected", false) == true
		power_w = _number(msg.get("power_w"))
		cadence_rpm = _number(msg.get("cadence_rpm"))

	var age := (Time.get_ticks_msec() - _last_packet_msec) / 1000.0
	bridge_seen = _got_packet and age <= STALE_AFTER
	connected = bridge_seen and _bridge_connected
	if not connected:
		_lose()


func _lose() -> void:
	power_w = 0.0
	cadence_rpm = 0.0
	connected = false


func _number(v: Variant) -> float:
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return maxf(float(v), 0.0)
	return 0.0
