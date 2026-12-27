# Forwards to 1.1.1.1 over TCP, but answers TXT cut to 512 bytes and unmarked.
import socket, struct
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(("127.0.0.1", 53535))
def real(q):
    c = socket.create_connection(("1.1.1.1", 53), 3); c.sendall(struct.pack(">H", len(q)) + q)
    f = c.makefile("rb"); n = struct.unpack(">H", f.read(2))[0]; return f.read(n)
while True:
    q, a = s.recvfrom(4096)
    try:
        r = bytearray(real(q)); e = 12
        while q[e]: e += q[e] + 1
        t = struct.unpack(">H", q[e+1:e+3])[0]; e += 5
        if t == 16:
            n = struct.unpack(">H", r[6:8])[0]; at = e; keep = 0
            for _ in range(n):
                nx = at + 12 + struct.unpack(">H", r[at+10:at+12])[0]
                if nx > 512: break
                at = nx; keep += 1
            print("TXT", bytes(q[12:e-5]), "cut", n, "to", keep, flush=True)
            r = r[:at]; r[6:12] = struct.pack(">HHH", keep, 0, 0)
        s.sendto(bytes(r), a)
    except Exception as x: print("error", x, flush=True)
