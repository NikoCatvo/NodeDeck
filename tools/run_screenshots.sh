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

# iPad 组默认跳过（只截 iPhone 10 张，时间大约减半）；需要时设 SHOOT_IPAD=1
if [ "${SHOOT_IPAD:-0}" = "1" ] && [ -n "$ipad_id" ]; then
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

# 判断 App 是否真的在模拟器里跑起来：0 = 在跑，1 = 不在跑，2 = 当前模拟器不支持该检查（按成功处理）
app_running() {
  local udid="$1" list
  list="$(run_timeout 20 xcrun simctl spawn "$udid" launchctl list 2>/dev/null)" || return 2
  printf '%s\n' "$list" | grep -q "UIKitApplication:$BUNDLE_ID" && return 0
  return 1
}

# 判断截出来的 PNG 是否为空/启动屏：0 = 空白，1 = 有内容，2 = 检测失败
is_blank() {
  local rc=0
  python3 "$ROOT/tools/is_blank_shot.py" "$1" >/dev/null 2>&1 || rc=$?
  [ "$rc" = "0" ] && return 0
  [ "$rc" = "1" ] && return 1
  return 1
}

# 启动 App 并截图：轮询到画面出内容就立刻返回，不再固定 sleep 10；带重试与前台校验
launch_and_shoot() {
  local udid="$1" name="$2" appearance="$3" screen="$4" server="${5:-}" service="${6:-}"
  local attempt out rc launch_ok args
  args=(-ndDemo 1 -ndAutoRefresh 0 -ndScreen "$screen" -AppleLanguages "(zh-Hans)" -AppleLocale "zh_CN")
  if [ -n "$server" ]; then args+=(-ndServer "$server"); fi
  if [ -n "$service" ]; then args+=(-ndService "$service"); fi
  for attempt in 1 2 3; do
    run_timeout 30 xcrun simctl terminate "$udid" "$BUNDLE_ID" >/dev/null 2>&1 || true
    launch_ok=1
    out="$(run_timeout 120 xcrun simctl launch "$udid" "$BUNDLE_ID" "${args[@]}" 2>&1)" || launch_ok=0
    if [ "$launch_ok" = "0" ]; then
      log "    launch failed (attempt $attempt): $(printf '%s' "$out" | tail -n 2 | tr '\n' ' ')"
      sleep 2
      continue
    fi
    local poll shot_ok
    for poll in $(seq 1 14); do
      sleep 1
      # 第 3 秒起校验 App 是否真的在前台，避免对着主屏空等
      if [ "$poll" = "3" ]; then
        rc=0
        app_running "$udid" || rc=$?
        if [ "$rc" = "1" ]; then
          log "    launch returned but app is not running (attempt $attempt): $out"
          break
        fi
      fi
      rm -f "$OUT/$name.png"
      shot_ok=1
      run_timeout 60 xcrun simctl io "$udid" screenshot "$OUT/$name.png" >/dev/null 2>&1 || shot_ok=0
      if [ "$shot_ok" = "0" ] || [ ! -s "$OUT/$name.png" ]; then
        continue
      fi
      if is_blank "$OUT/$name.png"; then
        continue
      fi
      log "    saved $(wc -c < "$OUT/$name.png" | tr -d ' ') bytes (attempt $attempt, poll $poll)"
      return 0
    done
    log "    no content captured on attempt $attempt, relaunching"
  done
  log "    !! giving up on $name after 3 attempts"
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
  # 预热一次：把模拟器首次启动 App 的慢路径提前吃掉，后续每次启动都会快很多
  log "  warm-up launch"
  run_timeout 180 xcrun simctl launch "$udid" "$BUNDLE_ID" -ndDemo 1 -ndAutoRefresh 0 -ndScreen overview >/dev/null 2>&1 || true
  sleep 3
  run_timeout 30 xcrun simctl terminate "$udid" "$BUNDLE_ID" >/dev/null 2>&1 || true

  local spec name appearance screen server service failed=0
  for spec in "$@"; do
    IFS=',' read -r name appearance screen server service <<< "$spec"
    log "  - $name [$appearance / $screen / ${server:-} / ${service:-}]"
    run_timeout 30 xcrun simctl ui "$udid" appearance "$appearance" >/dev/null 2>&1 || true
    launch_and_shoot "$udid" "$name" "$appearance" "$screen" "${server:-}" "${service:-}" || failed=$((failed + 1))
  done
  run_timeout 30 xcrun simctl terminate "$udid" "$BUNDLE_ID" >/dev/null 2>&1 || true
  run_timeout 30 xcrun simctl ui "$udid" appearance light >/dev/null 2>&1 || true
  [ "$failed" = "0" ]
}

ipad_job=""
if [ "${SHOOT_IPAD:-0}" = "1" ] && [ -n "$ipad_id" ]; then
  # iPad 与 iPhone 并行跑，两台模拟器互不影响
  (
    shoot "$ipad_id" "$ipad_name" \
      "13-ipad-overview-light,light,overview" \
      "14-ipad-overview-dark,dark,overview" \
      "15-ipad-services-dark,dark,services" \
      "16-ipad-service-detail-light,light,detail,tokyo,docker:nginx" || log "ipad shots failed, continuing"
  ) &
  ipad_job=$!
fi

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
  "10-settings-dark,dark,settings" || log "primary device shots had failures, continuing"

if [ -n "$ipad_job" ]; then wait "$ipad_job" || true; fi

# 大屏 iPhone 默认跳过（每多启动一台模拟器要多花几分钟）；需要时设 SHOOT_LARGE=1
if [ "${SHOOT_LARGE:-0}" = "1" ] && [ -n "$large_id" ]; then
  shoot "$large_id" "$large_name" \
    "11-max-overview-light,light,overview" \
    "12-max-overview-dark,dark,overview" || log "large device shots failed, continuing"
fi

log "==> screenshots written to $OUT"
ls -lh "$OUT"
