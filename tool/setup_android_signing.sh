#!/usr/bin/env bash
# One-time Android release signing setup (Google Sign-In needs a fixed signing key):
#   1. creates the release keystore (random password) outside the repo
#   2. writes android/key.properties (git-ignored) so local `flutter build apk` uses it
#   3. sets the 4 GitHub Actions secrets used by .github/workflows/release.yml (needs `gh auth login`)
#   4. prints the SHA-1s to register on the Android OAuth client (package com.kotobana.kotobana)
# Usage: bash tool/setup_android_signing.sh [keystore path, default ~/.kotobana/kotobana-release.jks]
# Re-running reuses the existing keystore (password read from its .password file).
set -euo pipefail
cd "$(dirname "$0")/.."

KEYSTORE="${1:-$HOME/.kotobana/kotobana-release.jks}"
PASSFILE="$KEYSTORE.password"
ALIAS=kotobana

command -v keytool >/dev/null || {
  echo "keytool not found. Install a JDK, or add Android Studio's jbr/bin folder to PATH." >&2
  exit 1
}

mkdir -p "$(dirname "$KEYSTORE")"
if [ -f "$KEYSTORE" ]; then
  [ -f "$PASSFILE" ] || { echo "$KEYSTORE exists but $PASSFILE is missing; refusing to guess." >&2; exit 1; }
  echo "Reusing existing keystore $KEYSTORE"
  KS_PASS="$(cat "$PASSFILE")"
else
  KS_PASS="$(LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | head -c 32 || true)"
  (umask 077 && printf '%s' "$KS_PASS" >"$PASSFILE")
  export KS_PASS
  # PKCS12 keystores use one password for store and key.
  keytool -genkeypair -noprompt -storetype PKCS12 -keystore "$KEYSTORE" -alias "$ALIAS" \
    -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Kotobana, O=Kotobana, C=ID" \
    -storepass:env KS_PASS -keypass:env KS_PASS
  chmod 600 "$KEYSTORE"
  echo "Created $KEYSTORE"
fi
export KS_PASS

# Gradle wants a native path (C:/Users/... on Windows Git Bash).
STORE_PATH="$KEYSTORE"
command -v cygpath >/dev/null && STORE_PATH="$(cygpath -m "$KEYSTORE")"
(umask 077 && cat >android/key.properties <<EOF
storeFile=$STORE_PATH
storePassword=$KS_PASS
keyAlias=$ALIAS
keyPassword=$KS_PASS
EOF
)
echo "Wrote android/key.properties (git-ignored)"

if command -v gh >/dev/null && gh auth status >/dev/null 2>&1; then
  base64 <"$KEYSTORE" | tr -d '\n' | gh secret set ANDROID_KEYSTORE_BASE64
  printf '%s' "$KS_PASS" | gh secret set ANDROID_KEYSTORE_PASSWORD
  printf '%s' "$ALIAS" | gh secret set ANDROID_KEY_ALIAS
  printf '%s' "$KS_PASS" | gh secret set ANDROID_KEY_PASSWORD
  echo "Set GitHub Actions secrets"
else
  echo "Skipped GitHub secrets: install the GitHub CLI and run 'gh auth login', then re-run this script."
fi

echo
echo "== Register on Google Cloud > Credentials > OAuth client ID > Android (package com.kotobana.kotobana) =="
echo -n "Release "
keytool -list -v -keystore "$KEYSTORE" -alias "$ALIAS" -storepass:env KS_PASS 2>/dev/null | grep -m1 'SHA1:'
DEBUG_KS="$HOME/.android/debug.keystore"
if [ -f "$DEBUG_KS" ]; then
  echo -n "Debug (flutter run on this machine) "
  keytool -list -v -keystore "$DEBUG_KS" -alias androiddebugkey -storepass android 2>/dev/null | grep -m1 'SHA1:'
fi
echo
echo "Back up $KEYSTORE and $PASSFILE (lose them and installed apps can't be updated)."
