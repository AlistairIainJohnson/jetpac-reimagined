extends Node2D
## Main entry point for Jetpac Reimagined: wires 50 Hz simulation, HD 2D views,
## synthwave audio, classic arcade HUD, and Classic / Refuelled mode menus.

var _session: GameSession
var _view: PlayfieldView
var _audio: JetpacAudioManager
var _crt_rect: ColorRect

# Settings / Options
var _player_mode: int = 0 # 0 = 1P, 1 = 2P Alternating, 2 = 2P Co-Op
var _enhanced_mode: bool = true
var _start_tier: int = 0
var _fair_2p: bool = false
var _infinite_lives: bool = false
var _crt_enabled: bool = false
var _mouse_aim: bool = false
var _mutator: int = 0
var _paused: bool = false
var _test_level: int = 0

# UI Nodes
var _ui_layer: CanvasLayer
var _hud_1up: Label
var _hud_hi: Label
var _hud_2up: Label
var _hud_status: Label
var _title_panel: PanelContainer
var _pause_panel: PanelContainer
var _credits_panel: PanelContainer
var _gameover_label: Label

var _mode_btn: Button
var _rules_btn: Button
var _tier_btn: Button
var _crt_btn: Button
var _hum_btn: Button
var _fair_btn: Button
var _inf_btn: Button
var _aim_btn: Button
var _mut_btn: Button
var _test_lvl_lbl: Label


func _ready() -> void:
	_session = GameSession.new()
	add_child(_session)

	_view = PlayfieldView.new()
	add_child(_view)
	_view.bind_session(_session)

	_audio = JetpacAudioManager.new()
	add_child(_audio)
	_audio.bind_session(_session)

	_build_ui()
	_connect_session_signals()

	# Support automated visual capture & developer launch hooks
	if OS.get_environment("JETPAC_INF_LIVES") == "1":
		_infinite_lives = true
	if OS.get_environment("JETPAC_AUTOSTART") == "1":
		var lvl := int(OS.get_environment("JETPAC_LEVEL")) if OS.has_environment("JETPAC_LEVEL") else 0
		var enh := OS.get_environment("JETPAC_ENHANCED") == "1"
		_start_game(false, lvl / 4, enh)
		if lvl > 0:
			_session.levels[0] = lvl
			_session.rocket.setup_level(lvl, _session.rng)
			_session.aliens.reset()
			for _i in range(25):
				_session.step_tick(false, false, false, false)


func _build_ui() -> void:
	_ui_layer = CanvasLayer.new()
	_ui_layer.layer = 10
	add_child(_ui_layer)

	# Optional subtle CRT overlay
	_crt_rect = ColorRect.new()
	_crt_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_crt_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crt_rect.visible = _crt_enabled
	var crt_mat := ShaderMaterial.new()
	crt_mat.shader = load("res://core/shaders/crt_subtle.gdshader")
	crt_mat.set_shader_parameter("enabled", _crt_enabled)
	_crt_rect.material = crt_mat
	_ui_layer.add_child(_crt_rect)

	# Classic Top Arcade HUD Bar
	var hud_bar := HBoxContainer.new()
	hud_bar.position = Vector2(208, 10)
	hud_bar.size = Vector2(864, 42)
	hud_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	hud_bar.add_theme_constant_override("separation", 48)
	_ui_layer.add_child(hud_bar)

	_hud_1up = _make_hud_label("1UP  000000", Color(0.35, 1.0, 1.0))
	_hud_hi = _make_hud_label("HI  000000", Color(1.0, 0.9, 0.35))
	_hud_2up = _make_hud_label("2UP  000000", Color(1.0, 0.45, 1.0))
	_hud_status = _make_hud_label("U1  LVL 1  |  LIVES 4  |  FUEL 0/6", Color(0.85, 0.95, 1.0))
	hud_bar.add_child(_hud_1up)
	hud_bar.add_child(_hud_hi)
	hud_bar.add_child(_hud_2up)
	hud_bar.add_child(_hud_status)

	# Title Screen Panel
	_title_panel = _make_modal_panel(Vector2(520, 440))
	_ui_layer.add_child(_title_panel)
	var tvbox := VBoxContainer.new()
	tvbox.add_theme_constant_override("separation", 12)
	_title_panel.add_child(tvbox)

	var title_lbl := Label.new()
	title_lbl.text = "JETPAC REIMAGINED"
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 32)
	title_lbl.add_theme_color_override("font_color", Color(0.35, 0.95, 1.0))
	tvbox.add_child(title_lbl)

	var sub_lbl := Label.new()
	sub_lbl.text = "Personal Homage to Ultimate Play the Game (1983)"
	sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_lbl.add_theme_font_size_override("font_size", 14)
	sub_lbl.add_theme_color_override("font_color", Color(0.8, 0.85, 0.95))
	tvbox.add_child(sub_lbl)

	var start_btn := Button.new()
	start_btn.text = "START MISSION  (ENTER)"
	start_btn.pressed.connect(func() -> void: _start_game(_player_mode > 0, _start_tier, _enhanced_mode, _player_mode == 2))
	tvbox.add_child(start_btn)

	_mode_btn = Button.new()
	_mode_btn.pressed.connect(_toggle_players)
	tvbox.add_child(_mode_btn)

	_rules_btn = Button.new()
	_rules_btn.pressed.connect(_toggle_rules)
	tvbox.add_child(_rules_btn)

	_tier_btn = Button.new()
	_tier_btn.pressed.connect(_cycle_tier)
	tvbox.add_child(_tier_btn)

	var opt_btn := Button.new()
	opt_btn.text = "SETTINGS & AUDIO"
	opt_btn.pressed.connect(func() -> void: _pause_panel.visible = true)
	tvbox.add_child(opt_btn)

	var cred_btn := Button.new()
	cred_btn.text = "ATTRIBUTIONS & IP CREDITS"
	cred_btn.pressed.connect(func() -> void: _credits_panel.visible = true)
	tvbox.add_child(cred_btn)

	var ctrl_lbl := Label.new()
	ctrl_lbl.text = "P1: WASD+Space (or Arrows in 1P) | P2 Co-Op: Arrows+Enter | EMP: E | Mute: M"
	ctrl_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ctrl_lbl.add_theme_font_size_override("font_size", 12)
	tvbox.add_child(ctrl_lbl)

	# Settings / Pause Panel
	_pause_panel = _make_modal_panel(Vector2(520, 480))
	_pause_panel.visible = false
	_ui_layer.add_child(_pause_panel)
	var pvbox := VBoxContainer.new()
	pvbox.add_theme_constant_override("separation", 10)
	_pause_panel.add_child(pvbox)

	var plbl := Label.new()
	plbl.text = "SETTINGS / PAUSED"
	plbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	plbl.add_theme_font_size_override("font_size", 22)
	pvbox.add_child(plbl)

	_crt_btn = Button.new()
	_crt_btn.pressed.connect(_toggle_crt)
	pvbox.add_child(_crt_btn)

	_hum_btn = Button.new()
	_hum_btn.pressed.connect(_toggle_hum)
	pvbox.add_child(_hum_btn)

	_fair_btn = Button.new()
	_fair_btn.pressed.connect(_toggle_fair_2p)
	pvbox.add_child(_fair_btn)

	_inf_btn = Button.new()
	_inf_btn.pressed.connect(_toggle_infinite_lives)
	pvbox.add_child(_inf_btn)

	_aim_btn = Button.new()
	_aim_btn.pressed.connect(_toggle_mouse_aim)
	pvbox.add_child(_aim_btn)

	_mut_btn = Button.new()
	_mut_btn.pressed.connect(_cycle_mutator)
	pvbox.add_child(_mut_btn)

	# Test Level Selector (Levels 1..16)
	var warp_row := HBoxContainer.new()
	warp_row.add_theme_constant_override("separation", 8)
	pvbox.add_child(warp_row)

	var prev_lvl_btn := Button.new()
	prev_lvl_btn.text = " < "
	prev_lvl_btn.pressed.connect(func() -> void: _step_test_level(-1))
	warp_row.add_child(prev_lvl_btn)

	_test_lvl_lbl = Label.new()
	_test_lvl_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_test_lvl_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_test_lvl_lbl.add_theme_font_size_override("font_size", 14)
	warp_row.add_child(_test_lvl_lbl)

	var next_lvl_btn := Button.new()
	next_lvl_btn.text = " > "
	next_lvl_btn.pressed.connect(func() -> void: _step_test_level(1))
	warp_row.add_child(next_lvl_btn)

	var warp_btn := Button.new()
	warp_btn.text = "WARP"
	warp_btn.pressed.connect(_warp_to_test_level)
	warp_row.add_child(warp_btn)

	var resume_btn := Button.new()
	resume_btn.text = "RESUME / CLOSE"
	resume_btn.pressed.connect(func() -> void:
		_paused = false
		_pause_panel.visible = false
	)
	pvbox.add_child(resume_btn)

	var quit_btn := Button.new()
	quit_btn.text = "RETURN TO TITLE"
	quit_btn.pressed.connect(_return_to_title)
	pvbox.add_child(quit_btn)

	# Attributions Modal
	_credits_panel = _make_modal_panel(Vector2(640, 420))
	_credits_panel.visible = false
	_ui_layer.add_child(_credits_panel)
	var cvbox := VBoxContainer.new()
	_credits_panel.add_child(cvbox)
	var ctext := RichTextLabel.new()
	ctext.custom_minimum_size = Vector2(600, 340)
	ctext.text = (
		"JETPAC REIMAGINED — Personal Non-Commercial Homage\n\n"
		+ "• Original Game (1983): Tim & Chris Stamper / Ultimate Play the Game (Rights: Microsoft / Rare Ltd)\n"
		+ "• Z80 Disassembly: Michael R. Cook (mrcook/jetpac-disassembly)\n"
		+ "• SMS Parity & SFX Tables: Haroldo O. Pinheiro (haroldo-ok/jetpac-sms)\n"
		+ "• Color Inspiration: Spec256-Games (mvvproject)\n"
		+ "• Engine & Tests: Godot 4.7.2 (MIT) & GUT v9.6.1 (MIT)"
	)
	cvbox.add_child(ctext)
	var cclose := Button.new()
	cclose.text = "CLOSE"
	cclose.pressed.connect(func() -> void: _credits_panel.visible = false)
	cvbox.add_child(cclose)

	# Game Over Banner
	_gameover_label = Label.new()
	_gameover_label.text = "GAME OVER — PRESS ENTER"
	_gameover_label.visible = false
	_gameover_label.position = Vector2(440, 330)
	_gameover_label.add_theme_font_size_override("font_size", 28)
	_gameover_label.add_theme_color_override("font_color", Color(1.0, 0.35, 0.45))
	_ui_layer.add_child(_gameover_label)

	_refresh_option_labels()


func _make_hud_label(txt: String, col: Color) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", col)
	return l


func _make_modal_panel(sz: Vector2) -> PanelContainer:
	var p := PanelContainer.new()
	p.size = sz
	p.position = (Vector2(1280, 720) - sz) * 0.5
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.07, 0.14, 0.92)
	sb.border_color = Color(0.3, 0.75, 1.0, 0.8)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(20)
	p.add_theme_stylebox_override("panel", sb)
	return p


func _connect_session_signals() -> void:
	_session.score_changed.connect(func(p1: int, p2: int, hi: int) -> void:
		_hud_1up.text = "1UP  %06d" % p1
		_hud_hi.text = "HI  %06d" % hi
		_hud_2up.text = "2UP  %06d" % p2
	)
	_session.lives_changed.connect(func(_p1: int, _p2: int) -> void: _update_status_hud())
	_session.fuel_attached.connect(func(_f: int) -> void: _update_status_hud())
	_session.rocket_launched.connect(func(_l: int) -> void: _update_status_hud())
	_session.turn_switched.connect(func(_p: int) -> void: _update_status_hud())
	_session.combo_changed.connect(func(_m: int) -> void: _update_status_hud())
	_session.bonus_life_awarded.connect(func(_p: int) -> void: _update_status_hud())
	_session.boss_rush_completed.connect(func(secs: float) -> void:
		_gameover_label.text = "BOSS RUSH CLEAR! %.1fs — ENTER" % secs
		_gameover_label.add_theme_color_override("font_color", Color(0.35, 1.0, 0.55))
		_gameover_label.visible = true
	)
	_session.game_over_reached.connect(func(_p: int) -> void:
		_gameover_label.text = "GAME OVER — PRESS ENTER"
		_gameover_label.add_theme_color_override("font_color", Color(1.0, 0.35, 0.45))
		_gameover_label.visible = true
	)


func _update_status_hud() -> void:
	var ap := _session.active_player
	var lvl := _session.levels[ap] + 1
	var tier := _session.rocket.tier + 1
	var fuel := _session.rocket.fuel_pods
	var lives_str := "P1:%d P2:%d" % [_session.lives[0], _session.lives[1]] if _session.coop_2p else "LIVES %d" % _session.lives[ap]
	var extra := " | EMP:%d" % _session.pocket_emp[ap] if _enhanced_mode else ""
	if _enhanced_mode and _session.combo_mult > 1:
		extra += " | %dx" % _session.combo_mult
	if _enhanced_mode and (_session.levels[ap] & 3) == 3:
		extra += " | STORM!"
	if _mutator == GameSession.Mutator.TIME_ATTACK or _mutator == GameSession.Mutator.BOSS_RUSH:
		extra += " | %.1fs" % (_session.time_attack_ticks / 50.0)
	_hud_status.text = "U%d  LVL %d  |  %s  |  FUEL %d/6%s" % [tier, lvl, lives_str, fuel, extra]


func _start_game(two_p: bool, tier: int, enhanced: bool, coop: bool = false) -> void:
	_title_panel.visible = false
	_pause_panel.visible = false
	_gameover_label.visible = false
	_paused = false
	_audio.play_sfx("sfx_start")
	_session.start_new_game(two_p, _fair_2p, tier, enhanced, coop, _infinite_lives, _mutator)
	_audio.start_music(tier)
	_audio.update_stem_layers(_session.rocket.modules_attached >= 3, _session.rocket.fuel_pods)
	_update_status_hud()


func _return_to_title() -> void:
	_session.playing = false
	_paused = false
	_pause_panel.visible = false
	_gameover_label.visible = false
	_title_panel.visible = true


func _toggle_players() -> void:
	_player_mode = (_player_mode + 1) % 3
	_refresh_option_labels()


func _toggle_rules() -> void:
	_enhanced_mode = not _enhanced_mode
	_refresh_option_labels()


func _cycle_tier() -> void:
	_start_tier = (_start_tier + 1) & 3
	_refresh_option_labels()


func _toggle_crt() -> void:
	_crt_enabled = not _crt_enabled
	_crt_rect.visible = _crt_enabled
	var mat := _crt_rect.material as ShaderMaterial
	if mat != null:
		mat.set_shader_parameter("enabled", _crt_enabled)
	_refresh_option_labels()


func _toggle_hum() -> void:
	_audio.jetpack_hum_enabled = not _audio.jetpack_hum_enabled
	_refresh_option_labels()


func _toggle_fair_2p() -> void:
	_fair_2p = not _fair_2p
	_refresh_option_labels()


func _toggle_infinite_lives() -> void:
	_infinite_lives = not _infinite_lives
	_session.infinite_lives = _infinite_lives
	_refresh_option_labels()


func _toggle_mouse_aim() -> void:
	_mouse_aim = not _mouse_aim
	_refresh_option_labels()


func _cycle_mutator() -> void:
	_mutator = (_mutator + 1) % 5
	_refresh_option_labels()


func _step_test_level(delta: int) -> void:
	_test_level = (_test_level + delta + 16) % 16
	_refresh_option_labels()


func _warp_to_test_level() -> void:
	if not _session.playing:
		_start_game(_player_mode > 0, _test_level / 4, _enhanced_mode, _player_mode == 2)
	var ap := _session.active_player
	_session.levels[ap] = _test_level
	_session.jetman.reset()
	_session.lasers.reset()
	_session.aliens.reset()
	_session.rocket.setup_level(_test_level, _session.rng)
	_audio.set_tier(_session.rocket.tier)
	_paused = false
	_pause_panel.visible = false
	_update_status_hud()


func _refresh_option_labels() -> void:
	var mode_names := ["1 PLAYER", "2 PLAYERS (ALTERNATING)", "2 PLAYERS (CO-OP)"]
	_mode_btn.text = "PLAYERS: %s" % mode_names[_player_mode]
	_rules_btn.text = "RULESET: %s" % ("REFUELLED ENHANCED" if _enhanced_mode else "CLASSIC 1983")
	_tier_btn.visible = _enhanced_mode
	_tier_btn.text = "START CHECKPOINT: %s" % JetpacConstants.ROCKET_TIER_NAMES[_start_tier]
	_crt_btn.text = "CRT SCANLINES: %s" % ("ON" if _crt_enabled else "OFF")
	_hum_btn.text = "JETPACK HUM: %s" % ("ON (MODERN)" if _audio.jetpack_hum_enabled else "OFF (1983 AUTHENTIC)")
	_fair_btn.text = "2P BONUS LIFE: %s" % ("FAIR (4/4)" if _fair_2p else "1983 QUIRK (5/4)")
	_inf_btn.text = "INFINITE LIVES (TEST): %s" % ("ON" if _infinite_lives else "OFF")
	_aim_btn.text = "AIM MODE: %s" % ("MOUSE AIM (LMB)" if _mouse_aim else "CLASSIC FACING")
	var mut_names := ["NONE", "ZERO-G DRIFT", "ONE-HIT FUEL", "TIME ATTACK", "BOSS RUSH"]
	_mut_btn.text = "MUTATOR: %s" % mut_names[_mutator]
	var t_num := ((_test_level >> 2) & 3) + 1
	var sp_name: String = JetpacConstants.ALIEN_SPECIES[_test_level % 8]["name"]
	_test_lvl_lbl.text = "TEST LVL %d  (U%d · %s)" % [_test_level + 1, t_num, sp_name]


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_M:
			_audio.toggle_mute()
		elif event.keycode == KEY_E and _session.playing and not _paused:
			_session.trigger_emp(_session.active_player)
		elif event.is_action_pressed("pause") and _session.playing:
			_paused = not _paused
			_pause_panel.visible = _paused
		elif (event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER) and (_title_panel.visible or _gameover_label.visible):
			_start_game(_player_mode > 0, _start_tier, _enhanced_mode, _player_mode == 2)


func _physics_process(_delta: float) -> void:
	if not _session.playing or _paused:
		_audio.update_thrusters(false, false)
		return

	if _session.coop_2p:
		var p1_l := Input.is_physical_key_pressed(KEY_A)
		var p1_r := Input.is_physical_key_pressed(KEY_D)
		var p1_u := Input.is_physical_key_pressed(KEY_W)
		var p1_f := Input.is_physical_key_pressed(KEY_SPACE)
		var p1_d := Input.is_physical_key_pressed(KEY_S)
		var p2_l := Input.is_physical_key_pressed(KEY_LEFT)
		var p2_r := Input.is_physical_key_pressed(KEY_RIGHT)
		var p2_u := Input.is_physical_key_pressed(KEY_UP)
		var p2_f := Input.is_physical_key_pressed(KEY_ENTER) or Input.is_physical_key_pressed(KEY_KP_ENTER) or Input.is_physical_key_pressed(KEY_SHIFT)
		var p2_d := Input.is_physical_key_pressed(KEY_DOWN)
		_session.step_coop_tick(p1_l, p1_r, p1_u, p1_f, p2_l, p2_r, p2_u, p2_f, p1_d, p2_d)
	else:
		var in_l := Input.is_action_pressed("move_left")
		var in_r := Input.is_action_pressed("move_right")
		var in_u := Input.is_action_pressed("thrust")
		var in_f := Input.is_action_pressed("fire") or (_mouse_aim and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT))
		var in_d := Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN)
		if _mouse_aim and in_f:
			var mx := (get_viewport().get_mouse_position().x - PlayfieldView.PLAYFIELD_OFFSET.x) / PlayfieldView.LOGICAL_SCALE
			_session.jetman.facing_left = mx < _session.jetman.fx
		_session.step_tick(in_l, in_r, in_u, in_f, in_d)
	if (_mutator == GameSession.Mutator.TIME_ATTACK or _mutator == GameSession.Mutator.BOSS_RUSH) and (_session.time_attack_ticks % 5) == 0:
		_update_status_hud()

	var r_thrust := (_session.rocket.state == RocketSim.RocketState.TAKEOFF or _session.rocket.state == RocketSim.RocketState.LANDING)
	var j_thrust := (_session.jetman.thrusting and _session.jetman.alive) or (_session.coop_2p and _session.jetman_p2.thrusting and _session.jetman_p2.alive)
	_audio.update_thrusters(r_thrust, j_thrust)
