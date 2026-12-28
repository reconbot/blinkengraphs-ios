"""Hostile servers on loopback only: servers.py <folder with cert.pem and key.pem>. The address says how each misbehaves."""
import os, socket, ssl, struct, sys, threading, time, zlib

def http(c, _):
    head = b''
    while b'\r\n\r\n' not in head:
        d = c.recv(4096)
        if not d: return
        head += d
    path = head.split()[1].decode()
    ok = b'HTTP/1.1 200 OK\r\nContent-Type: text/html\r\n'
    if path == '/endless':
        c.sendall(ok + b'\r\n')
        while True: c.sendall(b'x' * 65536)
    if path == '/drip':
        c.sendall(ok + b'\r\n')
        while True: c.sendall(b'x'); time.sleep(0.3)
    if path == '/headers':
        c.sendall(ok)
        while True: c.sendall(b'X-A: ' + b'a' * 60000 + b'\r\n')
    if path == '/line':
        c.sendall(ok + b'X-A: ')
        while True: c.sendall(b'a' * 65536)
    if path == '/chunk': c.sendall(ok + b'Transfer-Encoding: chunked\r\n\r\n7fffffffffffffff\r\nabc\r\n0\r\n\r\n')
    if path == '/length': c.sendall(ok + b'Content-Length: 9223372036854775807\r\n\r\nabc')
    if path == '/loop': c.sendall(b'HTTP/1.1 302 Found\r\nLocation: /loop\r\nContent-Length: 0\r\n\r\n')
    if path == '/bomb':
        z = zlib.compressobj(9, zlib.DEFLATED, 31)
        block = b'\0' * (1 << 20)
        c.sendall(ok + b'Content-Encoding: gzip\r\n\r\n')
        for _ in range(20000): c.sendall(z.compress(block))
    if path == '/ok': c.sendall(ok + b'Content-Length: 2\r\n\r\nhi')

def talk(c, mode):
    if mode == 2:
        while True: c.sendall(b'2' * 65536)
    if mode == 3:
        while True: c.sendall(b'2'); time.sleep(0.3)
    if mode == 4:
        while True: c.sendall(b'220-' + 'e\u0301\u0301\u202e'.encode() * 20 + b'\r\n')
    if mode == 5: c.sendall(os.urandom(20000))
    if mode == 7:
        while True: c.sendall(b'220 a\r\n'); time.sleep(0.2)

def name_server(c, mode):
    q = c.recv(4096)
    if len(q) < 14: return
    if mode == 2: c.sendall(b'\xff\xff' + q[2:4]); time.sleep(20)
    if mode == 3: c.sendall(b'\x10\x00' + os.urandom(4096))
    if mode == 4: c.sendall(b'\0\0')
    if mode == 5: c.sendall(bomb(q[2:4], 5000))
    if mode == 7: c.sendall(bomb(q[2:4], 5000)[:-7])

def bomb(id, n):
    """Thousands of records whose names are pointers to one long one."""
    name = b''.join(b'\x3f' + b'\xff' * 63 for _ in range(3)) + b'\0'
    r = id + struct.pack('>HHHHH', 0x8400, 0, n, 0, 0) + name + struct.pack('>HHIH', 2, 1, 1, 2) + b'\xc0\x0c'
    r += (b'\xc0\x0c' + struct.pack('>HHIH', 2, 1, 1, 2) + b'\xc0\x0c') * (n - 1)
    r = r[:65535]
    return struct.pack('>H', len(r)) + r

def serve(port, handler, mode, tls=None):
    s = socket.socket()
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((f'127.0.0.{mode}', port)); s.listen(64)
    def one(c):
        try: handler(tls.wrap_socket(c, server_side=True) if tls else c, mode)
        except OSError: pass
        finally: c.close()
    while True:
        c, _ = s.accept()
        threading.Thread(target=one, args=(c,), daemon=True).start()

def datagrams(mode):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind((f'127.0.0.{mode}', 53))
    while True:
        q, to = s.recvfrom(4096)
        if mode == 3: s.sendto(os.urandom(500), to)
        if mode == 4: s.sendto(b'', to)
        if mode == 5: s.sendto(bomb(q[:2], 100)[2:1400], to)

threading.Thread(target=serve, args=(8081, http, 1), daemon=True).start()
tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
tls.load_cert_chain(sys.argv[1] + '/cert.pem', sys.argv[1] + '/key.pem')
threading.Thread(target=serve, args=(8443, http, 1, tls), daemon=True).start()
for m in range(2, 8):
    for port, h in [(25, talk), (8080, talk), (21, talk), (43, talk), (53, name_server)]:
        threading.Thread(target=serve, args=(port, h, m), daemon=True).start()
    threading.Thread(target=datagrams, args=(m,), daemon=True).start()
time.sleep(600)
