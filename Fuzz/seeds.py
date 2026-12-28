"""Writes the good replies fuzzing starts from: seeds.py <folder>. The first byte is the reader's place in Fuzz.swift."""
import json, os, struct, sys
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
o, T = sys.argv[1] + '/', root + '/Lookups/Tests/LookupsTests/'
order=['dns','record','certificate','revocation','pem','logo','service','domain','address','registries','smtp','policy','records','page','web','whois']
def w(kind,name,b): open(o+kind+'-'+name,'wb').write(bytes([order.index(kind)])+b)
import base64,re
for f in os.listdir(T+'BIMI'):
    b=open(T+'BIMI/'+f,'rb').read()
    if f.endswith('.pem'):
        w('pem',f,b)
        for i,m in enumerate(re.findall(rb'-----BEGIN CERTIFICATE-----(.*?)-----END',b,re.S)): w('certificate',f+str(i),base64.b64decode(m))
    if f.endswith('.crl'): w('revocation',f,b)
    if f.endswith('.svg'): w('logo',f,b)
n=lambda s:b''.join(bytes([len(x)])+x.encode() for x in s.split('.'))+b'\0'
def rr(t,d,name=b'\xc0\x0c'): return name+struct.pack('>HHIH',t,1,60,len(d))+d
q=n('example.com')+struct.pack('>HH',1,1)
recs={'a':rr(1,b'\1\2\3\4'),'aaaa':rr(28,b'\x20\1'+b'\0'*14),'mx':rr(15,b'\0\x0a\xc0\x0c'),'txt':rr(16,b'\6v=spf1'),'soa':rr(6,n('a.b')+n('c.d')+b'\0'*20),'caa':rr(257,b'\0\5issuele.org'),'srv':rr(33,b'\0\1\0\2\1\xbb'+n('m.example')),'cname':rr(5,b'\1w\xc0\x0c')}
for k,v in recs.items(): w('dns',k,b'\0\1\x84\0\0\1\0\1\0\1\0\0'+q+v+rr(2,b'\xc0\x0c'))
for i,s in enumerate([b'SSH-2.0-OpenSSH_9.6p1 Ubuntu-3\r\n',b'HTTP/1.1 302 Found\r\nServer: nginx/1.24.0 (Ubuntu)\r\nLocation: https://a.example/\r\nWWW-Authenticate: Basic realm="x"\r\n\r\n<title>Hi &amp; bye</title>',b'220-mail ESMTP Postfix\r\n220 ok\r\n',b'* OK [CAPABILITY] Dovecot ready.\r\n',b'+OK POP\r\n',b'\xff\xfb\1login: ',b'\x05\0\0\0\x0a8.0\0',b'RFB 003.889\n',b'\4\1\0\x20\0\0\1\0\0\0\6\0\6\x10\0\0\0\0\0\0',b'\x20\2\0\0',b'0\x0c\2\1\1\x64\7\4\0\x30\0']):
    for p in (0,5,8,18,19): w('service',f'{i}-{p}',bytes([p])+s)
w('domain','a',json.dumps({"objectClassName":"domain","status":["x"],"events":[{"eventAction":"registration","eventDate":"2020-01-02T00:00:00Z"}],"nameservers":[{"ldhName":"NS1.EXAMPLE"}],"entities":[{"roles":["registrar"],"vcardArray":["vcard",[["fn",{},"text","R"]]]}]}).encode())
w('address','a',json.dumps({"objectClassName":"ip network","startAddress":"1.0.0.0","endAddress":"1.0.0.255","name":"N","country":"US","entities":[{"roles":["registrant"],"vcardArray":["vcard",[["fn",{},"text","R"],["kind",{},"text","org"]]]}]}).encode())
w('address','asn',json.dumps({"objectClassName":"autnum","entities":[{"roles":["registrant"],"vcardArray":["vcard",[["fn",{},"text","Example Fiber, Inc."],["kind",{},"text","org"]]]}]}).encode())
w('registries','asn',b'{"services":[[["1-1876","64496-64511"],["https://r.example/"]]]}')
w('registries','a',b'{"services":[[["com"],["https://r.example/"]],[["192.0.0.0/8","2001::/16"],["https://r.example/"]]]}')
w('smtp','a',b'250-mx.example\r\n250-STARTTLS\r\n250 OK\r\n')
w('policy','a',b'version: STSv1\nmode: enforce\nmx: *.example.com\nmax_age: 86400\n')
w('records','a',b'v=spf1 include:_spf.example.com a:%{d}.x.example mx/24//64 ip4:1.2.3.0/24 ip6:::1 exists:%{i}.b.example redirect=a.example ~all\nv=DMARC1; p=quarantine; sp=none; pct=50; rua=mailto:a@b.example; psd=n\nv=DKIM1; k=rsa; t=y:s; p=MIG\nv=TLSRPTv1; rua=mailto:x@y.example\nv=STSv1; id=1\nv=BIMI1; l=https://a.example/a.svg; a=https://a.example/a.pem; lps=x')
w('page','a',b'x-powered-by: Next.js\n<!doctype html><html lang="en" data-astro-cid-x><head><meta name="generator" content="WordPress 6.5"><link rel=stylesheet href="https://cdn.example/_next/static/a.css?ver=1.2"><script src="/wp-content/plugins/woocommerce/a.js"></script><script>window.__NUXT__={}</script></head><body class="a b"><!-- built with x --></body></html>')
w('web','length',b'\xffHTTP/1.1 200 OK\r\nContent-Length: 5\r\nSet-Cookie: a=b; Path=/\r\n\r\nhello')
w('web','chunked',b'\x03HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n5;x=y\r\nhello\r\nA\r\n0123456789\r\n0\r\nA: b\r\n\r\n')
for i,s in enumerate([b'Domain Name: EXAMPLE.EDU\r\n\r\nName Servers:\r\n\tNS1.EXAMPLE.COM\r\n\r\nDomain record activated:    23-May-1985\r\nDomain expires: 31-Jul-2027\r\n',b'Registrar:\n  Name: Example\nStatus: clientHold https://icann.org/epp#clientHold\ncreated: 2004. 02. 01.\n[Expires on]  2027/05/31\nwhois: whois.example\n']): w('whois',str(i),s)
