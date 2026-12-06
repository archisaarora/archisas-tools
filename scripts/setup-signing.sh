#!/bin/bash
# One-time setup: makes a personal code-signing certificate so every build of the app
# carries the same signature. macOS then keeps its permissions (Screen Recording,
# Accessibility, Camera) across updates instead of forgetting them each time.
#
# The certificate lives in its own small keychain (~/.archisa-tools/signing.keychain-db),
# separate from your login keychain. macOS asks for your Mac password once, to trust
# the certificate for signing apps.
set -euo pipefail

DIR="$HOME/.archisa-tools"
KC="$DIR/signing.keychain-db"
KCPASS="archisa-tools-signing"   # only protects this throwaway signing keychain
NAME="Archisa Tools Signing"

if [ -f "$KC" ] && security find-identity -v -p codesigning "$KC" 2>/dev/null | grep -q "$NAME"; then
    echo "✓ Signing is already set up."
    exit 0
fi

mkdir -p "$DIR"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# codesign only finds identities in keychains on the search list.
ensure_listed() {
    local kc="$1"
    security list-keychains -d user | grep -q "$kc" && return 0
    # shellcheck disable=SC2046
    security list-keychains -d user -s $(security list-keychains -d user | sed 's/^ *"//; s/"$//') "$kc"
}

trust() {
    ensure_listed "$KC"
    echo "› macOS will ask for your Mac password once, to trust this certificate for signing apps."
    security unlock-keychain -p "$KCPASS" "$KC"
    security find-certificate -c "$NAME" -p "$KC" > "$TMP/trust.pem"
    security add-trusted-cert -p codeSign -k "$KC" "$TMP/trust.pem"
    echo "✓ Signing set up. Builds are now signed as \"$NAME\", and macOS keeps their permissions."
}

# Made already but not trusted yet: just trust it.
if [ -f "$KC" ] && security find-certificate -c "$NAME" "$KC" >/dev/null 2>&1; then
    trust
    exit 0
fi

cat > "$TMP/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/cert.cnf" \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" >/dev/null 2>&1
# Older encryption on purpose: macOS's keychain can't read the newer OpenSSL 3 default.
openssl pkcs12 -export -legacy -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" \
    -out "$TMP/id.p12" -passout pass:p12 >/dev/null 2>&1 \
  || openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" \
    -out "$TMP/id.p12" -passout pass:p12 >/dev/null 2>&1

rm -f "$KC"
security create-keychain -p "$KCPASS" "$KC"
security set-keychain-settings "$KC"          # never auto-lock
security unlock-keychain -p "$KCPASS" "$KC"
security import "$TMP/id.p12" -k "$KC" -P p12 -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$KCPASS" "$KC" >/dev/null 2>&1
trust
