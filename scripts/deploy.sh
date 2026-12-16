#!/usr/bin/env bash
# Diario 独立测试实例与正式版发布脚本
# 用法：./scripts/deploy.sh test | stop-test | prod
set -euo pipefail

MODE="${1:-}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SDK_DIR="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
if [[ -d "${SDK_DIR}" ]]; then
  export SDKROOT="${SDK_DIR}"
fi

TEST_DIR="/tmp/diario-test"
TEST_DB="${TEST_DIR}/diario.db"
TEST_APP="${TEST_DIR}/DiarioTest.app"
TEST_PID_FILE="${TEST_DIR}/diario-test.pid"

build_icns() {
  local app_bin="$1"
  local out_icns="$2"
  local work_dir
  work_dir="$(mktemp -d)"
  local png_1024="${work_dir}/mascot.png"
  local iconset="${work_dir}/AppIcon.iconset"
  mkdir -p "${iconset}"

  "${app_bin}" --export-icon "${png_1024}" >/dev/null
  for sz in 16 32 128 256 512; do
    sips -z "${sz}" "${sz}" "${png_1024}" --out "${iconset}/icon_${sz}x${sz}.png" >/dev/null
    local sz2=$((sz * 2))
    sips -z "${sz2}" "${sz2}" "${png_1024}" --out "${iconset}/icon_${sz}x${sz}@2x.png" >/dev/null
  done
  iconutil -c icns "${iconset}" -o "${out_icns}"
  rm -rf "${work_dir}"
}

assemble_app_bundle() {
  local app_bin="$1"
  local target_app="$2"
  local bundle_id="$3"
  local display_name="$4"

  rm -rf "${target_app}"
  mkdir -p "${target_app}/Contents/MacOS" "${target_app}/Contents/Resources"
  cp "${app_bin}" "${target_app}/Contents/MacOS/Diario"
  chmod +x "${target_app}/Contents/MacOS/Diario"

  build_icns "${app_bin}" "${target_app}/Contents/Resources/AppIcon.icns"

  cat > "${target_app}/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>Diario</string>
  <key>CFBundleIdentifier</key><string>${bundle_id}</string>
  <key>CFBundleName</key><string>${display_name}</string>
  <key>CFBundleDisplayName</key><string>${display_name}</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>2.0.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF

  codesign --force --deep --sign - "${target_app}" >/dev/null 2>&1 || true
}

stop_test_if_running() {
  if [[ -f "${TEST_PID_FILE}" ]]; then
    local old_pid
    old_pid="$(cat "${TEST_PID_FILE}" || true)"
    if [[ -n "${old_pid}" ]] && ps -p "${old_pid}" -o args= 2>/dev/null | grep -q "DiarioTest.app/Contents/MacOS/Diario"; then
      echo "[diario-deploy] stopping previous test instance pid=${old_pid}"
      kill "${old_pid}" 2>/dev/null || true
      sleep 0.4
    fi
    rm -f "${TEST_PID_FILE}"
  fi
}

case "${MODE}" in
  test)
    cd "${ROOT_DIR}"
    echo "[diario-deploy] 1/4 running unit tests..."
    swift test --disable-xctest
    echo "[diario-deploy] 2/4 building Debug targets..."
    swift build
    BIN_DIR="$(swift build --show-bin-path)"
    APP_BIN="${BIN_DIR}/DiarioApp"
    CLI_BIN="${BIN_DIR}/diario"

    stop_test_if_running
    mkdir -p "${TEST_DIR}"

    echo "[diario-deploy] 3/4 assembling isolated ${TEST_APP}..."
    assemble_app_bundle "${APP_BIN}" "${TEST_APP}" "com.von.diario.test" "DiarioTest"

    echo "[diario-deploy] 4/4 launching isolated test instance..."
    nohup "${TEST_APP}/Contents/MacOS/Diario" --db "${TEST_DB}" --test-mode --show-main >"${TEST_DIR}/app.log" 2>&1 &
    NEW_PID=$!
    echo "${NEW_PID}" > "${TEST_PID_FILE}"
    echo "[diario-deploy] test app launched: pid=${NEW_PID}"
    echo "[diario-deploy] test db: ${TEST_DB}"
    echo "[diario-deploy] test cli: ${CLI_BIN} --db ${TEST_DB} ls"
    echo "[diario-deploy] stop command: ./scripts/deploy.sh stop-test"
    ;;

  stop-test)
    stop_test_if_running
    echo "[diario-deploy] test instance stopped (test db kept at ${TEST_DB}; remove /tmp/diario-test manually if desired)."
    ;;

  prod)
    if [[ "${2:-}" != "--confirm" ]]; then
      echo "[diario-deploy] 安全拦截：发布正式版将更新 ~/Applications/Diario.app 与 ${ROOT_DIR}/diario。" >&2
      echo "[diario-deploy] 请确认已通过单测与测试实例验收后执行：./scripts/deploy.sh prod --confirm" >&2
      exit 1
    fi

    PROD_DATA_DIR="${HOME}/io/app-data/Diario"
    PROD_DB="${PROD_DATA_DIR}/diario-v2.db"
    PROD_APP="${HOME}/Applications/Diario.app"
    PROD_CLI="${ROOT_DIR}/diario"

    if [[ ! -f "${PROD_DB}" ]]; then
      echo "[diario-deploy] 错误：正式新版数据库不存在（${PROD_DB}），请先确认正式库路径后再发布。" >&2
      exit 1
    fi

    cd "${ROOT_DIR}"
    echo "[diario-deploy] 1/4 running unit tests..."
    swift test --disable-xctest

    echo "[diario-deploy] 2/4 building Release targets..."
    swift build -c release
    BIN_DIR="$(swift build -c release --show-bin-path)"
    APP_BIN="${BIN_DIR}/DiarioApp"
    CLI_BIN="${BIN_DIR}/diario"

    # 精确停止旧正式版进程（仅匹配 ~/Applications/Diario.app，绝不误触测试实例）
    OLD_PROD_PIDS="$(ps -axo pid=,args= | awk -v pat="${PROD_APP}/Contents/MacOS/" 'index($0, pat) > 0 { print $1 }' || true)"
    if [[ -n "${OLD_PROD_PIDS}" ]]; then
      echo "[diario-deploy] stopping previous prod app pids: ${OLD_PROD_PIDS}"
      for pid in ${OLD_PROD_PIDS}; do
        kill "${pid}" 2>/dev/null || true
      done
      sleep 0.6
    fi

    echo "[diario-deploy] 3/4 installing Release ${PROD_APP} and ${PROD_CLI}..."
    mkdir -p "${HOME}/Applications"
    assemble_app_bundle "${APP_BIN}" "${PROD_APP}" "com.von.diario.app" "Diario"
    cp "${CLI_BIN}" "${PROD_CLI}"
    chmod +x "${PROD_CLI}"

    echo "[diario-deploy] 4/4 launching prod app and verifying CLI..."
    open -a "${PROD_APP}" --args --show-main
    "${PROD_CLI}" status
    echo "[diario-deploy] prod release complete!"
    ;;

  *)
    echo "Usage: $0 <test|stop-test|prod --confirm>" >&2
    exit 2
    ;;
esac
