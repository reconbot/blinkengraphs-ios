set -u
mkdir -p /tmp/l /tmp/www; cd /tmp/www; python3 -m http.server 8099 >/tmp/hits 2>&1 & S=$!
for d in amazon.com cnn.com paypal.com ebay.com linkedin.com zoom.us apple.com google.com chase.com bankofamerica.com wellsfargo.com microsoft.com github.com stripe.com shopify.com mailchimp.com valimail.com digicert.com entrust.com redsift.com groupon.com target.com walmart.com att.com uber.com airbnb.com spotify.com netflix.com nytimes.com figma.com; do (
 u=$(dig +short TXT default._bimi.$d @1.1.1.1 | tr -d '" ' | grep -o 'l=[^;]*' | head -1 | cut -c3-)
 [ -n "$u" ] && curl -sfL --compressed -m 10 "$u" -o /tmp/l/$d.svg; f=/tmp/l/$d.svg
 [ -f $f ] && [ "$(head -c2 $f | xxd -p)" = 1f8b ] && gunzip -c $f > $f.x && mv $f.x $f ) & P="${P:-} $!"; done; wait $P
cat > /tmp/l/zz-hostile.svg <<'X'
<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 9 9"><style>@import url(http://127.0.0.1:8099/css);</style><rect id="r" width="9" height="9" fill="green"/><image xlink:href="http://127.0.0.1:8099/image" width="9" height="9"/><script>document.getElementById("r").setAttribute("fill","red");fetch("http://127.0.0.1:8099/script")</script></svg>
X
curl -s -o /dev/null http://127.0.0.1:8099/control
swiftc "$GITHUB_WORKSPACE/.github/diagnostics/logo/main.swift" -o /tmp/logo && /tmp/logo /tmp/l/*.svg
echo HITS; cat /tmp/hits; kill $S
echo SHEET; base64 -i /tmp/sheet.jpg | fold -w 200; echo ENDSHEET
