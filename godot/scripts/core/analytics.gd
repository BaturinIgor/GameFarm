class_name Analytics
## Анонимная статистика: Google Analytics for Firebase через наш плагин HHAnalytics (tools/analytics/README.md),
## схема как в Hearthmend и ZenHab. Только версия из App Store: в TestFlight, при установке из Xcode, в сборке
## для SideStore, на Android, в тестах и редакторе плагин не настраивается и ничего не уходит.
## Личного нет: только номера, счётчики и id игровых данных. Игрок может выключить в настройках.

## Файл с отметками статистики: живёт отдельно от сохранения, чтобы сброс прогресса не считался новой установкой.
const STATE_PATH := "user://analytics.cfg"
## Экран без окна - сам мир.
const WORLD := "World"

static var _plugin: Object
static var _configured := false
## Куда уходят события вместо Firebase: тесты подставляют свою функцию (name, params).
static var sink := Callable()
static var _screen := WORLD
static var _pending_screen := WORLD
static var _tutorial_done := true
static var _unlocked: Array = []


## Запускается из Game._ready, когда сохранение уже загружено.
static func setup(host: Node) -> void:
	if _configured or not Engine.has_singleton("HHAnalytics"):
		return
	_plugin = Engine.get_singleton("HHAnalytics")
	_configured = bool(_plugin.configure())
	if not _configured:
		return
	_plugin.set_enabled(Settings.analytics())
	start(host)


## Подписка на события игры и первая отметка запуска (тесты зовут её сами, с sink).
static func start(host: Node) -> void:
	_tutorial_done = bool(Game.save.get("tutorialDone", false))
	_unlocked = (Game.save.get("unlocked", []) as Array).duplicate()
	if not Game.level_up.is_connected(Analytics.on_level_up):
		Game.level_up.connect(Analytics.on_level_up)
		Game.event.connect(Analytics.on_event)
	if host != null:
		var tick := Timer.new()
		tick.wait_time = 10.0
		tick.autostart = true
		tick.process_mode = Node.PROCESS_MODE_ALWAYS
		tick.timeout.connect(Analytics.tick)
		host.add_child(tick)
	app_started()


## Статистика есть в этой сборке (версия из App Store): тогда в настройках виден выключатель.
static func available() -> bool:
	return _configured


static func active() -> bool:
	return (_configured or sink.is_valid()) and Settings.analytics()


## Игрок выключил или включил статистику в настройках.
static func set_enabled(on: bool) -> void:
	Settings.set_value("analytics", on)
	if not _configured:
		return
	_plugin.set_enabled(on)
	if on:
		_user_properties()
	else:
		_plugin.reset()


# MARK: Жизненный цикл

## Запуск игры: установка (один раз) и состояние игры (раз в день).
static func app_started() -> void:
	if not active():
		return
	var cfg := ConfigFile.new()
	cfg.load(STATE_PATH)
	if not cfg.has_section_key("a", "first_seen"):
		cfg.set_value("a", "first_seen", int(Time.get_unix_time_from_system()))
		cfg.save(STATE_PATH)
	# Свойства (build_type первым) - до первого события, иначе оно уйдёт без них и DevDash его отбросит
	_user_properties()
	if not bool(cfg.get_value("a", "install_sent", false)):
		cfg.set_value("a", "install_sent", true)
		cfg.save(STATE_PATH)
		# Уже есть прогресс: игра стояла до версии со статистикой, это не новая установка
		log_event("app_installed", {"is_update": Game.level > 1 or int(Game.save.get("harvests", 0)) > 0})
	_daily_state()


## Раз в 10 секунд: обучение, новые локации, смена дня.
static func tick() -> void:
	if not active():
		return
	var done := bool(Game.save.get("tutorialDone", false))
	if done and not _tutorial_done:
		log_event("tutorial_complete", {})
	_tutorial_done = done
	var unlocked: Array = Game.save.get("unlocked", [])
	for id in unlocked:
		if not id in _unlocked:
			log_event("location_unlocked", {"location": str(id), "locations": unlocked.size()})
	_unlocked = unlocked.duplicate()
	_daily_state()


static func _daily_state() -> void:
	var cfg := ConfigFile.new()
	cfg.load(STATE_PATH)
	var today := day_key(int(Time.get_unix_time_from_system()))
	if str(cfg.get_value("a", "state_day", "")) == today:
		return
	cfg.set_value("a", "state_day", today)
	cfg.save(STATE_PATH)
	var payload := snapshot()
	var first := int(cfg.get_value("a", "first_seen", 0))
	if first > 0:
		payload["days_since_first_seen"] = maxi(0, int((Time.get_unix_time_from_system() - first) / 86400.0))
	log_event("daily_state", payload)


## Числа о состоянии игры для daily_state. Только счётчики и id игровых данных.
static func snapshot() -> Dictionary:
	var s := Game.save
	return {
		"level": Game.level,
		"best_level": int(s.get("bestLevel", 1)),
		"coins": int(s.get("coins", 0)),
		"crystals": Game.shop.crystals(),
		"location": Game.current,
		"locations": (s.get("unlocked", []) as Array).size(),
		"harvests": int(s.get("harvests", 0)),
		"coins_earned": int(s.get("coinsEarned", 0)),
		"animals": (s.get("animals", {}) as Dictionary).size(),
		"tutorial_done": bool(s.get("tutorialDone", false)),
		"is_pro": Game.premium.has_pro(),
		"purchases": _purchases(),
	}


static func _purchases() -> int:
	return (Game.save.get("purchases", []) as Array).size() + (Game.save.get("consumed", []) as Array).size()


static func _user_properties() -> void:
	if not active():
		return
	var cfg := ConfigFile.new()
	cfg.load(STATE_PATH)
	# Плагин работает только в версии из App Store; DevDash и отчёты GA4 фильтруют по build_type = appstore
	_property("build_type", "appstore")
	var first := int(cfg.get_value("a", "first_seen", 0))
	if first > 0:
		_property("first_seen_week", week_key(first))
	_property("level", str(Game.level))
	_property("is_pro", "1" if Game.premium.has_pro() else "0")
	_property("is_payer", "1" if _purchases() > 0 else "0")


static func _property(name: String, value: String) -> void:
	if _configured:
		_plugin.set_user_property(name, value)


# MARK: Прогресс игры

static func on_level_up(from_level: int, to_level: int) -> void:
	for l in range(from_level + 1, to_level + 1):
		log_event("level_up", {"level": l})
	_user_properties()


## События систем (Game.emit_event): только редкие, частые (добыча, бой, продажа) - числами в daily_state.
static func on_event(name: String, data: Dictionary) -> void:
	var out := event_for(name, data)
	if not out.is_empty():
		log_event(out[0], out[1])


## Какое событие статистики соответствует событию игры: [имя, параметры] или [].
static func event_for(name: String, data: Dictionary) -> Array:
	var p := {}
	var ev := ""
	match name:
		"build":
			if data.has("floor"):
				ev = "house_floor_built"
				p = {"floor": data["floor"]}
			else:
				ev = "building_upgraded"
				p = {"building": data.get("id", ""), "building_level": data.get("level", 0)}
		"upgrade":
			ev = "tool_upgraded"
			p = {"tool": data.get("tool", ""), "tier": data.get("tier", 0)}
		"learn":
			ev = "talent_learned"
			p = {"talent": data.get("talent", "")}
		"tame":
			ev = "animal_tamed"
			p = {"animal": data.get("animal", "")}
		"hatch":
			ev = "egg_hatched"
			p = {"animal": data.get("animal", ""), "rarity": data.get("rarity", "")}
		"dungeon":
			ev = "dungeon_floor_cleared"
			p = {"dungeon": data.get("dungeon", ""), "floor": data.get("floor", 0)}
		"story":
			ev = "story_chapter"
			p = {"resident": data.get("id", ""), "chapter": data.get("chapter", 0)}
		"raid":
			ev = "raid_finished"
			p = {"win": bool(data.get("win", false))}
		"daily":
			ev = "daily_goal_claimed"
		"chest":
			ev = "chest_opened"
			p = {"chest": data.get("chest", ""), "rarity": data.get("rarity", "")}
		_:
			return []
	p["level"] = Game.level
	return [ev, p]


# MARK: Покупки и реклама

static func purchase_started(key: String) -> void:
	log_event("purchase_started", {"purchase_product_id": Products.id(key)})


## Доход в отчётах GA4 даёт событие in_app_purchase: Firebase сам пишет его по покупкам StoreKit.
static func purchase_completed(product_id: String) -> void:
	log_event("purchase_completed", {"purchase_product_id": product_id})
	_user_properties()


## Отмена тоже приходит сюда: плагин покупок отдаёт её как ошибку.
static func purchase_failed(product_id: String) -> void:
	log_event("purchase_failed", {"purchase_product_id": product_id})


## Реклама за награду: shown, rewarded, not_ready, failed.
static func ad(kind: String) -> void:
	log_event("ad_" + kind, {})


# MARK: Экраны

## Открылось окно (Hud.open_window) или мир (WORLD). Смена окна закрывает старое и открывает новое в одном
## кадре: отправляем только итоговый экран.
static func screen(name: String) -> void:
	_pending_screen = name
	Analytics._flush_screen.call_deferred()


static func _flush_screen() -> void:
	if _pending_screen == _screen:
		return
	_screen = _pending_screen
	if active():
		_send("screen_view", {"screen_name": _screen, "screen_class": _screen})


## Имя экрана для окна: раздел навигации или имя файла скрипта (shop_panel).
static func screen_name(w: Node) -> String:
	var where := Nav.locate(w)
	if not where.is_empty():
		return str(where[1])
	var script: Script = w.get_script()
	return script.resource_path.get_file().get_basename() if script != null else w.get_class()


# MARK: Отправка

static func log_event(name: String, payload: Dictionary = {}) -> void:
	if not active():
		return
	var p := payload.duplicate()
	p["screen"] = _screen
	_send(name, p)


static func _send(name: String, payload: Dictionary) -> void:
	var n := event_name(name)
	var p := params(payload)
	if sink.is_valid():
		sink.call(n, p)
	elif _configured:
		_plugin.log_event(n, p)


## "taskBuilt" и "task.built" -> "task_built": Firebase разрешает только буквы, цифры и _, до 40 символов.
static func event_name(name: String) -> String:
	var out := ""
	var prev := "_"
	for ch in name:
		if ch in [".", "-", " "]:
			if not out.ends_with("_"):
				out += "_"
		elif ch != ch.to_lower():
			if out != "" and not out.ends_with("_") and _is_lower_or_digit(prev):
				out += "_"
			out += ch.to_lower()
		elif ch == "_" or _is_lower_or_digit(ch):
			out += ch
		prev = ch
	while out != "" and not (out[0] >= "a" and out[0] <= "z"):
		out = out.substr(1)
	return out.left(40)


static func _is_lower_or_digit(ch: String) -> bool:
	return (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9")


## Параметры для Firebase: не больше 25, строки до 100 символов, флаги как 0/1, другие типы не уходят.
static func params(payload: Dictionary) -> Dictionary:
	var out := {}
	var keys := payload.keys()
	keys.sort()
	for k in keys.slice(0, 25):
		var v = payload[k]
		var key := event_name(str(k))
		match typeof(v):
			TYPE_BOOL:
				out[key] = 1 if v else 0
			TYPE_INT, TYPE_FLOAT:
				out[key] = v
			TYPE_STRING, TYPE_STRING_NAME:
				out[key] = str(v).left(100)
	return out


## День по местному времени: 2026-11-28.
static func day_key(unix: int) -> String:
	var d := Time.get_date_dict_from_unix_time(unix + _bias())
	return "%04d-%02d-%02d" % [d["year"], d["month"], d["day"]]


## Неделя первого запуска - её понедельник: 2026-11-23. Для когорт удержания.
static func week_key(unix: int) -> String:
	var local := unix + _bias()
	var weekday := int(Time.get_date_dict_from_unix_time(local)["weekday"])  # 0 - воскресенье
	var d := Time.get_date_dict_from_unix_time(local - ((weekday + 6) % 7) * 86400)
	return "%04d-%02d-%02d" % [d["year"], d["month"], d["day"]]


## Сдвиг местного времени от UTC в секундах.
static func _bias() -> int:
	return int(Time.get_time_zone_from_system().get("bias", 0)) * 60
