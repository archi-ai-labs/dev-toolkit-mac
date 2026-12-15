#!/bin/bash
# One-time: create a self-signed code-signing identity in the login keychain.
#
# Why: an ad-hoc signature is identified by its hash, which changes on every build, so macOS
# forgets the Accessibility permission after each rebuild. Signing with a fixed certificate
# gives Dev Tools a stable identity ("identifier local.devtools.menubar + this certificate"), so the
# permission survives rebuilds.
#
# Offline, macOS tools only. The private key never leaves the keychain (temp files are
# deleted) and only /usr/bin/codesign is allowed to use it.
#   ./make-cert.sh            create it (no-op if it already exists)
set -euo pipefail

NAME="${SIGN_ID:-Dev Tools local signing}"
OLD_NAME="dev-toolkit-mac local signing"   # kept where it exists: a new one would reset the Accessibility permission
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
OPENSSL=/usr/bin/openssl   # LibreSSL shipped with macOS: its .p12 imports cleanly

for have in "$NAME" "$OLD_NAME"; do
  if security find-certificate -c "$have" "$KEYCHAIN" >/dev/null 2>&1; then
    echo "✔ Đã có chứng chỉ “$have” trong Keychain, không tạo lại."
    exit 0
  fi
done

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
chmod 700 "$tmp"

cat > "$tmp/cert.cnf" <<EOF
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

"$OPENSSL" req -new -x509 -newkey rsa:2048 -nodes -days 3650 -sha256 \
  -config "$tmp/cert.cnf" -keyout "$tmp/key.pem" -out "$tmp/cert.pem" 2>/dev/null
pass=$("$OPENSSL" rand -hex 16)
"$OPENSSL" pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" \
  -name "$NAME" -passout "pass:$pass" -out "$tmp/id.p12"

security import "$tmp/id.p12" -k "$KEYCHAIN" -P "$pass" -T /usr/bin/codesign >/dev/null
echo "✔ Đã tạo chứng chỉ ký “$NAME” (10 năm) trong Keychain đăng nhập."
echo "  Xoá khi không cần: Keychain Access › login › Certificates/Keys › “$NAME”."
