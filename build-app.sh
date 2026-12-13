#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="CoolRest"
APP_DIR=".build/${APP_NAME}.app"
CONTENTS_DIR="${APP_DIR}/Contents"
ARCH="arm64"

echo "Building ${APP_NAME} (release, ${ARCH})..."
swift build -c release --arch "${ARCH}"
BIN_DIR="$(swift build -c release --arch "${ARCH}" --show-bin-path)"

rm -rf "${APP_DIR}"
mkdir -p "${CONTENTS_DIR}/MacOS" "${CONTENTS_DIR}/Resources"
cp "${BIN_DIR}/${APP_NAME}" "${CONTENTS_DIR}/MacOS/${APP_NAME}"
cp Info.plist "${CONTENTS_DIR}/Info.plist"
cp -R Resources/Fonts "${CONTENTS_DIR}/Resources/Fonts"
if [[ -f Resources/AppIcon.icns ]]; then
    cp Resources/AppIcon.icns "${CONTENTS_DIR}/Resources/AppIcon.icns"
fi

IDENTITY="${CODE_SIGN_IDENTITY:--}"
if [[ "${IDENTITY}" == "-" ]]; then
    codesign --force --sign - --timestamp=none "${APP_DIR}"
else
    codesign --force --sign "${IDENTITY}" --options runtime --timestamp "${APP_DIR}"
fi
codesign --verify --deep --strict "${APP_DIR}"

echo "Built ${APP_DIR}"

if [[ "${1:-}" == "--install" ]]; then
    echo "Installing to /Applications/${APP_NAME}.app..."
    pkill -x "${APP_NAME}" 2>/dev/null || true
    sleep 0.4
    rm -rf "/Applications/${APP_NAME}.app"
    ditto "${APP_DIR}" "/Applications/${APP_NAME}.app"
    echo "Installed /Applications/${APP_NAME}.app"
fi
