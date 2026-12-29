#!/usr/bin/env bash
# Delivery through the real shortcut command, with loopback sockets, scratch files and stand-ins for signing and pushing.
# Run with: bash tests/unit-shortcut-send.sh
set -u
root=$(cd "$(dirname "$0")/.." && pwd)
python3 -I - "$root" <<'PY'
import hashlib
import http.client
import importlib.util
import os
from pathlib import Path
import re
import select
import shutil
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch
from urllib.parse import urlsplit

ROOT = Path(sys.argv[1])
sys.dont_write_bytecode = True
HELPER = ROOT / "lib/send.py"
BASH = os.environ.get("POCKET_TEST_BASH") or shutil.which("bash")
BIG = 12 * 1024 * 1024
GET = b"GET %s HTTP/1.1\r\nHost: localhost\r\n\r\n"

# Fail closed even if a mutant would bind to a wildcard or a non-local address.
GUARD = """
import errno, ipaddress, socket
real_bind = socket.socket.bind
def loopback_only(sock, address):
    if not ipaddress.ip_address(address[0]).is_loopback:
        raise OSError(errno.EADDRNOTAVAIL, "the test must bind loopback only")
    return real_bind(sock, address)
socket.socket.bind = loopback_only
"""


def executable(path, source):
    path.write_text("#!" + sys.executable + "\n" + source)
    path.chmod(0o700)


def load_helper():
    if not HELPER.is_file():
        raise AssertionError("lib/send.py is missing")
    spec = importlib.util.spec_from_file_location("send", HELPER)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class Delivery(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="pocket-send-")
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.config = self.home / ".config/pocket"
        self.config.mkdir(parents=True)
        (self.config / "hosts").write_text("desk desk.example.test alice\n")
        self.state = self.home / "state"
        self.out = self.state / "shortcut"
        self.tools = self.home / "tools"
        self.tools.mkdir()
        self.env = dict(HOME=str(self.home), PATH=str(self.tools) + ":" + os.environ["PATH"],
                        POCKET_STATE_DIR=str(self.state), POCKET_SEND_LIMIT="12", POCKET_NOTIFY_LIMIT="3")
        self.env["POCKET_NOTIFY_SSH"] = str(self.tools / "ssh")
        self.configure()
        executable(self.tools / "shortcuts", """
import os, pathlib, sys, time
args = sys.argv
src = pathlib.Path(args[args.index("--input")+1])
dst = pathlib.Path(args[args.index("--output")+1])
home = pathlib.Path(os.environ["HOME"])
name = os.environ.get("SIGN_NAME", "signed")
(home / (name + ".sign")).write_text(str(dst))
data = name.encode() + src.read_bytes()
if "LARGE" in os.environ:
    data = b"x" * int(os.environ["LARGE"])
dst.write_bytes(data)
if "BARRIER" in os.environ:
    (home / (name + ".ready")).touch()
    until = time.monotonic() + 5
    while len(list(home.glob("*.ready"))) < 2:
        if time.monotonic() > until:
            sys.exit(1)
        time.sleep(0.01)
""")
        executable(self.tools / "ssh", """
import hashlib, os, pathlib, sys, time
home = pathlib.Path(os.environ["HOME"])
title, message, priority, url, label = sys.stdin.read().splitlines()
assert priority == "0" and url.startswith("http://") and url not in message
assert "My Herd" in title and label
assert url not in sys.argv[-1]
assert message == "Open the link and tap Add Shortcut. If your phone downloads the file instead, open it from Files."
(home / "push").write_text(hashlib.sha256(url.encode()).hexdigest())
if os.environ.get("SENDER") in ("fail", "cut"):
    prefix = "x" * 150 if os.environ["SENDER"] == "cut" else ""
    print(prefix + url + " " + url.split("/")[-2], file=sys.stderr)
    sys.exit(1)
if os.environ.get("SENDER") == "slow":
    time.sleep(10)
if os.environ.get("SENDER") == "off":
    print("pocket: push: push_backend=none, nothing sent", file=sys.stderr)
""")
        for tool in ("curl", "open"):
            executable(self.tools / tool, "raise SystemExit('unexpected real tool')\n")
        self.hook()

    def hook(self, extra=""):
        # Run the real isolated Python entry point. Only the server gains the socket guard and optional faults.
        executable(self.tools / "python3", """
import os, runpy, sys
if sys.argv[1:2] != ["-I"] or not sys.argv[2].endswith("/send.py"):
    os.execv(sys.executable, [sys.executable] + sys.argv[1:])
sys.argv = sys.argv[2:]
""" + GUARD + extra + """
runpy.run_path(sys.argv[0], run_name="__main__")
""")

    def configure(self, address="127.0.0.1", settings=""):
        path = self.config / "config"
        path.write_text("shortcut_name=My Herd\n" + ("send_address=" + address + "\n" if address else "") + settings)
        path.chmod(0o600)

    def start(self, *args, **env):
        cmd = [BASH, str(ROOT / "bin/pocket"), "shortcut", "make", *args, "--send"]
        child = subprocess.Popen(cmd, env=dict(self.env, **env), stdin=subprocess.DEVNULL, bufsize=0,
                                 stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=True)
        self.addCleanup(self.stop, child)
        return child

    def stop(self, child):
        # Only this test's own session, including a server left by a broken cleanup trap.
        deadline = time.monotonic() + 6
        while True:
            try:
                os.killpg(child.pid, signal.SIGKILL)
            except ProcessLookupError:
                break
            except PermissionError:
                # macOS can return EPERM while an exited process waits to be reaped.
                pass
            child.poll()
            if time.monotonic() >= deadline:
                self.fail(f"cleanup: process group {child.pid} still exists after 6 seconds of SIGKILL attempts")
            time.sleep(0.02)
        child.communicate(timeout=5)

    def finish(self, child, code, timeout=8):
        out, err = child.communicate(timeout=timeout)
        self.assertEqual(child.returncode, code, err.decode(errors="replace"))
        return out.decode(), err.decode()

    def link(self, child, name="My%20Herd"):
        lines = []
        until = time.monotonic() + 8
        while time.monotonic() < until:
            if not select.select([child.stdout], [], [], max(0, until - time.monotonic()))[0]:
                break
            line = child.stdout.readline().decode()
            if not line:
                break
            lines.append(line)
            match = re.search(r"http://(?:127\.0\.0\.1|localhost|\[::1\]):[0-9]+/[0-9a-f]{32}/" + name + r"\.shortcut", line)
            if match:
                prior = "".join(lines)
                self.assertLess(prior.index("AirDrop"), prior.index("open in Finder:"))
                self.assertLess(prior.index("open in Finder:"), prior.index(match.group()))
                if name not in ("Attach", "Lob"):   # only the approval shortcut has a first menu
                    self.assertLess(prior.index("First menu:"), prior.index("AirDrop"))
                self.assertEqual(prior.count(match.group()), 1)
                return urlsplit(match.group())
        if child.poll() is not None:
            self.fail("missing download link: " + child.stderr.read().decode())
        self.fail("no link before timeout")

    def connect(self, link):
        sock = socket.create_connection((link.hostname, link.port), timeout=7)
        self.addCleanup(sock.close)
        return sock

    def closed(self, link):
        until = time.monotonic() + 6
        while time.monotonic() < until:
            try:
                with socket.create_connection((link.hostname, link.port), timeout=0.2):
                    pass
            except ConnectionRefusedError:
                return
            time.sleep(0.05)
        self.fail("listener survived the command")

    def request(self, link, method="GET", path=None, headers=None):
        conn = http.client.HTTPConnection(link.hostname, link.port, timeout=5)
        self.addCleanup(conn.close)
        conn.request(method, path or link.path, headers=headers or {})
        response = conn.getresponse()
        body = response.read()
        conn.close()
        return response, body

    def download(self, link, name="My Herd"):
        response, body = self.request(link)
        self.assertEqual(response.status, 200)
        self.assertEqual(body, (self.out / (name + ".shortcut")).read_bytes())
        self.assertEqual(response.getheader("Connection"), "close")
        self.assertEqual(response.getheader("Cache-Control"), "no-store")
        self.assertEqual(int(response.getheader("Content-Length")), len(body))
        self.assertIn("attachment", response.getheader("Content-Disposition"))
        self.assertEqual(response.getheader("Content-Type"), "application/octet-stream")

    def test_signed_bytes_and_stop(self):
        child = self.start()
        link = self.link(child)
        self.assertEqual(link.hostname, "127.0.0.1")
        self.assertFalse((self.state / "run").exists())
        self.download(link)
        out, err = self.finish(child, 0)
        self.assertIn("downloaded", out.lower())
        self.assertIn("loopback", err.lower())
        self.assertIn("15 minutes", out)
        self.assertIn("Open the link and tap Add Shortcut. If your phone downloads the file instead, "
                      "open it from Files.", out)
        self.assertIn("nothing sent", err.lower())
        self.closed(link)
        self.assertFalse(list(self.out.glob("new.*")))

    def test_attach_and_localhost(self):
        self.configure("localhost")
        (self.config / "hosts").unlink()
        child = self.start("attach")
        link = self.link(child, "Attach")
        self.assertEqual(link.hostname, "localhost")
        self.download(link, "Attach")
        self.finish(child, 0)
        self.closed(link)

    def test_lob(self):
        self.configure("localhost")
        child = self.start("lob")
        link = self.link(child, "Lob")
        self.download(link, "Lob")
        self.finish(child, 0)
        self.closed(link)

    def test_ipv6(self):
        with socket.socket(socket.AF_INET6) as sock:
            try:
                sock.bind(("::1", 0))
            except OSError:
                self.skipTest("no IPv6 loopback")
        self.configure("::1")
        child = self.start()
        link = self.link(child)
        self.assertEqual(link.hostname, "::1")
        self.download(link)
        self.finish(child, 0)

    def test_bad_address_before_signing(self):
        for address in ("", "0.0.0.0", "::", "8.8.8.8", "::ffff:8.8.8.8", "169.254.1.1", "fe80::1",
                        "192.0.2.1", "100.128.0.1", "10.199.201.202", "127.0.0.1/path",
                        "desk..example", "a" * 64 + ".example"):
            with self.subTest(address=address):
                self.configure(address)
                out, err = self.finish(self.start(), 2)
                self.assertIn("send_address", err)
                self.assertNotIn("unknown key", err)
                self.assertNotIn("http://", out)
                self.assertFalse(self.state.exists())
                self.assertFalse((self.home / "signed.sign").exists())
                if address in ("8.8.8.8", "169.254.1.1", "fe80::1", "::ffff:8.8.8.8"):
                    self.assertIn("range", err.lower())
                if address == "10.199.201.202":
                    self.assertIn("this computer", err.lower())

    def test_resolved_addresses(self):
        import ipaddress
        send = load_helper()
        # A mixed answer must fail before any bind, even if its first address is allowed.
        def records(*addresses):
            return [(socket.AF_INET, socket.SOCK_STREAM, 6, "", (addr, 0)) for addr in addresses]
        with patch.object(socket, "getaddrinfo", return_value=records("127.0.0.1", "8.8.8.8")), \
                patch.object(socket.socket, "bind", side_effect=AssertionError("bound before checking ranges")):
            with self.assertRaises(send.AddressError):
                send.bind_address("desk")
        with patch.object(socket, "getaddrinfo", return_value=records("127.0.0.1", "127.0.0.2")):
            with patch.object(socket.socket, "bind", side_effect=[None, OSError("not local")]) as bind:
                with self.assertRaises(send.AddressError):
                    send.bind_address("desk")
                self.assertEqual(bind.call_count, 2)
            with self.assertRaises(send.AddressError):
                send.bind_address("desk", "127.0.0.1")
            with self.assertRaises(send.AddressError):
                send.bind_address("desk", "127.0.0.1,127.0.0.3")
            # The answer order may change between preflight and signing.
            with patch.object(socket.socket, "bind") as bind:
                listener, resolved = send.bind_address("desk", "127.0.0.2,127.0.0.1")
                with listener:
                    self.assertEqual(resolved, "127.0.0.1,127.0.0.2")
                    self.assertEqual(bind.call_count, 2)
        for address in ("127.0.0.1", "::1", "10.0.0.1", "172.31.255.254", "192.168.1.1", "100.64.0.1", "fc00::1", "fd00::1"):
            self.assertTrue(send.allowed(ipaddress.ip_address(address)), address)
        for address in ("172.32.0.1", "100.63.255.255", "100.128.0.1", "::ffff:127.0.0.1", "fe80::1", "0.0.0.0", "::"):
            self.assertFalse(send.allowed(ipaddress.ip_address(address)), address)

    def test_paths_and_methods(self):
        child = self.start()
        link = self.link(child)
        token = link.path.split("/")[1]
        wrong = ("0" if token[0] != "0" else "1") + token[1:]
        for path in ("/", "/other", link.path.replace(token, wrong), link.path + "?x=1",
                     "/../" + link.path[1:], link.geturl(), link.path.replace("%20", "+")):
            response, body = self.request(link, path=path)
            self.assertEqual(response.status, 404)
            self.assertNotIn(b"signed", body)
        for method in ("HEAD", "POST", "PUT", "DELETE", "OPTIONS"):
            response, body = self.request(link, method, "/other")
            self.assertEqual(response.status, 405)
            self.assertEqual(response.getheader("Allow"), "GET")
            self.assertNotIn(b"signed", body)
        response, body = self.request(link, headers={"Range": "bytes=0-1"})
        self.assertEqual(response.status, 200)
        self.assertEqual(body, (self.out / "My Herd.shortcut").read_bytes())
        self.finish(child, 0)
        self.closed(link)

    def test_idle_and_tls(self):
        child = self.start()
        link = self.link(child)
        idle = self.connect(link)
        idle.sendall(b"GET / HTTP/1.1\r\n")
        tls = self.connect(link)
        tls.sendall(b"\x16\x03\x01\x00\x04\x01\x00\x00\x00")
        self.assertIn(b" 400 ", tls.recv(1024))
        oversized = self.connect(link)
        oversized.sendall(b"GET / HTTP/1.1\r\nX: " + b"x" * 8192 + b"\r\n\r\n")
        self.assertIn(b" 400 ", oversized.recv(1024))
        self.download(link)
        self.finish(child, 0)
        self.closed(link)

    def test_idle_limit(self):
        child = self.start()
        link = self.link(child)
        for _ in range(40):
            self.connect(link)
        self.download(link)
        self.finish(child, 0, timeout=8)
        self.closed(link)

    def test_waiting_request_loses(self):
        child = self.start()
        link = self.link(child)
        winner = self.connect(link)
        winner.sendall(GET % link.path.encode())
        response = http.client.HTTPResponse(winner)
        response.begin()
        self.assertEqual(response.status, 200)
        self.assertEqual(response.read(), (self.out / "My Herd.shortcut").read_bytes())
        self.assertEqual(winner.recv(1), b"")
        waiting = self.connect(link)
        waiting.sendall(GET % link.path.encode())
        winner.close()
        self.assertIn(b" 404 ", waiting.recv(1024))
        self.finish(child, 0)
        self.closed(link)

    def test_stalled_peer_does_not_block_a_second_download(self):
        child = self.start(LARGE=str(BIG))
        link = self.link(child)
        slow = self.connect(link)
        slow.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 4096)
        slow.sendall(GET % link.path.encode())
        self.assertIn(b" 200 ", slow.recv(4096))
        self.download(link)
        self.finish(child, 0)
        self.closed(link)

    def deadline_refused(self, child, link, mode, printed):
        elapsed = time.monotonic() - printed
        try:
            _, stderr = child.communicate(timeout=12)
        except subprocess.TimeoutExpired as exc:
            stderr = exc.stderr or b""
        reason = stderr.decode(errors="replace").replace(link.path.split("/")[1], "[redacted]")
        self.fail(f"{mode} connection refused {elapsed:.3f} s after the link was printed; "
                  f"child exit {child.poll()}, stderr: {reason!r}")

    def test_deadline(self):
        # The test runner can pause the harness for up to 3 s while the server's clock keeps running.
        for mode, limit in (("none", "2"), ("stall", "5"), ("break", "5"), ("wrong", "12")):
            with self.subTest(mode=mode):
                child = self.start(POCKET_SEND_LIMIT=limit, LARGE=str(BIG))
                link = self.link(child)
                printed = time.monotonic()
                try:
                    if mode in ("stall", "break"):
                        sock = self.connect(link)
                        sock.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 4096)
                        sock.sendall(GET % link.path.encode())
                        self.assertIn(b" 200 ", sock.recv(4096))
                        if mode == "break":
                            sock.close()
                    if mode == "wrong":
                        # A request at 6 s must leave the 12 s deadline in place, not move it to 18 s.
                        time.sleep(6)
                        response, _ = self.request(link, path="/wrong")
                        self.assertEqual(response.status, 404)
                except ConnectionRefusedError:
                    self.deadline_refused(child, link, mode, printed)
                out, err = self.finish(child, 1, timeout=9.5 if mode == "wrong" else 12)
                self.assertIn("time", (out + err).lower())
                self.closed(link)

    def test_limit_and_sleep(self):
        send = load_helper()
        with patch.object(time, "clock_gettime", return_value=123) as read_clock:
            self.assertEqual(send.elapsed(), 123)
            read_clock.assert_called_once_with(getattr(time, "CLOCK_BOOTTIME", time.CLOCK_MONOTONIC))
        for value in ("901", "0", "abc", "-1", "999999999999999999"):
            self.assertEqual(send.send_limit(value), 900)
        self.assertEqual(send.send_limit("1"), 1)
        with socket.socket() as listener:
            listener.bind(("127.0.0.1", 0))
            listener.listen()
            clock = iter((10, 911, 911))
            # In this in-process call the server's parent is the test process's parent.
            self.assertEqual(send.serve(listener, b"data", "/file", os.getppid(), 900, lambda: next(clock)), 4)
        self.hook("""
if sys.argv[1] == "--serve":
    from pathlib import Path
    (Path(os.environ["HOME"]) / "limit").write_text(sys.argv[-1])
    sys.exit(1)
""")
        for value in ("901", "0", "abc"):
            with self.subTest(value=value):
                self.finish(self.start(POCKET_SEND_LIMIT=value), 1)
                self.assertEqual((self.home / "limit").read_text(), "900")
                (self.home / "limit").unlink()

    def test_aborted_accept(self):
        send = load_helper()

        class Listener(socket.socket):
            attempted = False

            def accept(self):
                self.attempted = True
                raise ConnectionAbortedError("request withdrawn before accept")

        with Listener() as listener, socket.socket() as peer:
            listener.bind(("127.0.0.1", 0))
            listener.listen()
            peer.connect(listener.getsockname())
            # The pending peer makes the listener readable. Advance past the limit after accept.
            clock = iter((10, 10, 10, 911))
            self.assertEqual(send.serve(listener, b"data", "/file", os.getppid(), 900, lambda: next(clock)), 4)
            self.assertTrue(listener.attempted)

    def test_finish_rule(self):
        # The phone trial can change this rule alone. A reset after the final byte is different from silence.
        for reset in (True, False):
            with self.subTest(reset=reset):
                child = self.start()
                link = self.link(child)
                peer = self.connect(link)
                peer.sendall(GET % link.path.encode())
                response = http.client.HTTPResponse(peer)
                response.begin()
                self.assertEqual(response.read(), (self.out / "My Herd.shortcut").read_bytes())
                self.assertEqual(peer.recv(1), b"")
                if reset:
                    peer.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
                    peer.close()
                    self.download(link)
                self.finish(child, 0)
                self.closed(link)

    def test_signing_race(self):
        first = self.start(SIGN_NAME="first", BARRIER="yes")
        second = self.start(SIGN_NAME="second", BARRIER="yes")
        links = [self.link(first), self.link(second)]
        self.assertNotEqual(links[0].path, links[1].path)
        for name, child, link in zip(("first", "second"), (first, second), links):
            dst = Path((self.home / (name + ".sign")).read_text())
            self.assertNotEqual(dst, self.out / "My Herd.shortcut")
            self.assertTrue(dst.parent.name.startswith("new."))
            self.assertTrue(self.request(link)[1].startswith(name.encode() + b"bplist00"))
            self.finish(child, 0)
        self.assertFalse(list(self.out.glob("new.*")))

    def test_server_dies_before_ready(self):
        self.hook("""
if sys.argv[1] == "--serve":
    os.kill(os.getpid(), 9)
""")
        out, err = self.finish(self.start(), 1, timeout=6)
        self.assertIn("AirDrop", out)
        self.assertTrue((self.out / "My Herd.shortcut").is_file())
        self.assertNotIn("http://", out)
        self.assertTrue(err)
        self.assertFalse(list(self.out.glob("new.*")))

    def test_second_address_check(self):
        self.hook("""
if sys.argv[1] == "--serve":
    socket.getaddrinfo = lambda *a, **kw: [(socket.AF_INET, socket.SOCK_STREAM, 6, "", ("127.0.0.2", 0))]
""")
        out, err = self.finish(self.start(), 2)
        self.assertIn("send_address", err)
        self.assertNotIn("http://", out)
        self.assertIn("AirDrop", out)
        self.assertTrue((self.out / "My Herd.shortcut").is_file())

    def test_plain_make_never_starts_send(self):
        self.hook("""
raise SystemExit("unexpected call to send.py")
""")
        plain = [BASH, str(ROOT / "bin/pocket"), "shortcut", "make"]
        result = subprocess.run(plain, env=self.env, capture_output=True, timeout=6)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn(b"http://", result.stdout)

    def test_signing_failure_never_starts_send(self):
        executable(self.tools / "shortcuts", "raise SystemExit(1)\n")
        self.hook("""
if sys.argv[1] == "--serve":
    from pathlib import Path
    (Path(os.environ["HOME"]) / "served").touch()
    sys.exit(1)
""")
        out, err = self.finish(self.start(), 1)
        self.assertIn("signing failed", err)
        self.assertNotIn("http://", out)
        self.assertFalse((self.home / "served").exists())

    def test_stop(self):
        for sig, code in ((signal.SIGINT, 130), (signal.SIGTERM, 143), (signal.SIGHUP, 129), (signal.SIGKILL, -9)):
            with self.subTest(sig=sig):
                child = self.start()
                link = self.link(child)
                if sig == signal.SIGKILL:
                    child.kill()
                else:
                    os.killpg(child.pid, sig)
                self.finish(child, code, timeout=8)
                self.closed(link)
                if sig != signal.SIGKILL:
                    self.assertFalse(list(self.out.glob("new.*")))

    def test_push(self):
        for mode, sender, sent in (("command", "", True), ("command", "fail", False), ("command", "cut", False),
                                   ("pushover", "", True), ("pushover", "off", False)):
            with self.subTest(mode=mode, sender=sender):
                if (self.home / "push").exists():
                    (self.home / "push").unlink()
                self.configure(settings="notify=" + mode + "\nnotify_host=desk\nnotify_command=/bin/false\npush_backend=none\n")
                child = self.start(SENDER=sender)
                link = self.link(child)
                self.download(link)
                out, err = self.finish(child, 0)
                self.assertEqual((self.home / "push").read_text(), hashlib.sha256(link.geturl().encode()).hexdigest())
                self.assertEqual("nothing sent" in err.lower(), not sent)
                token = link.path.split("/")[1]
                self.assertFalse(token[:8] in err, "sender disclosed the token")
                self.assertFalse(token in out, "link printed more than once")
                self.assertFalse((self.state / "run").exists())
                for path in self.state.rglob("*"):
                    if path.is_file():
                        self.assertFalse(token.encode() in path.read_bytes(), "token in a state file")
        self.configure(settings="notify=pushover\npush_backend=none\n")
        child = self.start()
        link = self.link(child)
        self.download(link)
        self.assertIn("nothing sent", self.finish(child, 0)[1].lower())

    def test_interrupt_during_push(self):
        remote = "notify=command\nnotify_host=desk\nnotify_command=/bin/false\n"
        local = ("notify=pushover\npush_backend=pushover\n"
                 "push_user_key_command=/bin/echo test-user\npush_app_token_command=/bin/echo test-app\n")
        executable(self.tools / "curl", """
import os, pathlib, sys, time
sys.stdin.read()
(pathlib.Path(os.environ["HOME"]) / "push").touch()
time.sleep(10)
""")
        marker = self.home / "push"
        for route, sig, code in (("remote", signal.SIGINT, 130), ("remote", signal.SIGTERM, 143),
                                 ("remote", signal.SIGHUP, 129), ("local", signal.SIGINT, 130),
                                 ("local", signal.SIGTERM, 143)):
            with self.subTest(route=route, sig=sig):
                if marker.exists():
                    marker.unlink()
                self.configure(settings=local if route == "local" else remote)
                child = self.start(SENDER="slow", POCKET_NOTIFY_LIMIT="10")
                link = self.link(child)
                until = time.monotonic() + 6
                while not marker.exists() and time.monotonic() < until:
                    time.sleep(0.02)
                self.assertTrue(marker.exists(), f"{route} sender did not start")
                interrupted = time.monotonic()
                if sig == signal.SIGINT:
                    os.killpg(child.pid, sig)
                else:
                    os.kill(child.pid, sig)
                self.finish(child, code)
                self.closed(link)
                # Decide before the sender and timer would finish on their own.
                until = min(time.monotonic() + 6, interrupted + 9.5)
                while time.monotonic() < until:
                    try:
                        os.killpg(child.pid, 0)
                    except ProcessLookupError:
                        break
                    except PermissionError:
                        # macOS may still have a zombie in this group.
                        pass
                    time.sleep(0.02)
                else:
                    self.fail(f"{route} push left processes in group {child.pid} after {sig.name}")


if __name__ == "__main__":
    unittest.main(argv=[sys.argv[0]], verbosity=2)
PY
