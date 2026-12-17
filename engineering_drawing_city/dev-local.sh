#!/usr/bin/env bash
set -Eeuo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"

for command_name in firebase flutter; do
  if ! command -v "$command_name" >/dev/null 2>&1; then
    echo "Missing required command: $command_name"
    exit 1
  fi
done

echo "Engineering Drawing City — local development"
echo "Production Firebase will NOT be used by the app in this mode."
echo

JAVA_MAJOR="$(java -version 2>&1 | awk -F '[".]' '/version/ {print $2; exit}')"
if [[ -n "${JAVA_MAJOR:-}" && "$JAVA_MAJOR" -lt 25 ]]; then
  echo "Note: Firebase CLI is deprecating Java versions below 25."
  echo "Your Java version is $JAVA_MAJOR. If Firestore emulator startup fails,"
  echo "we will upgrade Java; no cloud data will be affected."
  echo
fi

DATA_DIR="$PROJECT_DIR/.firebase/emulator-data"
mkdir -p "$DATA_DIR"

IMPORT_ARGS=()
if [[ -f "$DATA_DIR/firebase-export-metadata.json" ]]; then
  IMPORT_ARGS=(--import="$DATA_DIR")
fi

firebase emulators:start \
  --only auth,firestore,storage \
  --project engineering-drawing-city-5dd6f \
  "${IMPORT_ARGS[@]}" \
  --export-on-exit="$DATA_DIR" &
FIREBASE_PID=$!

cleanup() {
  echo
  echo "Stopping local Firebase emulators and saving local test data..."
  kill -INT "$FIREBASE_PID" 2>/dev/null || true
  wait "$FIREBASE_PID" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

wait_for_port() {
  local port="$1"
  local label="$2"
  local attempt
  for attempt in {1..600}; do
    if ! kill -0 "$FIREBASE_PID" 2>/dev/null; then
      echo "Firebase emulators stopped before $label became ready."
      return 1
    fi
    if (echo >"/dev/tcp/127.0.0.1/$port") >/dev/null 2>&1; then
      echo "$label is ready."
      return 0
    fi
    sleep 1
  done
  echo "Timed out waiting for $label on port $port."
  return 1
}

wait_for_port 9099 "Authentication emulator"
wait_for_port 8080 "Firestore emulator"
wait_for_port 9199 "Storage emulator"

echo
echo "Starting Flutter web app..."
echo "App:       http://localhost:5000"
echo "Emulators: http://localhost:4000"
echo "Press q in this terminal to stop the app and save local emulator data."
echo

flutter run -d web-server \
  --web-hostname 0.0.0.0 \
  --web-port 5000 \
  --dart-define=USE_FIREBASE_EMULATORS=true
