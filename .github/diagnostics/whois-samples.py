import re, socket, concurrent.futures as f
def ask(server, q):
    try:
        s = socket.create_connection((server, 43), 6); s.settimeout(6); s.sendall((q + "\r\n").encode()); out = b""
        while len(out) < 65536:
            b = s.recv(8192)
            if not b: break
            out += b
        return out.decode("utf-8", "replace")
    except Exception as e: return "ERROR " + repr(e)
names = """mit.edu google.io google.us google.co google.de google.eu google.me google.it google.at google.be google.se google.dk google.ru google.co.jp google.jp google.cn google.co.kr google.ch google.es
google.gg google.im google.is google.ie google.hk google.com.hk google.co.il google.com.mx google.co.nz google.pt google.ro google.sk google.hu google.lt google.lv google.ee google.bg google.gr google.com.tr google.com.ua google.co.za google.cl google.com.pe google.com.sa google.ae google.kz google.st google.sh google.ac google.la google.vc google.gl google.lu google.li google.am google.ge google.md google.rs google.hr google.mk google.com.my google.ir google.pk google.com.vn google.cd google.ms google.sc google.gs google.tk google.so google.nu google.su google.bz google.ht google.hn google.ag google.lc google.mn google.pe
nope-not-registered-5521.edu nope-not-registered-5521.io nope-not-registered-5521.us nope-not-registered-5521.co nope-not-registered-5521.de nope-not-registered-5521.eu nope-not-registered-5521.it nope-not-registered-5521.at nope-not-registered-5521.be nope-not-registered-5521.se nope-not-registered-5521.dk nope-not-registered-5521.jp nope-not-registered-5521.ru nope-not-registered-5521.me nope-not-registered-5521.cn www.mit.edu google.jp/e google.co.jp/e nope-not-registered-5521.jp/e google.gd google.mu google.pm google.fr google.uz google.by google.tn google.com.br google.si stanford.edu educause.edu""".split()
tlds = sorted({n.split(".")[-1].split("/")[0] for n in names})
with f.ThreadPoolExecutor(8) as p: iana = dict(zip(tlds, p.map(lambda t: ask("whois.iana.org", t), tlds)))
servers = {t: (re.search(r"^whois:[ \t]+(\S+)", r, re.M) or [0, None])[1] for t, r in iana.items()}
print("=== SERVERS", servers)
by = {}
for n in names: by.setdefault(servers[n.split(".")[-1].split("/")[0]], []).append(n)
def group(kv): return [(n, ask(kv[0], ("-T dn " if n.endswith(".de") else "") + n)) for n in kv[1]] if kv[0] else [(n, "NO SERVER") for n in kv[1]]
hide = re.compile(r"@|phone|fax|street|address|postal|\btel|person|^\s*(admin|tech|billing) ?(name|city|state)", re.I)
with f.ThreadPoolExecutor(12) as p:
    for g in p.map(group, by.items()):
        for n, r in g:
            print("=== " + n, servers[n.split(".")[-1].split("/")[0]])
            print("\n".join(l[:200] for l in r.splitlines() if not hide.search(l) and not l.startswith(("%", "#"))))
