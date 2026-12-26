#!/usr/bin/env python3
"""Pretends to be the ESP32 pad, to test the app from a laptop on the same Wi-Fi.

    python fake_pad.py PHONE_IP CODE [PORT]

Writes "HI" on the open note. Needs only the Python standard library.
"""
import base64, json, os, socket, struct, sys, time


def frame(text):
    data = text.encode()
    mask = os.urandom(4)
    head = bytearray([0x81])
    if len(data) < 126:
        head.append(0x80 | len(data))
    else:
        head += bytes([0x80 | 126]) + struct.pack(">H", len(data))
    return bytes(head) + mask + bytes(b ^ mask[i % 4] for i, b in enumerate(data))


def read_message(stream):
    while True:
        head = stream.read(2)
        if len(head) < 2:
            raise ConnectionError("closed by the app")
        opcode, length = head[0] & 0x0F, head[1] & 0x7F
        if length == 126:
            length = struct.unpack(">H", stream.read(2))[0]
        body = stream.read(length)
        if opcode == 1:
            return json.loads(body)
        if opcode == 8:
            raise ConnectionError("closed by the app")


def main():
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    host, code = sys.argv[1], sys.argv[2]
    port = int(sys.argv[3]) if len(sys.argv) > 3 else 8765
    sock = socket.create_connection((host, port), timeout=15)
    key = base64.b64encode(os.urandom(16)).decode()
    sock.sendall((f"GET /device HTTP/1.1\r\nHost: {host}:{port}\r\n"
                  "Upgrade: websocket\r\nConnection: Upgrade\r\n"
                  f"Sec-WebSocket-Key: {key}\r\n"
                  "Sec-WebSocket-Version: 13\r\n\r\n").encode())
    stream = sock.makefile("rb")
    if b"101" not in stream.readline():
        sys.exit("The server did not accept the WebSocket connection.")
    while stream.readline() not in (b"\r\n", b""):
        pass

    def send(**message):
        sock.sendall(frame(json.dumps(message)))

    send(type="hello", device_id="FAKE-PAD", protocol=1, code=code,
         width=16, height=10)
    reply = read_message(stream)
    print(reply)
    if reply.get("type") != "pair_ok":
        sys.exit(1)

    start = time.monotonic()
    letters = [
        ((0.20, 0.25), (0.20, 0.65)), ((0.38, 0.25), (0.38, 0.65)),
        ((0.20, 0.45), (0.38, 0.45)),                      # H
        ((0.55, 0.25), (0.55, 0.65)),                      # I
    ]
    for (x0, y0), (x1, y1) in letters:
        for i in range(31):
            f = i / 30
            send(type="stroke_start" if i == 0 else "point",
                 x=x0 + (x1 - x0) * f, y=y0 + (y1 - y0) * f,
                 t_ms=int((time.monotonic() - start) * 1000), pressure=0.6)
            time.sleep(0.01)
        send(type="stroke_end")
        time.sleep(0.25)
    print("Done. Look for HI on the open note.")
    sock.close()


if __name__ == "__main__":
    main()
