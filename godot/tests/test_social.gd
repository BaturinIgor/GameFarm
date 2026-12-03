extends "res://tests/test_case.gd"
## Окно оценки и «Поделиться» (scripts/core/social.gd): когда просим оценку и когда показываем кнопку.
## Плагина AppShare в тестах нет: проверяем правила, а не вызовы iOS.

const DAY := 24.0 * 3600.0


func test_review_moments() -> void:
	check(Social.review_moment("hatch", {"rarity": "gold"}), "золотое яйцо")
	check(Social.review_moment("hatch", {"rarity": "rainbow"}), "радужное яйцо")
	check(not Social.review_moment("hatch", {"rarity": "purple"}), "фиолетовое - не повод")
	check(Social.review_moment("chest", {"rarity": "red"}), "красная находка")
	check(not Social.review_moment("chest", {"rarity": "gold"}), "золотая из сундука - не повод")
	check(Social.review_moment("dungeon", {"floor": 5}), "босс на 5 этаже")
	check(Social.review_moment("dungeon", {"floor": 10}), "босс на 10 этаже")
	check(not Social.review_moment("dungeon", {"floor": 4}), "обычный этаж")
	check(not Social.review_moment("gather", {}), "частые события не считаются")


func test_review_needs_tutorial_and_level() -> void:
	fresh({"tutorialDone": false})
	set_level(20)
	check(not Social.review_due(1000.0), "до конца обучения не просим")
	fresh({"tutorialDone": true})
	set_level(Social.REVIEW_MIN_LEVEL - 1)
	check(not Social.review_due(1000.0), "слишком рано по уровню")
	set_level(Social.REVIEW_MIN_LEVEL)
	check(Social.review_due(1000.0), "после обучения с нужного уровня - можно")


func test_review_gap_and_limit() -> void:
	fresh({"tutorialDone": true})
	set_level(20)
	var now := 1_000_000.0
	Social.note_review(now)
	eq(int(Game.save["settings"]["reviewAsks"]), 1)
	check(not Social.review_due(now + 59.0 * DAY), "не чаще раза в 60 дней")
	check(Social.review_due(now + 60.0 * DAY), "через 60 дней снова можно")
	for i in Social.REVIEW_MAX - 1:
		now += 61.0 * DAY
		Social.note_review(now)
	check(not Social.review_due(now + 365.0 * DAY), "больше REVIEW_MAX раз не просим")


func test_shareable() -> void:
	check(Social.hatch_shareable({"rarity": "gold"}), "золотой зверь")
	check(Social.hatch_shareable({"rarity": "green", "shiny": true}), "редкая окраска любой редкости")
	check(not Social.hatch_shareable({"rarity": "blue"}), "синий - без кнопки")
	check(Social.chest_shareable("rainbow"), "радужная находка")
	check(not Social.chest_shareable("purple"), "фиолетовая - без кнопки")


func test_share_strings() -> void:
	for key in ["share.button", "share.hatch", "share.chest", "share.app", "share.app.text"]:
		check(L.t(key) != key, "строка %s есть" % key)
	check(L.t("share.hatch", ["X"]).contains("X"), "в тексте про вылупление есть имя зверя")
