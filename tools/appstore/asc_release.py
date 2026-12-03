#!/usr/bin/env python3
"""Выпуск версии в App Store Connect: страница версии, сборка, покупки и отправка на ревью.

Шаги (каждый можно пропустить, если уже сделан - скрипт ничего не трогает зря):
1. Версия (например 1.1) для iOS: создаёт, если её нет.
2. «Что нового» на всех языках страницы из --whatsnew (JSON {locale: текст}, нет языка - английский).
3. Скриншоты iPhone 6.7" (1290x2796) из --shots/<locale>/*.png по порядку имён. Заменяют прежние
   в наборе этого языка. Для языков без своей папки берутся en-US, если у языка уже был свой набор
   (иначе App Store сам показывает скриншоты основного языка).
4. Сборка: последняя обработанная (VALID) с этой версией, ждёт её до --wait минут.
5. Game Center на странице версии (если у приложения он заведён).
6. Покупки из --iaps в статусе READY_TO_SUBMIT: отправляет вместе с версией.
7. С --submit: отправка версии на ревью.

Запуск: python3 asc_release.py --issuer ... --key-id ... --key AuthKey.p8 --version 1.1 \\
          --whatsnew whatsnew_1_1.json --shots screenshots_1_1 --iaps tourneypass,racerkit [--submit] [--dry-run]
"""
import argparse, glob, hashlib, json, os, sys, time, urllib.request

import asc_iap as A

HERE = os.path.dirname(os.path.abspath(__file__))
DISPLAY = "APP_IPHONE_67"
PRODUCT_PREFIX = "com.personal.gamefarm."
DRY = False


def log(msg):
    print(msg, flush=True)


def store_version(v):
    """1.1.0 -> 1.1: в App Store Connect версии без хвостовых нулей (1.0 продаётся как «1.0»)."""
    parts = v.split(".")
    while len(parts) > 2 and parts[-1] == "0":
        parts.pop()
    return ".".join(parts)


def find_app():
    apps = A.call("GET", f"/v1/apps?filter[bundleId]={A.BUNDLE}")["data"]
    if not apps:
        sys.exit(f"Нет приложения {A.BUNDLE} в App Store Connect")
    return apps[0]["id"]


# ---------- 1. версия ----------
def ensure_version(app_id, version):
    vers = A.get_all(f"/v1/apps/{app_id}/appStoreVersions?filter[platform]=IOS&limit=50")
    for v in vers:
        if store_version(v["attributes"]["versionString"]) == store_version(version):
            log(f"Версия {version}: {v['attributes'].get('appStoreState')}")
            return v["id"], v["attributes"].get("appStoreState")
    log(f"Версия {version}: создаю")
    if DRY:
        return None, "NEW"
    r = A.call("POST", "/v1/appStoreVersions", {"data": {"type": "appStoreVersions",
               "attributes": {"platform": "IOS", "versionString": store_version(version)},
               "relationships": {"app": A.rel("apps", app_id)}}})
    return r["data"]["id"], "PREPARE_FOR_SUBMISSION"


def localizations(version_id):
    if not version_id:
        return []
    return A.get_all(f"/v1/appStoreVersions/{version_id}/appStoreVersionLocalizations?limit=50")


# ---------- 2. что нового ----------
def set_whats_new(locs, texts):
    for loc in locs:
        locale = loc["attributes"]["locale"]
        text = texts.get(locale) or texts.get(locale.split("-")[0]) or texts["en-US"]
        if (loc["attributes"].get("whatsNew") or "") == text:
            continue
        log(f"  Что нового {locale}")
        if not DRY:
            A.call("PATCH", f"/v1/appStoreVersionLocalizations/{loc['id']}", {"data": {
                "type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": {"whatsNew": text}}})


# ---------- 3. скриншоты ----------
def _shot_set(loc_id, create):
    sets = A.get_all(f"/v1/appStoreVersionLocalizations/{loc_id}/appScreenshotSets?limit=50")
    for s in sets:
        if s["attributes"]["screenshotDisplayType"] == DISPLAY:
            return s["id"]
    if not create or DRY:
        return None
    r = A.call("POST", "/v1/appScreenshotSets", {"data": {"type": "appScreenshotSets",
               "attributes": {"screenshotDisplayType": DISPLAY},
               "relationships": {"appStoreVersionLocalization": A.rel("appStoreVersionLocalizations", loc_id)}}})
    return r["data"]["id"]


def _upload(set_id, path):
    blob = open(path, "rb").read()
    r = A.call("POST", "/v1/appScreenshots", {"data": {"type": "appScreenshots",
               "attributes": {"fileName": os.path.basename(path), "fileSize": len(blob)},
               "relationships": {"appScreenshotSet": A.rel("appScreenshotSets", set_id)}}})
    sid = r["data"]["id"]
    for op in r["data"]["attributes"]["uploadOperations"]:
        part = blob[op["offset"]:op["offset"] + op["length"]]
        req = urllib.request.Request(op["url"], data=part, method=op["method"])
        for h in op.get("requestHeaders", []):
            req.add_header(h["name"], h["value"])
        urllib.request.urlopen(req, timeout=120, context=A.SSL).read()
    A.call("PATCH", f"/v1/appScreenshots/{sid}", {"data": {"type": "appScreenshots", "id": sid,
           "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(blob).hexdigest()}}})
    return sid


def _wait_processed(set_id, ids):
    for _ in range(40):
        shots = A.get_all(f"/v1/appScreenshotSets/{set_id}/appScreenshots?limit=50")
        states = {s["id"]: (s["attributes"].get("assetDeliveryState") or {}).get("state") for s in shots}
        failed = [i for i in ids if states.get(i) == "FAILED"]
        if failed:
            raise RuntimeError(f"App Store не принял скриншоты: {failed}")
        if all(states.get(i) == "COMPLETE" for i in ids):
            return
        time.sleep(6)
    log("  ::warning::скриншоты ещё обрабатываются, иду дальше")


def replace_screenshots(locs, shots_dir):
    by_locale = {os.path.basename(d): sorted(glob.glob(os.path.join(d, "*.png")))
                 for d in glob.glob(os.path.join(shots_dir, "*")) if os.path.isdir(d)}
    if "en-US" not in by_locale or not by_locale["en-US"]:
        if DRY:
            log(f"  Скриншотов в {shots_dir}/en-US пока нет: проверяю только наборы")
            by_locale["en-US"] = []
        else:
            sys.exit(f"Нет скриншотов в {shots_dir}/en-US")
    for loc in locs:
        locale = loc["attributes"]["locale"]
        own = by_locale.get(locale)
        set_id = _shot_set(loc["id"], create=own is not None)
        if own is None and set_id is None:
            continue
        files = own or by_locale["en-US"]
        old = A.get_all(f"/v1/appScreenshotSets/{set_id}/appScreenshots?limit=50") if set_id else []
        log(f"  Скриншоты {locale}: {len(old)} -> {len(files)} ({'свои' if own else 'en-US'})")
        if DRY:
            continue
        for s in old:
            A.call("DELETE", f"/v1/appScreenshots/{s['id']}")
        ids = [_upload(set_id, f) for f in files]
        A.call("PATCH", f"/v1/appScreenshotSets/{set_id}/relationships/appScreenshots",
               {"data": [{"type": "appScreenshots", "id": i} for i in ids]})
        _wait_processed(set_id, ids)


# ---------- 4. сборка ----------
def attach_build(app_id, version_id, version, wait_min):
    deadline = time.time() + wait_min * 60
    names = sorted({version, store_version(version)})
    while True:
        builds = A.call("GET", f"/v1/builds?filter[app]={app_id}&filter[preReleaseVersion.version]={','.join(names)}"
                        f"&sort=-uploadedDate&limit=5")["data"]
        valid = [b for b in builds if b["attributes"].get("processingState") == "VALID" and not b["attributes"].get("expired")]
        if valid:
            b = valid[0]
            log(f"Сборка {version} ({b['attributes']['version']}): прикрепляю")
            if not DRY and version_id:
                A.call("PATCH", f"/v1/appStoreVersions/{version_id}/relationships/build",
                       {"data": {"type": "builds", "id": b["id"]}})
            return b
        if time.time() > deadline:
            sys.exit(f"Нет обработанной сборки {version} за {wait_min} мин: "
                     f"{[(x['attributes']['version'], x['attributes'].get('processingState')) for x in builds]}")
        log(f"  сборка {version} ещё не готова "
            f"{[(x['attributes']['version'], x['attributes'].get('processingState')) for x in builds]}, жду минуту")
        time.sleep(60)


# ---------- 5. Game Center ----------
def enable_game_center(app_id, version_id):
    try:
        detail = A.call("GET", f"/v1/apps/{app_id}/gameCenterDetail").get("data")
    except RuntimeError:
        detail = None
    if not detail:
        log("Game Center у приложения не заведён, пропускаю")
        return
    try:
        cur = A.call("GET", f"/v1/appStoreVersions/{version_id}/gameCenterAppVersion").get("data")
    except RuntimeError:
        cur = None
    if cur:
        log("Game Center на странице версии уже включён")
        return
    log("Game Center: включаю на странице версии")
    if DRY:
        return
    try:
        A.call("POST", "/v1/gameCenterAppVersions", {"data": {"type": "gameCenterAppVersions",
               "relationships": {"appStoreVersion": A.rel("appStoreVersions", version_id)}}})
    except RuntimeError as e:
        log(f"::warning::Не удалось включить Game Center на странице версии, отметь его вручную: {e}")


# ---------- 6. покупки ----------
def submit_iaps(app_id, names):
    if not names:
        return
    have = {p["attributes"]["productId"]: p for p in A.get_all(f"/v1/apps/{app_id}/inAppPurchasesV2?limit=200")}
    for n in names:
        pid = n if "." in n else PRODUCT_PREFIX + n
        p = have.get(pid)
        if p is None:
            log(f"::warning::Покупки {pid} нет в App Store Connect")
            continue
        state = p["attributes"].get("state")
        if state != "READY_TO_SUBMIT":
            log(f"Покупка {pid}: {state}, не отправляю")
            continue
        log(f"Покупка {pid}: отправляю вместе с версией")
        if not DRY:
            A.call("POST", "/v1/inAppPurchaseSubmissions", {"data": {"type": "inAppPurchaseSubmissions",
                   "relationships": {"inAppPurchaseV2": A.rel("inAppPurchases", p["id"])}}})


# ---------- 7. ревью ----------
def submit_for_review(app_id, version_id):
    subs = A.get_all(f"/v1/reviewSubmissions?filter[app]={app_id}&filter[platform]=IOS"
                     f"&filter[state]=READY_FOR_REVIEW,UNRESOLVED_ISSUES&limit=10")
    if DRY:
        log("На ревью: отправил бы версию")
        return
    if subs:
        sub_id = subs[0]["id"]
    else:
        sub_id = A.call("POST", "/v1/reviewSubmissions", {"data": {"type": "reviewSubmissions",
                        "attributes": {"platform": "IOS"},
                        "relationships": {"app": A.rel("apps", app_id)}}})["data"]["id"]
    items = A.get_all(f"/v1/reviewSubmissions/{sub_id}/items?limit=50")
    if not any((i.get("relationships", {}).get("appStoreVersion", {}).get("data") or {}).get("id") == version_id
               for i in items):
        A.call("POST", "/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems",
               "relationships": {"reviewSubmission": A.rel("reviewSubmissions", sub_id),
                                 "appStoreVersion": A.rel("appStoreVersions", version_id)}}})
    A.call("PATCH", f"/v1/reviewSubmissions/{sub_id}", {"data": {"type": "reviewSubmissions", "id": sub_id,
           "attributes": {"submitted": True}}})
    log("::notice::Версия отправлена на ревью")


def main():
    global DRY
    ap = argparse.ArgumentParser()
    ap.add_argument("--issuer", required=True)
    ap.add_argument("--key-id", required=True)
    ap.add_argument("--key", required=True)
    ap.add_argument("--version", required=True)
    ap.add_argument("--whatsnew", default=os.path.join(HERE, "whatsnew_1_1.json"))
    ap.add_argument("--shots", default="")
    ap.add_argument("--iaps", default="")
    ap.add_argument("--wait", type=int, default=45, help="сколько минут ждать обработки сборки")
    ap.add_argument("--submit", action="store_true")
    ap.add_argument("--dry-run", action="store_true")
    a = ap.parse_args()
    DRY = a.dry_run
    A.DRY = DRY
    A.TOKEN = A.Token(a.issuer, a.key_id, a.key)

    app_id = find_app()
    version_id, state = ensure_version(app_id, a.version)
    if state not in ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "NEW"):
        sys.exit(f"Версия {a.version} в состоянии {state}: менять её нельзя")
    locs = localizations(version_id)
    log(f"Языки страницы: {', '.join(l['attributes']['locale'] for l in locs)}")
    set_whats_new(locs, json.load(open(a.whatsnew, encoding="utf-8")))
    if a.shots:
        replace_screenshots(locs, a.shots)
    attach_build(app_id, version_id, a.version, a.wait)
    enable_game_center(app_id, version_id)
    submit_iaps(app_id, [x.strip() for x in a.iaps.split(",") if x.strip()])
    if a.submit:
        submit_for_review(app_id, version_id)


if __name__ == "__main__":
    main()
