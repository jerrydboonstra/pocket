"""Serve one signed shortcut on a local, private address. Only pocket shortcut make --send starts this."""

import hmac
import ipaddress
import os
from pathlib import Path
import re
import secrets
import selectors
import socket
import sys
import time
from urllib.parse import quote, unquote


PRIVATE = tuple(ipaddress.ip_network(net) for net in (
    "127.0.0.0/8", "::1", "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16",
    "100.64.0.0/10", "fc00::/7",
))
MAX_SECONDS = 900
MAX_CLIENTS = 32
MAX_HEADERS = 8192
READ = selectors.EVENT_READ
WRITE = selectors.EVENT_WRITE


class AddressError(Exception):
    pass


def allowed(ip):
    return any(ip in net for net in PRIVATE)


def bind_address(address, expected=None):
    """Check all answers before binding any. Bind in resolver order, but allow that order to change."""
    if not re.fullmatch(r"[A-Za-z0-9_.:-]+", address):
        raise AddressError("give a private address or name")
    try:
        answers = socket.getaddrinfo(address, 0, type=socket.SOCK_STREAM)
    except (OSError, UnicodeError):
        raise AddressError("cannot resolve this address") from None
    addresses = []
    for family, _, _, _, target in answers:
        ip = ipaddress.ip_address(target[0])
        if not allowed(ip) or (family == socket.AF_INET6 and target[3]):
            raise AddressError("outside the allowed private ranges")
        if ip not in addresses:
            addresses.append(ip)
    if not addresses:
        raise AddressError("no addresses found")
    resolved = ",".join(map(str, addresses))
    if expected is not None and set(resolved.split(",")) != set(expected.split(",")):
        raise AddressError("the addresses changed while signing")
    first = None
    try:
        for ip in addresses:
            with socket.socket(socket.AF_INET6 if ip.version == 6 else socket.AF_INET) as sock:
                if ip.version == 6:
                    sock.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 1)
                sock.bind((str(ip), 0))
                if first is None:
                    first = sock.dup()
    except OSError:
        if first is not None:
            first.close()
        raise AddressError("not an address of this computer") from None
    return first, resolved


def send_limit(value):
    if re.fullmatch(r"[1-9][0-9]{0,2}", value) and int(value) <= MAX_SECONDS:
        return int(value)
    return MAX_SECONDS


def elapsed():
    # Both clocks count time asleep. A wall-clock adjustment can't extend the link.
    return time.clock_gettime(getattr(time, "CLOCK_BOOTTIME", time.CLOCK_MONOTONIC))


def response_headers(name, size):
    filename = quote(name + ".shortcut", safe="")
    return (f"HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\n"
            f"Content-Disposition: attachment; filename*=UTF-8''{filename}\r\n"
            f"Content-Length: {size}\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n").encode("ascii")


def error_reply(status):
    allow = "Allow: GET\r\n" if status == 405 else ""
    reason = {400: "Bad Request", 404: "Not Found", 405: "Method Not Allowed"}[status]
    return (f"HTTP/1.1 {status} {reason}\r\n{allow}Content-Length: 0\r\n"
            "Cache-Control: no-store\r\nConnection: close\r\n\r\n").encode("ascii")


def request_status(headers, path):
    """Only an exact GET of the issued path can receive bytes. Ignore Range and send the whole file."""
    line = headers.split(b"\r\n", 1)[0]
    match = re.fullmatch(rb"([!#$%&'*+.^_`|~0-9A-Za-z-]+) ([^ \x00-\x1f\x7f]+) HTTP/1\.[01]", line)
    if not match:
        return 400
    method, target = match.groups()
    if method != b"GET":
        return 405
    if not hmac.compare_digest(target, path):
        return 404
    return 200


class Client:
    def __init__(self, sock, now):
        self.sock = sock
        self.header_deadline = now + 10
        self.headers = bytearray()
        self.reply = None
        self.offset = 0
        self.confirm_by = None
        self.drain_by = None

    def read_request(self, path):
        data = self.sock.recv(MAX_HEADERS + 1 - len(self.headers))
        if not data:
            return 400
        self.headers.extend(data)
        if self.headers[0] < 32 or len(self.headers) > MAX_HEADERS:
            return 400
        if b"\r\n\r\n" in self.headers:
            return request_status(self.headers, path)
        return None

    def write(self):
        self.offset += self.sock.send(self.reply[self.offset:self.offset + 65536])
        return self.offset == len(self.reply)

    def drain_error(self, now):
        # Let the client read the error before we close a socket with unread request bytes.
        if self.drain_by is None:
            self.sock.shutdown(socket.SHUT_WR)
            self.drain_by = now + 0.5
        return not self.sock.recv(8192)


def finished(client, now):
    """After the last byte, a clean end or five seconds of silence counts. A reset releases the other downloads."""
    try:
        if client.confirm_by is None:
            client.sock.shutdown(socket.SHUT_WR)
            client.confirm_by = now + 5
        if not client.sock.recv(1024):
            return True
    except BlockingIOError:
        pass
    except OSError:
        return False
    return True if now >= client.confirm_by else None


def serve(listener, data, path, parent, limit, clock=elapsed):
    """One event loop. Pause other transfers only while the first complete write is being checked."""
    wanted = path.encode("ascii")
    name = path.rsplit("/", 1)[-1][:-len(".shortcut")]
    answer = memoryview(response_headers(unquote(name), len(data)) + data)
    clients = {}
    candidate = None
    listener.setblocking(False)
    with selectors.DefaultSelector() as selector:
        selector.register(listener, READ)

        def close(client):
            if client.sock in selector.get_map():
                selector.unregister(client.sock)
            del clients[client.sock]
            client.sock.close()

        def pause_others():
            for other in clients.values():
                if other is not candidate and other.reply is answer:
                    selector.unregister(other.sock)

        def accept_client(now):
            try:
                sock, _ = listener.accept()
            except OSError:
                return
            if len(clients) >= MAX_CLIENTS:
                idle = next((c for c in clients.values() if c.reply is None), None)
                if idle is None:
                    sock.close()
                    return
                close(idle)
            sock.setblocking(False)
            client = Client(sock, now)
            clients[sock] = client
            selector.register(sock, READ, client)

        def resolve_candidate(now):
            nonlocal candidate
            result = finished(candidate, now)
            if result is None:
                return False
            close(candidate)
            candidate = None
            if result:
                selector.unregister(listener)
                listener.close()
                for other in clients.values():
                    if not other.offset:
                        try:
                            other.sock.send(error_reply(404))
                        except OSError:
                            pass
                return True
            for other in clients.values():
                if other.reply is answer:
                    selector.register(other.sock, WRITE, other)
            return False

        deadline = clock() + min(MAX_SECONDS, limit)
        try:
            while os.getppid() == parent:
                now = clock()
                if now >= deadline:
                    return 4
                if candidate is not None and now >= candidate.confirm_by and resolve_candidate(now):
                    return 0
                for client in list(clients.values()):
                    if client.reply is None and now >= client.header_deadline:
                        close(client)
                    elif client.drain_by is not None and now >= client.drain_by:
                        close(client)
                events = selector.select(min(0.5, deadline - now))
                # Take waiting connections before a completed transfer closes the listener.
                for key, _ in sorted(events, key=lambda event: event[0].data is not None):
                    now = clock()
                    if now >= deadline:
                        return 4
                    client = key.data
                    if client is None:
                        accept_client(now)
                    elif client.sock not in clients:
                        continue  # an idle connection just displaced by a new one
                    elif client is candidate:
                        if resolve_candidate(now):
                            return 0
                    elif client.reply is answer and candidate is not None:
                        continue  # a writable event queued before the pause
                    else:
                        try:
                            if client.drain_by is not None:
                                if client.drain_error(now):
                                    close(client)
                            elif client.reply is None:
                                status = client.read_request(wanted)
                                if status is None:
                                    continue
                                client.reply = answer if status == 200 else memoryview(error_reply(status))
                                if status == 200 and candidate is not None:
                                    selector.unregister(client.sock)
                                else:
                                    selector.modify(client.sock, WRITE, client)
                            elif client.write():
                                if client.reply is answer:
                                    candidate = client
                                    selector.modify(client.sock, READ, client)
                                    pause_others()
                                    if resolve_candidate(now):
                                        return 0
                                else:
                                    selector.modify(client.sock, READ, client)
                                    if client.drain_error(now):
                                        close(client)
                        except BlockingIOError:
                            continue
                        except OSError:
                            close(client)
            return 1
        finally:
            for client in list(clients.values()):
                close(client)


def main(args):
    if len(args) == 2 and args[0] == "--check":
        sock, resolved = bind_address(args[1])
        sock.close()
        print(resolved)
        return 0
    mode, address, expected, source, name, parent, limit = args
    if mode != "--serve":
        return 1
    data = Path(source).read_bytes()
    sock, _ = bind_address(address, expected)
    with sock:
        sock.listen(MAX_CLIENTS)
        host = f"[{address}]" if ":" in address else address
        path = "/" + secrets.token_hex(16) + "/" + quote(name + ".shortcut", safe="")
        print(f"ready http://{host}:{sock.getsockname()[1]}{path}", flush=True)
        sys.stdout.close()
        return serve(sock, data, path, int(parent), send_limit(limit))


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv[1:]))
    except AddressError as exc:
        print(f"send_address: {exc}", file=sys.stderr)
        sys.exit(2)
    except Exception as exc:
        print(type(exc).__name__, file=sys.stderr)
        sys.exit(1)
