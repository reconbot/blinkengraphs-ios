
mkdir -p /tmp/ca && cd /tmp/ca
printf 'subjectAltName=DNS:localhost\n' > ok.ext; printf 'basicConstraints=critical,CA:TRUE\n' > ca.ext
new() { openssl req -newkey rsa:2048 -nodes -keyout $1.key -out $1.csr -subj "/CN=$2" 2>/dev/null; }
new root "Test Root"; openssl x509 -req -in root.csr -signkey root.key -days 900 -extfile ca.ext -out root.pem 2>/dev/null
new mid "Test Intermediate"; openssl x509 -req -in mid.csr -CA root.pem -CAkey root.key -CAcreateserial -days 800 -extfile ca.ext -out mid.pem 2>/dev/null
new leaf localhost; openssl x509 -req -in leaf.csr -CA mid.pem -CAkey mid.key -CAcreateserial -days 90 -extfile ok.ext -out leaf.pem 2>/dev/null
new self localhost; openssl x509 -req -in self.csr -signkey self.key -days 90 -extfile ok.ext -out self.pem 2>/dev/null
new old localhost; openssl x509 -req -in old.csr -CA mid.pem -CAkey mid.key -CAcreateserial -not_before 20250101000000Z -not_after 20250401000000Z -extfile ok.ext -out old.pem 2>/dev/null || true
cat mid.pem root.pem > chain.pem
openssl s_server -quiet -accept 4431 -cert leaf.pem -key leaf.key -cert_chain chain.pem >/dev/null 2>&1 &
openssl s_server -quiet -accept 4432 -cert leaf.pem -key leaf.key >/dev/null 2>&1 &
openssl s_server -quiet -accept 4433 -cert self.pem -key self.key >/dev/null 2>&1 &
openssl s_server -quiet -accept 4434 -cert old.pem -key old.key -cert_chain chain.pem >/dev/null 2>&1 &
python3 -m http.server 4435 >/dev/null 2>&1 &
sleep 1
