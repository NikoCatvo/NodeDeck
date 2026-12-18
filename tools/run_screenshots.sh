#!/usr/bin/env bash
# 在 iOS 模拟器上编译 NodeDeck 并批量截图（浅色/深色，iPhone / 大屏 iPhone / iPad）。
# 需要在装有 Xcode 26+（含 iOS 26 模拟器）的 macOS 上运行，例如 GitHub Actions 的 macos-26 runner。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IOS="$ROOT/ios"
OUT="${OUT_DIR:-$ROOT/artifacts/screenshots}"
DERIVED="${DERIVED:-$IOS/build/sim}"
BUNDLE_ID="net.catvo.nodedeck"
mkdir -p "$OUT" "$DERIVED"

PROJECT="$IOS/NodeDeck.xcodeproj"
if [ ! -d "$PROJECT" ]; then
  echo "!! 未找到 $PROJECT，请先在 ios/ 目录执行 xcodegen generate" >&2
  exit 1
fi

PICK_OUT="$(python3 "$ROOT/tools/pick_simulators.py")"
echo "==> simulators:"
echo "$PICK_OUT"

primary_id=""
primary_name=""
large_id=""
large_name=""
ipad_id=""
ipad_name=""
while IFS='|' read -r key udid name; do
  [ -z "${key:-}" ] && continue
  case "$key" in
    primary) primary_id="$udid"; primary_name="$name" ;;
    large) large_id="$udid"; large_name="$name" ;;
    ipad) ipad_id="$udid"; ipad_name="$name" ;;
  esac
done <<< "$PICK_OUT"

if [ -z "$primary_id" ]; then
  echo "!! 没有可用的 iPhone 模拟器" >&2
  exit 1
fi

echo "==> xcodebuild (simulator, Debug) on $primary_name"
if ! xcodebuild \
    -project "$PROJECT" \
    -scheme NodeDeck \
    -configuration Debug \
    -destination "id=$primary_id" \
    -derivedDataPath "$DERIVED" \
    build > "$DERIVED/build-sim.log" 2>&1; then
  echo "---- simulator build failed (last 120 lines) ----" >&2
  tail -n 120 "$DERIVED/build-sim.log" >&2
  exit 1
fi

APP="$DERIVED/Build/Products/Debug-iphonesimulator/NodeDeck.app"
if [ ! -d "$APP" ]; then
  echo "!! 未找到模拟器产物: $APP" >&2
  tail -n 80 "$DERIVED/build-sim.log" >&2
  exit 1
fi
echo "==> built $APP"

# 用法: shoot <udid> <label> <spec...>
# spec 格式: name,appearance,screen[,server[,service]]
shoot() {
  local udid="$1"
  local label="$2"
  shift 2
  echo "==> boot $label ($udid)"
  xcrun simctl boot "$udid" >/dev/null 2>&1 || true
  xcrun simctl bootstatus "$udid" -b >/dev/null
  xcrun simctl install "$udid" "$APP"

  local spec name appearance screen server service
  for spec in "$@"; do
    IFS=',' read -r name appearance screen server service <<< "$spec"
    echo "  - $name  [$appearance / $screen / ${server:-} / ${service:-}]"
    xcrun simctl ui "$udid" appearance "$appearance" >/dev/null 2>&1 || true
    xcrun simctl terminate "$udid" "$BUNDLE_ID" >/dev/null 2>&1 || true
    sleep 1
    local args=(-ndDemo 1 -ndAutoRefresh 0 -ndScreen "$screen" -AppleLanguages "(zh-Hans)" -AppleLocale "zh_CN")
    if [ -n "${server:-}" ]; then args+=(-ndServer "$server"); fi
    if [ -n "${service:-}" ]; then args+=(-ndService "$service"); fi
    xcrun simctl launch "$udid" "$BUNDLE_ID" "${args[@]}" >/dev/null
    sleep 4
    xcrun simctl io "$udid" screenshot "$OUT/$name.png" >/dev/null
  done
  xcrun simctl terminate "$udid" "$BUNDLE_ID" >/dev/null 2>&1 || true
  xcrun simctl ui "$udid" appearance light >/dev/null 2>&1 || true
}

shoot "$primary_id" "$primary_name" \
  "01-overview-light,light,overview" \
  "02-services-light,light,services" \
  "03-service-detail-light,light,detail,tokyo,docker:zipline" \
  "04-service-protected-light,light,detail,tokyo,docker:nginx" \
  "05-node-detail-light,light,node,hz" \
  "06-settings-light,light,settings" \
  "07-overview-dark,dark,overview" \
  "08-services-dark,dark,services" \
  "09-service-detail-dark,dark,detail,tokyo,docker:zipline" \
  "10-settings-dark,dark,settings"

if [ -n "$large_id" ]; then
  shoot "$large_id" "$large_name" \
    "11-max-overview-light,light,overview" \
    "12-max-overview-dark,dark,overview"
fi

if [ -n "$ipad_id" ]; then
  shoot "$ipad_id" "$ipad_name" \
    "13-ipad-overview-light,light,overview" \
    "14-ipad-overview-dark,dark,overview" \
    "15-ipad-services-dark,dark,services" \
    "16-ipad-service-detail-light,light,detail,tokyo,docker:nginx"
fi

echo "==> screenshots written to $OUT"
ls -lh "$OUT"
