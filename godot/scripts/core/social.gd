class_name Social
## Системное окно оценки App Store и меню «Поделиться». Плагин AppShare (tools/ios_plugins/appshare)
## собирает ios-godot.yml. Без него LIVE = false: кнопки «Поделиться» не видно, оценку не просим.
##
## Оценку просим только после яркого момента (редкий зверь, сундук с красной или радужной наградой,
## босс подземелья), когда игрок уже освоился, и не чаще раза в REVIEW_GAP. Сколько раз окно появится
## на самом деле, решает iOS (до 3 раз в год), поэтому своего окна-вопроса перед системным нет:
## Apple запрещает свои окна оценки (App Review 5.6.1).

static var LIVE: bool = Engine.has_singleton("AppShare")

const APP_URL := "https://apps.apple.com/app/id6829664428"
## Просим оценку не раньше этого уровня и после обучения.
const REVIEW_MIN_LEVEL := 8
const REVIEW_GAP := 60.0 * 24.0 * 3600.0
const REVIEW_MAX := 4
## Пауза после момента: окно iOS не должно перекрыть анимацию награды.
const REVIEW_DELAY := 2.5
## Яйцо с этой редкости, сундук - с этой, и редкая окраска - повод похвастаться.
const SHARE_EGG_RARITY := "gold"
const SHARE_CHEST_RARITY := "red"
const SHOT_PATH := "user://share.png"

static var _review_pending := false


static func _plugin() -> Object:
	return Engine.get_singleton("AppShare") if LIVE else null


static func setup(_host: Node) -> void:
	if LIVE:
		Game.event.connect(Social.on_event)


# MARK: Оценка

## Яркий момент из Game.event: решаем, просить ли оценку.
static func on_event(name: String, data: Dictionary) -> void:
	if review_moment(name, data):
		maybe_review()


## Какие события считаем яркими моментами.
static func review_moment(name: String, data: Dictionary) -> bool:
	match name:
		"hatch":
			return Chests.rarity_index(str(data.get("rarity", ""))) >= Chests.rarity_index(SHARE_EGG_RARITY)
		"chest":
			return Chests.rarity_index(str(data.get("rarity", ""))) >= Chests.rarity_index(SHARE_CHEST_RARITY)
		"dungeon":
			return Dungeons.is_boss_floor(int(data.get("floor", 0)))
	return false


## Можно ли сейчас просить оценку: после обучения, с уровня REVIEW_MIN_LEVEL, не чаще REVIEW_GAP и не больше REVIEW_MAX раз.
static func review_due(now: float) -> bool:
	if not bool(Game.save.get("tutorialDone", false)) or Game.level < REVIEW_MIN_LEVEL:
		return false
	var s := _settings()
	if int(s.get("reviewAsks", 0)) >= REVIEW_MAX:
		return false
	var last = s.get("reviewAskedAt")
	return not (last is float or last is int) or now - float(last) >= REVIEW_GAP


## Отметить, что попросили оценку.
static func note_review(now: float) -> void:
	var s := _settings()
	s["reviewAskedAt"] = now
	s["reviewAsks"] = int(s.get("reviewAsks", 0)) + 1
	Game.save["settings"] = s
	Game.mark_dirty()


static func maybe_review() -> void:
	var now := Time.get_unix_time_from_system()
	if not LIVE or _review_pending or not review_due(now):
		return
	note_review(now)
	_review_pending = true
	Analytics.log_event("review_prompt", {"asks": int(_settings().get("reviewAsks", 1))})
	await Game.get_tree().create_timer(REVIEW_DELAY).timeout
	_review_pending = false
	_plugin().request_review()


# MARK: Поделиться

## Рассказать об игре: текст и ссылка на App Store, без картинки.
static func share_app() -> void:
	if not LIVE:
		return
	Analytics.log_event("share_open", {"from": "settings"})
	_plugin().share(L.t("share.app.text"), APP_URL, "")


## Поделиться снимком экрана: на время снимка прячем кнопку, которая его вызвала.
static func share_screen(from: String, text: String, hide: CanvasItem = null) -> void:
	if not LIVE:
		return
	Analytics.log_event("share_open", {"from": from})
	if hide != null:
		hide.visible = false
	await RenderingServer.frame_post_draw
	var img := Game.get_viewport().get_texture().get_image()
	if hide != null and is_instance_valid(hide):
		hide.visible = true
	var path := ""
	if img != null and img.save_png(SHOT_PATH) == OK:
		path = ProjectSettings.globalize_path(SHOT_PATH)
	_plugin().share(text, APP_URL, path)


## Кнопка «Поделиться» для окон наград (вылупление, сундук).
static func share_button(from: String, text: String) -> Button:
	var b := UiKit.button(L.t("share.button"), "green", 14, true)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.pressed.connect(func() -> void: Social.share_screen(from, text, b))
	return b


## Есть ли чем похвастаться после вылупления.
static func hatch_shareable(result: Dictionary) -> bool:
	return bool(result.get("shiny", false)) \
		or Chests.rarity_index(str(result.get("rarity", ""))) >= Chests.rarity_index(SHARE_EGG_RARITY)


## Есть ли чем похвастаться после сундука: лучшая награда.
static func chest_shareable(best_rarity: String) -> bool:
	return Chests.rarity_index(best_rarity) >= Chests.rarity_index(SHARE_CHEST_RARITY)


static func _settings() -> Dictionary:
	var s: Variant = Game.save.get("settings", {})
	return s if s is Dictionary else {}
