class_name Hud
extends CanvasLayer
## Debug readout, assist slider and control help.

var bike: Bike
var _readout: Label
var _assist: HSlider
var _assist_label: Label
var _manual: CheckButton
var _banner: Label


func _ready() -> void:
	var panel := PanelContainer.new()
	panel.position = Vector2(16, 16)
	add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(330, 0)
	panel.add_child(box)

	_readout = Label.new()
	box.add_child(_readout)

	_assist_label = Label.new()
	box.add_child(_assist_label)
	_assist = HSlider.new()
	_assist.min_value = 0.0
	_assist.max_value = 1.0
	_assist.step = 0.05
	_assist.focus_mode = Control.FOCUS_NONE
	_assist.value_changed.connect(func(v: float) -> void: bike.model.assist = v)
	box.add_child(_assist)

	_manual = CheckButton.new()
	_manual.text = "Manual steering (countersteer)"
	_manual.focus_mode = Control.FOCUS_NONE
	_manual.toggled.connect(func(on: bool) -> void: bike.model.manual_steering = on)
	box.add_child(_manual)

	var help := Label.new()
	help.text = "GAMEPAD   left stick: steer   LT/RT: left/right foot\n" \
		+ "          LB: front brake   RB: rear brake\n" \
		+ "          right stick: shift weight   D-pad L/R: assist -/+\n" \
		+ "          Y: reset   B: sideways bump   X: manual steering\n" \
		+ "KEYBOARD  A/D steer   Z/X: left/right foot\n" \
		+ "          Space: front brake   S: rear brake\n" \
		+ "          Q/E shift left/right   I/K shift fwd/back\n" \
		+ "          [ ] assist   R reset   B bump   M manual steering\n" \
		+ "T: smart trainer on/off (then LT/RT are front/rear brake)"
	help.add_theme_font_size_override("font_size", 13)
	help.modulate = Color(1, 1, 1, 0.8)
	box.add_child(help)

	_banner = Label.new()
	_banner.add_theme_font_size_override("font_size", 40)
	_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_banner.position.y = 120
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	add_child(_banner)


func _process(_dt: float) -> void:
	if bike == null:
		return
	var m := bike.model
	# keep the widgets in step when buttons change the model
	_assist.set_value_no_signal(m.assist)
	_manual.set_pressed_no_signal(m.manual_steering)
	_assist_label.text = "Balance assist: %d%%" % roundi(m.assist * 100.0)
	_readout.text = "Speed    %5.1f m/s  (%4.1f mph)\n" % [m.speed, m.speed * 2.23694] \
		+ _drive_text(m) \
		+ "Cadence  %5.0f rpm\n" % m.cadence_rpm \
		+ "Lean     %+5.1f deg\n" % rad_to_deg(m.lean) \
		+ "Steer    %+5.1f deg\n" % rad_to_deg(m.steer) \
		+ "Lateral  %+5.2f g\n" % (m.lat_accel / BikeModel.G) \
		+ "Weight   x %+4.0f cm   y %+4.0f cm" % [m.shift_x * 100.0, m.shift_y * 100.0] \
		+ ("\nREAR WHEEL LIFTING - front brake limited" if m.rear_lift \
			else "\nREAR WHEEL SKIDDING - rear brake limited" if m.rear_skid else "\n")
	_banner.text = (m.crash_reason + "  -  press Y or R to reset") if m.crashed else ""


## Three lines: drive mode, then what the pedals or the trainer are doing.
func _drive_text(m: BikeModel) -> String:
	if not m.trainer_drive:
		var fault := ""
		if m.pedal_fight > 0.05:
			fault = "         %s FOOT OUT OF SEQUENCE" % ("LEFT" if m.power_foot > 0 else "RIGHT")
		return "Drive    GAMEPAD PEDALS\n" \
			+ "Crank    %5.0f deg  %s foot %s\n" % [rad_to_deg(m.crank_angle), \
				"RIGHT" if m.power_foot > 0 else "LEFT", "driving" if m.driving else "can push"] \
			+ fault + "\n"
	var t := bike.input.trainer
	var status := "waiting for trainer_bridge.py"
	if t.connected:
		status = "connected"
	elif t.bind_failed:
		status = "UDP port %d is in use" % TrainerLink.PORT
	elif t.bridge_seen:
		status = "bridge running, no trainer yet"
	return "Drive    SMART TRAINER\n" \
		+ "Trainer  %s\n" % status \
		+ "Power    %5.0f W\n" % m.in_power_w
