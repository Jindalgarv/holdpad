#!/bin/bash
# Makes a signing certificate for HoldPad on this Mac. Run it once.
#
# macOS remembers Accessibility access by an app's signature. Without a certificate, every build
# has a new signature and has to be allowed again. build.sh uses this certificate when it exists.
# The private key is made here, stays in your login keychain and is never sent anywhere.
set -euo pipefail

NAME="HoldPad Local Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -p codesigning | grep -q "\"$NAME\""; then
    echo "The certificate already exists. Nothing to do."
    exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cat > "$WORK/certificate.conf" <<CONF
[req]
distinguished_name = name
x509_extensions = signing
prompt = no
[name]
CN = $NAME
[signing]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CONF

/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -sha256 \
    -config "$WORK/certificate.conf" -keyout "$WORK/key.pem" -out "$WORK/certificate.pem" 2>/dev/null
PASSWORD="$(/usr/bin/openssl rand -hex 16)"
export PASSWORD
/usr/bin/openssl pkcs12 -export -name "$NAME" -inkey "$WORK/key.pem" -in "$WORK/certificate.pem" \
    -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 \
    -out "$WORK/identity.p12" -passout env:PASSWORD
# Only Apple's codesign tool may use the key without asking.
security import "$WORK/identity.p12" -k "$KEYCHAIN" -P "$PASSWORD" -T /usr/bin/codesign >/dev/null

echo "Made “$NAME”. Now run: bash scripts/build.sh --install"
echo "If macOS asks whether codesign may use the key, enter your Mac password and choose Always Allow."
