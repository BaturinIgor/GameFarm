#!/bin/bash
# Ставит статистику (Google Analytics for Firebase) для iOS в папку $1 (в CI это godot/ios/plugins/analytics):
# наш плагин HHAnalytics ($2/hh_analytics.xcframework, его собирает tools/build_inappstore.sh), статические
# фреймворки Firebase из Firebase.zip (кэш в папке $3) и analytics.gdip.
#
# GoogleService-Info.plist кладётся только при WITH_CONFIG=1 (сборка для App Store): из секрета
# GOOGLE_SERVICE_INFO_PLIST (содержимое файла или base64), иначе из tools/analytics/GoogleService-Info.plist
# (файл в .gitignore). Без файла сборка не падает: плагин есть, но статистика выключена. Плагин сам ничего не
# отправляет из TestFlight и при установке из Xcode (чек из песочницы), см. godot_plugin/hh_analytics.mm.
set -e -o pipefail

OUT="$1"
PLUGIN_DIR="$2"
SDK="$3"
[ -n "$OUT" ] && [ -n "$PLUGIN_DIR" ] && [ -n "$SDK" ] || { echo "usage: $0 <out dir> <plugin dir> <sdk cache dir>"; exit 2; }
DIR="$(cd "$(dirname "$0")" && pwd)"
BUNDLE_ID="com.personal.gamefarm"

FIREBASE_VERSION="13.2.0"
FIREBASE_SHA="528356de371830b3bbd0c32dbb649c080c8d36a6ef3d057590739eff6deaefcb"
# Без GoogleAppMeasurementIdentitySupport (IDFA) и GoogleAdsOnDeviceConversion: как FirebaseAnalyticsCore в Hearthmend.
FRAMEWORKS="FirebaseAnalytics FirebaseCore FirebaseCoreInternal FirebaseInstallations GoogleAppMeasurement GoogleUtilities FBLPromises nanopb"

[ -d "$PLUGIN_DIR/hh_analytics.xcframework" ] || { echo "::error::Нет $PLUGIN_DIR/hh_analytics.xcframework"; exit 1; }

if [ ! -f "$SDK/.version-$FIREBASE_VERSION" ]; then
  W="${RUNNER_TEMP:-/tmp}/firebase-fetch"
  rm -rf "$W" "$SDK" && mkdir -p "$W" "$SDK"
  curl -fsSL --retry 3 -o "$W/Firebase.zip" "https://github.com/firebase/firebase-ios-sdk/releases/download/${FIREBASE_VERSION}/Firebase.zip"
  echo "$FIREBASE_SHA  $W/Firebase.zip" | shasum -a 256 -c -
  unzip -q "$W/Firebase.zip" 'Firebase/FirebaseAnalytics/*' -d "$W"
  for f in $FRAMEWORKS; do
    # Только iPhone (ios-arm64): остальные платформы занимают сотни мегабайт; -P сохраняет ссылки внутри
    mkdir -p "$SDK/$f.xcframework"
    cp -RP "$W/Firebase/FirebaseAnalytics/$f.xcframework/ios-arm64" "$SDK/$f.xcframework/"
    # В Info.plist xcframework оставляем только ios-arm64, иначе Xcode ищет удалённые папки
    python3 - "$W/Firebase/FirebaseAnalytics/$f.xcframework/Info.plist" "$SDK/$f.xcframework/Info.plist" <<'PY'
import plistlib, sys
d = plistlib.load(open(sys.argv[1], "rb"))
d["AvailableLibraries"] = [l for l in d["AvailableLibraries"] if l["LibraryIdentifier"] == "ios-arm64"]
assert d["AvailableLibraries"], "нет ios-arm64 в " + sys.argv[1]
plistlib.dump(d, open(sys.argv[2], "wb"))
PY
  done
  rm -rf "$W"
  touch "$SDK/.version-$FIREBASE_VERSION"
fi

rm -rf "$OUT" && mkdir -p "$OUT/bin" "$OUT/frameworks" "$OUT/resources"
cp -R "$PLUGIN_DIR/hh_analytics.xcframework" "$OUT/bin/"
LINKED=""
for f in $FRAMEWORKS; do
  cp -RP "$SDK/$f.xcframework" "$OUT/frameworks/"
  LINKED="$LINKED\"frameworks/$f.xcframework\", "
done

# Фреймворки статические: их манифесты приватности (*_Privacy.bundle) кладём в приложение сами, как CocoaPods
FILES=""
for b in $(find "$OUT/frameworks" -maxdepth 4 -path "*ios-arm64/*" -name "*_Privacy.bundle"); do
  cp -R "$b" "$OUT/resources/"
  FILES="$FILES\"resources/$(basename "$b")\", "
done

if [ "${WITH_CONFIG:-0}" = "1" ]; then
  CONFIG="$OUT/resources/GoogleService-Info.plist"
  ok=1
  if [ -n "${GOOGLE_SERVICE_INFO_PLIST:-}" ]; then
    if printf '%s' "$GOOGLE_SERVICE_INFO_PLIST" | grep -q "<plist"; then
      printf '%s' "$GOOGLE_SERVICE_INFO_PLIST" > "$CONFIG"
    elif ! printf '%s' "$GOOGLE_SERVICE_INFO_PLIST" | base64 --decode > "$CONFIG" 2> /dev/null; then
      echo "::warning::Секрет GOOGLE_SERVICE_INFO_PLIST не похож ни на plist, ни на base64."
      ok=0
    fi
  elif [ -f "$DIR/GoogleService-Info.plist" ]; then
    cp "$DIR/GoogleService-Info.plist" "$CONFIG"
  else
    echo "::warning::GoogleService-Info.plist не найден (секрет GOOGLE_SERVICE_INFO_PLIST не задан)."
    ok=0
  fi
  # Испорченный файл не даст настроить Firebase, поэтому проверяем ключи. Значения не печатаем.
  if [ $ok = 1 ]; then
    for key in BUNDLE_ID GOOGLE_APP_ID API_KEY GCM_SENDER_ID PROJECT_ID; do
      value="$(/usr/libexec/PlistBuddy -c "Print :$key" "$CONFIG" 2> /dev/null)" || value=""
      [ -n "$value" ] || { echo "::warning::В GoogleService-Info.plist нет ключа $key."; ok=0; break; }
    done
  fi
  if [ $ok = 1 ]; then
    [[ "$(/usr/libexec/PlistBuddy -c "Print :GOOGLE_APP_ID" "$CONFIG")" =~ ^1:[0-9]+:ios:[0-9a-f]+$ ]] \
      || { echo "::warning::GOOGLE_APP_ID не похож на iOS-приложение Firebase."; ok=0; }
  fi
  if [ $ok = 1 ] && [ "$(/usr/libexec/PlistBuddy -c "Print :BUNDLE_ID" "$CONFIG")" != "$BUNDLE_ID" ]; then
    echo "::warning::GoogleService-Info.plist выписан не на $BUNDLE_ID."
    ok=0
  fi
  if [ $ok = 1 ]; then
    FILES="$FILES\"resources/GoogleService-Info.plist\", "
    echo "Firebase Analytics подключён ($BUNDLE_ID)."
  else
    rm -f "$CONFIG"
    echo "::warning::Статистика в этой сборке выключена."
  fi
else
  echo "Сборка не для App Store: GoogleService-Info.plist не кладём, статистика выключена."
fi

cat > "$OUT/analytics.gdip" <<EOF
[config]
name="Analytics"
binary="bin/hh_analytics.xcframework"
use_swift_runtime=true

initialization="register_hh_analytics_types"
deinitialization="unregister_hh_analytics_types"

[dependencies]
linked=[${LINKED%, }]
embedded=[]
system=["StoreKit.framework", "SystemConfiguration.framework", "Security.framework", "Network.framework"]
capabilities=[]
files=[${FILES%, }]
linker_flags=["-ObjC", "-lc++", "-lsqlite3", "-lz"]

[plist]
FIREBASE_ANALYTICS_COLLECTION_ENABLED:boolean=false
FirebaseAppDelegateProxyEnabled:boolean=false
FirebaseAutomaticScreenReportingEnabled:boolean=false
GOOGLE_ANALYTICS_DEFAULT_ALLOW_AD_PERSONALIZATION_SIGNALS:boolean=false
GOOGLE_ANALYTICS_IDFV_COLLECTION_ENABLED:boolean=false
GOOGLE_ANALYTICS_REGISTRATION_WITH_AD_NETWORK_ENABLED:boolean=false
EOF

echo "== $OUT"
cat "$OUT/analytics.gdip"
du -sh "$OUT"/* | sort -h
