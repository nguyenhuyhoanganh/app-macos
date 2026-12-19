#!/bin/zsh
# Tạo chứng chỉ ký riêng (tự cấp, chỉ trên máy này) cho bản Lumina cài vào /Applications.
#
# Vì sao: bản ký ad-hoc đổi "dấu vân tay" sau mỗi lần build, nên macOS coi mỗi bản cập nhật là app khác
# và quyền đã cấp (phím độ sáng: System & App Protection Override) mất theo. Ký bằng một chứng chỉ cố định
# thì macOS nhận ra vẫn là Lumina và giữ quyền.
#
# An toàn: ai dùng được khoá này là ký được app giả làm Lumina và hưởng quyền đó, nên khoá được nhập
# KHÔNG xuất ra được (-x) và KHÔNG cho sẵn app nào dùng (không -T): mỗi lần `scripts/bundle.sh --install`
# ký, macOS hỏi mật khẩu keychain — bấm "Allow", đừng bấm "Always Allow".
set -euo pipefail
NAME="${LUMINA_SIGN_IDENTITY:-Lumina Local Signing}"
if security find-certificate -c "$NAME" >/dev/null 2>&1; then
  echo "Đã có chứng chỉ “$NAME”."
  exit 0
fi
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
cat > "$TMP/cert.cnf" <<EOF
[req]
distinguished_name = dn
prompt = no
x509_extensions = ext
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
EOF
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$TMP/cert.cnf" \
  -keyout "$TMP/key.pem" -out "$TMP/cert.pem" 2>/dev/null
# Mật khẩu dùng một lần cho tệp .p12 tạm (xoá ngay sau khi nhập). Thuật toán cũ để `security import` đọc được.
PASS=$(openssl rand -hex 16)
openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" -name "$NAME" -out "$TMP/identity.p12" \
  -passout "pass:$PASS" -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1
security import "$TMP/identity.p12" -k ~/Library/Keychains/login.keychain-db -P "$PASS" -x
echo "Đã tạo chứng chỉ “$NAME” trong keychain đăng nhập."
