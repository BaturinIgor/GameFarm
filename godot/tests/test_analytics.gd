extends "res://tests/test_case.gd"
## Статистика (scripts/core/analytics.gd): имена и параметры для Firebase, какие события уходят, выключатель.
## Плагина в тестах нет: события ловит Analytics.sink.

var sent: Array = []


func _catch() -> void:
	sent = []
	Analytics.sink = func(n: String, p: Dictionary) -> void: sent.append([n, p])


func _release() -> void:
	Analytics.sink = Callable()


func test_event_names() -> void:
	eq(Analytics.event_name("taskBuilt"), "task_built")
	eq(Analytics.event_name("task.built"), "task_built")
	eq(Analytics.event_name("ad_not_ready"), "ad_not_ready")
	eq(Analytics.event_name("_9level"), "level", "имя начинается с буквы")
	eq(Analytics.event_name("x".repeat(60)).length(), 40, "не длиннее 40 символов")


func test_params_cleaned() -> void:
	var p := Analytics.params({"win": true, "name": "a".repeat(150), "list": [1, 2], "n": 3, "f": 1.5})
	eq(p["win"], 1, "флаг - 0/1")
	eq(str(p["name"]).length(), 100, "строка до 100 символов")
	check(not p.has("list"), "массивы не уходят")
	eq(p["n"], 3)
	eq(p["f"], 1.5)
	var many := {}
	for i in 40:
		many["k%02d" % i] = i
	eq(Analytics.params(many).size(), 25, "не больше 25 параметров")


func test_event_mapping() -> void:
	set_level(7)
	eq(Analytics.event_for("build", {"floor": "attic"}), ["house_floor_built", {"floor": "attic", "level": 7}])
	eq(Analytics.event_for("build", {"id": "barn", "level": 3})[0], "building_upgraded")
	eq(Analytics.event_for("raid", {"win": true})[1]["win"], true)
	check(Analytics.event_for("gather", {"kind": "wood"}).is_empty(), "частые события не уходят по одному")


func test_level_up_sent() -> void:
	_catch()
	Analytics.on_level_up(3, 5)
	_release()
	eq(sent.size(), 2, "по событию на каждый уровень")
	eq(sent[0][0], "level_up")
	eq(sent[1][1]["level"], 5)
	check(sent[0][1].has("screen"), "у событий есть экран")


func test_opt_out() -> void:
	_catch()
	Settings.set_value("analytics", false)
	Analytics.log_event("level_up", {"level": 2})
	Settings.set_value("analytics", true)
	Analytics.log_event("level_up", {"level": 3})
	_release()
	eq(sent.size(), 1, "выключенная статистика ничего не шлёт")


func test_nothing_without_plugin() -> void:
	check(not Analytics.available(), "в тестах плагина нет")
	check(not Analytics.active(), "без плагина статистика не работает")


func test_snapshot_counts_only() -> void:
	fresh({"level": 4, "coins": 120})
	var s := Analytics.snapshot()
	eq(s["level"], 4)
	eq(s["coins"], 120)
	for k in s:
		check(typeof(s[k]) in [TYPE_INT, TYPE_BOOL, TYPE_STRING], "только числа, флаги и id: " + str(k))


func test_week_is_monday() -> void:
	var now := int(Time.get_unix_time_from_system())
	var week := Analytics.week_key(now)
	var monday := int(Time.get_unix_time_from_datetime_string(week + "T12:00:00"))
	eq(int(Time.get_date_dict_from_unix_time(monday)["weekday"]), 1, "неделя - её понедельник")
	check(week <= Analytics.day_key(now), "понедельник не позже сегодня")
