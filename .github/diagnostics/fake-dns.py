# Fake resolver on port 5353x: the first label of the name picks the behaviour.
import socket, struct, threading, time
def txts(n=14): return [("%c-site-verification=" % (97+i) + "x"*40).encode() for i in range(n-1)] + [b"v=spf1 -all"]
def msg(q, tc, recs):
    e = 12
    while q[e]: e += q[e]+1
    e += 5
    body = b"".join(b"\xc0\x0c" + struct.pack(">HHIH", 16, 1, 60, len(t)+1) + bytes([len(t)]) + t for t in recs)
    return q[:2] + struct.pack(">HHHHH", 0x8180 | (0x200 if tc else 0), 1, len(recs), 0, 0) + q[12:e] + body
def mode(q): return q[13:13+q[12]].decode().lower()
t0 = time.time()
def log(*a): print("%.3f" % (time.time()-t0), *a, flush=True)
def udp():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(("127.0.0.1", 53535))
    while True:
        q, a = s.recvfrom(4096); m = mode(q); log("udp", m, "additional", q[11])
        tc = not m.startswith("notc")
        recs = [] if m.startswith("empty") else txts()[:7]
        s.sendto(msg(q, tc, recs), a)
def conn(c):
    try:
        n = struct.unpack(">H", c.recv(2))[0]; q = c.recv(n); m = mode(q); log("tcp", m)
        if "refuse" in m: c.close(); return
        if "hole" in m: time.sleep(20); return
        d = [int(x[1:]) for x in m.split("-") if x[0] == "d" and x[1:].isdigit()]
        time.sleep((d or [0])[0]/1000)
        r = msg(q, False, txts()); c.sendall(struct.pack(">H", len(r)) + r); time.sleep(5)
    except Exception as e: log("tcp error", e)
def tcp():
    s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("127.0.0.1", 53535)); s.listen(20)
    while True: threading.Thread(target=conn, args=(s.accept()[0],), daemon=True).start()
threading.Thread(target=tcp, daemon=True).start(); udp()
