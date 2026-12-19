#!/usr/bin/env bash
# 在 iOS 模拟器上编译 NodeDeck 并批量截图（浅色/深色，iPhone / 大屏 iPhone / iPad）。
# 需要在装有 Xcode 26+（含 iOS 26 模拟器）的 macOS 上运行，例如 GitHub Actions 的 macos-26 runner。
# 每一步都有时间上限与日志，避免模拟器卡死拖垮整个任务。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IOS="$ROOT/ios"
OUT="${OUT_DIR:-$ROOT/artifacts/screenshots}"
DERIVED="${DERIVED:-$IOS/build/sim}"
BUNDLE_ID="net.catvo.nodedeck"
PROJECT="$IOS/NodeDeck.xcodeproj"
mkdir -p "$OUT" "$DERIVED"

log() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }

# macOS 没有 GNU timeout，用 perl alarm 给单个命令加超时
run_timeout() {
  local secs="$1"
  shift
  perl -e 'alarm shift; exec @ARGV' "$secs" "$@"
}

if [ ! -d "$PROJECT" ]; then
  log "!! 未找到 $PROJECT，请先在 ios/ 目录执行 xcodegen generate"
  exit 1
fi

PICK_OUT="$(run_timeout 60 python3 "$ROOT/tools/pick_simulators.py")" || {
  log "!! pick_simulators.py 失败"
  run_timeout 30 xcrun simctl list runtimes || true
  exit 1
}
log "simulators:"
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
  log "!! 没有可用的 iPhone 模拟器"
  exit 1
fi

# iPad 首次启动很慢：在编译阶段就提前点火，和主设备的编译/截图并行
if [ -n "$ipad_id" ]; then
  log "pre-booting iPad in background: $ipad_name ($ipad_id)"
  ( run_timeout 60 xcrun simctl boot "$ipad_id" >/dev/null 2>&1 || true ) &
fi
if [ "${SHOOT_LARGE:-0}" = "1" ] && [ -n "$large_id" ]; then
  log "pre-booting large iPhone in background: $large_name ($large_id)"
  ( run_timeout 60 xcrun simctl boot "$large_id" >/dev/null 2>&1 || true ) &
fi

log "xcodebuild (simulator, Debug) -> $DERIVED"
if ! run_timeout 600 xcodebuild \
    -project "$PROJECT" \
    -scheme NodeDeck \
    -configuration Debug \
    -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath "$DERIVED" \
    build > "$DERIVED/build-sim.log" 2>&1; then
  log "---- simulator build failed (last 120 lines) ----"
  tail -n 120 "$DERIVED/build-sim.log" || true
  exit 1
fi

APP="$DERIVED/Build/Products/Debug-iphonesimulator/NodeDeck.app"
if [ ! -d "$APP" ]; then
  log "!! 未找到模拟器产物: $APP"
  tail -n 80 "$DERIVED/build-sim.log" || true
  exit 1
fi
log "built $APP"

wait_booted() {
  local udid="$1"
  local label="$2"
  run_timeout 90 xcrun simctl boot "$udid" >/dev/null 2>&1 || true
  log "  waiting for $label to boot"
  if ! run_timeout 300 xcrun simctl bootstatus "$udid" -b >/dev/null 2>&1; then
    log "  bootstatus not finished in 300s; continuing to try install"
    run_timeout 15 xcrun simctl list devices | grep "$udid" || true
  fi
}

install_app() {
  local udid="$1"
  local i
  for i in 1 2 3 4 5 6; do
    if run_timeout 120 xcrun simctl install "$udid" "$APP" >/dev/null 2>&1; then
      return 0
    fi
    log "  install attempt $i failed, retry in 10s"
    sleep 10
  done
  return 1
}

# 用法: shoot <udid> <label> <spec...>
# spec 格式: name,appearance,screen[,server[,service]]
shoot() {
  local udid="$1"
  local label="$2"
  shift 2
  log "==> shoot on $label ($udid)"
  wait_booted "$udid" "$label"
  if ! install_app "$udid"; then
    log "!! install failed on $label"
    run_timeout 15 xcrun simctl list devices | grep "$udid" || true
    return 1
  fi
  log "  installed"

  local spec name appearance screen server service
  for spec in "$@"; do
    IFS=',' read -r name appearance screen server service <<< "$spec"
    log "  - $name [$appearance / $screen / ${server:-} / ${service:-}]"
    run_timeout 30 xcrun simctl ui "$udid" appearance "$appearance" >/dev/null 2>&1 || true
    run_timeout 30 xcrun simctl terminate "$udid" "$BUNDLE_ID" >/dev/null 2>&1 || true
    sleep 1
    local args=(-ndDemo 1 -ndAutoRefresh 0 -ndScreen "$screen" -AppleLanguages "(zh-Hans)" -AppleLocale "zh_CN")
    if [ -n "${server:-}" ]; then args+=(-ndServer "$server"); fi
    if [ -n "${service:-}" ]; then args+=(-ndService "$service"); fi
    if ! run_timeout 60 xcrun simctl launch "$udid" "$BUNDLE_ID" "${args[@]}" >/dev/null; then
      log "  !! launch failed for $name; skipping"
      continue
    fi
    sleep 4
    rm -f "$OUT/$name.png"
    if run_timeout 60 xcrun simctl io "$udid" screenshot "$OUT/$name.png" >/dev/null 2>&1; then
      log "    saved $(wc -c < "$OUT/$name.png" | tr -d ' ') bytes"
    else
      log "    !! screenshot failed for $name"
    fi
  done
  run_timeout 30 xcrun simctl terminate "$udid" "$BUNDLE_ID" >/dev/null 2>&1 || true
  run_timeout 30 xcrun simctl ui "$udid" appearance light >/dev/null 2>&1 || true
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

# 大屏 iPhone 默认跳过（每多启动一台模拟器要多花 5~10 分钟）；需要时设 SHOOT_LARGE=1
if [ "${SHOOT_LARGE:-0}" = "1" ] && [ -n "$large_id" ]; then
  shoot "$large_id" "$large_name" \
    "11-max-overview-light,light,overview" \
    "12-max-overview-dark,dark,overview" || log "large device shots failed, continuing"
fi

if [ -n "$ipad_id" ]; then
  shoot "$ipad_id" "$ipad_name" \
    "13-ipad-overview-light,light,overview" \
    "14-ipad-overview-dark,dark,overview" \
    "15-ipad-services-dark,dark,services" \
    "16-ipad-service-detail-light,light,detail,tokyo,docker:nginx" || log "ipad shots failed, continuing"
fi

log "==> screenshots written to $OUT"
ls -lh "$OUT"
