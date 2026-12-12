#!/bin/sh
# Creates "MacRemote Local Signing", a self-signed code-signing certificate in your login keychain.
#
# Why: an ad hoc signed app gets a new identity on every build, so macOS forgets its
# Screen Recording and Accessibility permissions. Signing every build with this one
# certificate keeps the identity stable, so permissions survive rebuilds.
#
# The private key never leaves this Mac and is usable only by codesign without asking.
# It is not trusted for anything else and is not an Apple certificate, so builds signed
# with it run only on Macs you allow them on. Remove it in Keychain Access when no longer needed.
set -eu

NAME="MacRemote Local Signing"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
  echo "$NAME already exists."
  exit 0
fi

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
chmod 700 "$WORK"

cat > "$WORK/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF

openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" -config "$WORK/cert.cnf" 2>/dev/null

# The bundle's password exists only for this import and is discarded with the folder.
PASSWORD=$(openssl rand -hex 16)
openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$NAME" \
  -out "$WORK/identity.p12" -passout "pass:$PASSWORD" -legacy 2>/dev/null \
  || openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$NAME" \
       -out "$WORK/identity.p12" -passout "pass:$PASSWORD"

security import "$WORK/identity.p12" -k "$KEYCHAIN" -P "$PASSWORD" -T /usr/bin/codesign
echo "Created $NAME."
