#!/usr/bin/env bash
# Creates the self-signed certificate that build-app.sh signs with, once per Mac.
#
# macOS ties Accessibility and Automation to the signature. An ad-hoc signature changes with every
# build, so each one would have to be granted access again. A certificate of our own stays the same,
# and needs neither an Apple account nor to be trusted by the system.
set -euo pipefail

NAME="LiteIsland Local Signing"

if security find-certificate -c "$NAME" >/dev/null 2>&1; then
  echo "\"$NAME\" already exists in your keychain. Nothing to do."
  exit 0
fi

FOLDER="$(mktemp -d)"
trap 'rm -rf "$FOLDER"' EXIT
cd "$FOLDER"
umask 077

cat > request.cnf <<CONFIG
[req]
prompt = no
distinguished_name = name
x509_extensions = usage
[name]
CN = $NAME
[usage]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CONFIG

# The system's own LibreSSL, because the keychain cannot read what newer versions of OpenSSL export.
OPENSSL=/usr/bin/openssl
PASSWORD="$("$OPENSSL" rand -hex 16)"
"$OPENSSL" req -x509 -newkey rsa:2048 -nodes -days 7300 -config request.cnf \
  -keyout key.pem -out certificate.pem 2>/dev/null
"$OPENSSL" pkcs12 -export -inkey key.pem -in certificate.pem -name "$NAME" \
  -out identity.p12 -passout "pass:$PASSWORD"

# Only codesign may use the key, and it cannot be exported again.
security import identity.p12 -P "$PASSWORD" -x -T /usr/bin/codesign

echo "Created \"$NAME\". If macOS asks whether codesign may use it, choose Always Allow."
