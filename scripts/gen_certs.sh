#!/usr/bin/env bash
# gen_certs.sh — create a CA plus sender/receiver/proxy certificates with IP SANs
# Usage: bash scripts/gen_certs.sh
#        FORCE=1 bash scripts/gen_certs.sh       (regenerate everything)
#        KEYTYPE=rsa bash scripts/gen_certs.sh   (RSA 2048 instead of ECDSA P-256)
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=certs
KEYTYPE=${KEYTYPE:-ec}
DAYS=${DAYS:-825}
IP_S=10.10.0.11
IP_R=10.10.0.12

if [ -e "$OUT/ca.crt" ] && [ "${FORCE:-0}" != 1 ]; then
  echo "certs/ already exists. Use FORCE=1 to regenerate."; exit 1
fi
mkdir -p "$OUT"
umask 077
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT

genkey() {
  case "$KEYTYPE" in
    ec)  openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$1" ;;
    rsa) openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$1" ;;
    *)   echo "KEYTYPE must be ec or rsa"; exit 1 ;;
  esac
}

# --- CA ---
genkey "$OUT/ca.key"
cat > "$TMP/ca.cnf" << EOF
[req]
distinguished_name=dn
prompt=no
x509_extensions=ext
[dn]
CN=DICOM-QUIC Research CA
[ext]
basicConstraints=critical,CA:TRUE
keyUsage=critical,keyCertSign,cRLSign
subjectKeyIdentifier=hash
EOF
openssl req -x509 -new -key "$OUT/ca.key" -sha256 -days 3650 \
  -config "$TMP/ca.cnf" -out "$OUT/ca.crt"

# --- leaf certificates ---
issue() {  # name ip
  local name=$1 ip=$2
  genkey "$OUT/$name.key"
  cat > "$TMP/$name.cnf" << EOF
[req]
distinguished_name=dn
prompt=no
[dn]
CN=$name.dicom-quic.local
[ext]
basicConstraints=CA:FALSE
keyUsage=critical,digitalSignature
extendedKeyUsage=serverAuth,clientAuth
subjectAltName=IP:$ip
subjectKeyIdentifier=hash
authorityKeyIdentifier=keyid
EOF
  openssl req -new -key "$OUT/$name.key" -config "$TMP/$name.cnf" -out "$TMP/$name.csr"
  openssl x509 -req -in "$TMP/$name.csr" -CA "$OUT/ca.crt" -CAkey "$OUT/ca.key" \
    -CAcreateserial -days "$DAYS" -sha256 \
    -extfile "$TMP/$name.cnf" -extensions ext -out "$OUT/$name.crt"
}

issue receiver "$IP_R"
issue proxy    "$IP_S"
issue sender   "$IP_S"

chmod 600 "$OUT"/*.key
chmod 644 "$OUT"/*.crt
echo "Done (KEYTYPE=$KEYTYPE, leaf validity ${DAYS} days). Files in $OUT/:"
ls -l "$OUT"
