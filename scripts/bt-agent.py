#!/usr/bin/env python3
"""Bluetooth pairing agent for Caelestia shell.

Registers as a BlueZ Agent1 on the system D-Bus and communicates
with the Quickshell UI via a Unix domain socket using newline-delimited JSON.

Protocol (agent → QML):
  {"type": "request_confirmation", "device": "...", "name": "...", "passkey": "123456", "timeout": 30}
  {"type": "request_passkey",      "device": "...", "name": "...", "timeout": 30}
  {"type": "request_pin",          "device": "...", "name": "...", "timeout": 30}
  {"type": "request_authorization","device": "...", "name": "...", "timeout": 30}
  {"type": "display_passkey",      "device": "...", "name": "...", "passkey": "123456", "entered": 3}
  {"type": "cancel", "reason": "remote"|"timeout", "device": "...", "name": "..."}

Protocol (QML → agent):
  {"type": "confirm"}
  {"type": "reject"}
  {"type": "passkey", "value": "123456"}
  {"type": "pin",     "value": "1234"}
"""

import ctypes
import fcntl
import json
import os
import signal
import socket
import sys

import dbus
import dbus.mainloop.glib
import dbus.service
from gi.repository import GLib

AGENT_PATH = "/caelestia/bluetooth/agent"
AGENT_CAPABILITY = "KeyboardDisplay"
SOCKET_PATH = os.path.join(
    os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}"),
    "caelestia-bt-agent.sock",
)
LOCK_PATH = SOCKET_PATH + ".lock"
RESPONSE_TIMEOUT = 30  # seconds
PARENT_POLL_MS = 2000


def claim_single_instance():
    """Become the only running agent, taking over from any previous one.

    A shell restart that kills quickshell without letting it stop its children
    leaves the old agent running, so a newer agent replaces it instead of
    queueing behind it. Returns the lock file object, which must stay open.
    """
    lock = open(LOCK_PATH, "a+")
    for _ in range(20):
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            lock.seek(0)
            try:
                old_pid = int(lock.read().strip() or 0)
                with open(f"/proc/{old_pid}/cmdline", "rb") as f:
                    is_agent = b"bt-agent.py" in f.read()
            except (ValueError, OSError):
                is_agent = False
                old_pid = 0
            if is_agent and old_pid != os.getpid():
                print(f"[bt-agent] Replacing previous agent (pid {old_pid})", flush=True)
                try:
                    os.kill(old_pid, signal.SIGKILL)
                except OSError:
                    pass
            GLib.usleep(100_000)
            continue
        lock.seek(0)
        lock.truncate()
        lock.write(str(os.getpid()))
        lock.flush()
        return lock
    print("[bt-agent] Could not take over from the previous agent", flush=True)
    sys.exit(1)


def exit_with_parent():
    """Exit when the process that started us (quickshell) goes away."""
    try:
        ctypes.CDLL("libc.so.6", use_errno=True).prctl(1, signal.SIGTERM)  # PR_SET_PDEATHSIG
    except Exception:
        pass
    return os.getppid()


def get_device_name(device_path: str) -> str:
    """Resolve a BlueZ device object path to its human-readable name."""
    try:
        bus = dbus.SystemBus()
        obj = bus.get_object("org.bluez", device_path)
        props = dbus.Interface(obj, "org.freedesktop.DBus.Properties")
        name = props.Get("org.bluez.Device1", "Name")
        return str(name)
    except Exception:
        # Fallback: extract MAC from path (dev_XX_XX_XX_XX_XX_XX → XX:XX:...)
        try:
            mac_part = device_path.split("/")[-1].replace("dev_", "").replace("_", ":")
            return mac_part
        except Exception:
            return "Unknown device"


class SocketBridge:
    """Non-blocking Unix domain socket bridge integrated with the GLib main loop."""

    def __init__(self, on_message=None, on_disconnect=None):
        self._server: socket.socket | None = None
        self._client: socket.socket | None = None
        self._server_watch: int | None = None
        self._client_watch: int | None = None
        self._recv_buffer = ""
        self._ino: int | None = None
        self._on_message = on_message
        self._on_disconnect = on_disconnect

    def start(self):
        """Start listening on the Unix socket."""
        # Clean up stale socket; we hold the single-instance lock, so any
        # existing socket belongs to a previous agent.
        if os.path.exists(SOCKET_PATH):
            os.unlink(SOCKET_PATH)

        self._server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self._server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self._server.bind(SOCKET_PATH)
        os.chmod(SOCKET_PATH, 0o600)
        self._ino = os.stat(SOCKET_PATH).st_ino
        self._server.listen(1)
        self._server.setblocking(False)

        self._server_watch = GLib.io_add_watch(
            self._server.fileno(),
            GLib.IO_IN,
            self._on_incoming_connection,
        )
        print(f"[bt-agent] Listening on {SOCKET_PATH}", flush=True)

    def _close_client(self, notify: bool = False):
        if self._client_watch is not None:
            try:
                GLib.source_remove(self._client_watch)
            except Exception:
                pass
            self._client_watch = None
        if self._client is not None:
            try:
                self._client.close()
            except Exception:
                pass
            self._client = None
        self._recv_buffer = ""
        if notify and self._on_disconnect:
            self._on_disconnect()

    def _on_incoming_connection(self, _fd, _condition):
        """Accept a new QML client connection."""
        try:
            client, _ = self._server.accept()
            client.setblocking(False)
            self._close_client(notify=False)
            self._client = client
            self._recv_buffer = ""
            self._client_watch = GLib.io_add_watch(
                client.fileno(),
                GLib.IO_IN | GLib.IO_HUP | GLib.IO_ERR,
                self._on_client_event,
            )
            print("[bt-agent] QML client connected", flush=True)
        except Exception as e:
            print(f"[bt-agent] Accept error: {e}", flush=True)
        return True

    def _on_client_event(self, _fd, condition):
        """Handle readable/closed events from the QML client socket."""
        client = self._client
        if client is None:
            return False

        if condition & GLib.IO_IN:
            try:
                chunk = client.recv(4096)
            except BlockingIOError:
                return True
            except OSError as e:
                print(f"[bt-agent] Client read error: {e}", flush=True)
                self._close_client(notify=True)
                return False

            if not chunk:
                print("[bt-agent] QML client disconnected", flush=True)
                self._close_client(notify=True)
                return False

            self._recv_buffer += chunk.decode("utf-8", errors="replace")
            while "\n" in self._recv_buffer:
                line, self._recv_buffer = self._recv_buffer.split("\n", 1)
                line = line.strip()
                if not line:
                    continue
                try:
                    msg = json.loads(line)
                except json.JSONDecodeError as e:
                    print(f"[bt-agent] Invalid JSON from QML: {e}", flush=True)
                    continue
                if self._on_message:
                    self._on_message(msg)

        if condition & (GLib.IO_HUP | GLib.IO_ERR):
            print("[bt-agent] QML client hung up", flush=True)
            self._close_client(notify=True)
            return False

        return True

    def has_client(self) -> bool:
        return self._client is not None

    def send(self, msg: dict) -> bool:
        """Send a JSON message to the QML client."""
        if not self._client:
            print("[bt-agent] No QML client connected, cannot send", flush=True)
            return False
        try:
            data = json.dumps(msg, separators=(",", ":")) + "\n"
            self._client.sendall(data.encode("utf-8"))
            return True
        except (BrokenPipeError, OSError) as e:
            print(f"[bt-agent] Send error: {e}", flush=True)
            self._close_client(notify=True)
            return False

    def stop(self):
        """Clean up sockets and GLib watches."""
        self._close_client(notify=False)
        if self._server_watch is not None:
            try:
                GLib.source_remove(self._server_watch)
            except Exception:
                pass
            self._server_watch = None
        if self._server:
            try:
                self._server.close()
            except Exception:
                pass
            self._server = None
        # Only remove the socket if it is still ours; a newer agent may own it.
        try:
            if os.stat(SOCKET_PATH).st_ino == self._ino:
                os.unlink(SOCKET_PATH)
        except OSError:
            pass


class BluezAgent(dbus.service.Object):
    """Non-blocking implementation of org.bluez.Agent1 interface."""

    def __init__(self, bus, bridge: SocketBridge):
        super().__init__(bus, AGENT_PATH)
        self._bridge = bridge
        self._pending: dict | None = None

    def _clear_pending(self) -> dict | None:
        pending = self._pending
        self._pending = None
        if pending and pending.get("timeout_id") is not None:
            try:
                GLib.source_remove(pending["timeout_id"])
            except Exception:
                pass
            pending["timeout_id"] = None
        return pending

    def _reject_pending(self, error_name: str, reason: str, notify_reason: str | None = None):
        pending = self._clear_pending()
        if not pending:
            return
        if notify_reason:
            self._bridge.send({
                "type": "cancel",
                "reason": notify_reason,
                "device": pending["device"],
                "name": pending["name"],
            })
        try:
            pending["error"](dbus.exceptions.DBusException(reason, name=error_name))
        except Exception as e:
            print(f"[bt-agent] Error sending D-Bus rejection: {e}", flush=True)

    def _start_pending(self, kind: str, device: str, name: str, msg: dict, reply, error):
        # Clean up any previous pending request before replacing it.
        if self._pending:
            self._reject_pending(
                "org.bluez.Error.Canceled",
                "Replaced by a new pairing request",
            )

        if not self._bridge.send(msg):
            error(dbus.exceptions.DBusException(
                "Pairing UI is not connected",
                name="org.bluez.Error.Rejected",
            ))
            return

        timeout_id = GLib.timeout_add_seconds(RESPONSE_TIMEOUT, self._on_timeout)
        self._pending = {
            "kind": kind,
            "device": device,
            "name": name,
            "reply": reply,
            "error": error,
            "timeout_id": timeout_id,
        }

    def _on_timeout(self):
        pending = self._pending
        if not pending:
            return False
        print(f"[bt-agent] Response timeout for {pending['name']}", flush=True)
        pending["timeout_id"] = None
        self._reject_pending(
            "org.bluez.Error.Rejected",
            "Pairing timed out",
            notify_reason="timeout",
        )
        return False

    def handle_ui_message(self, msg: dict):
        """Process a response sent by the Quickshell UI."""
        pending = self._pending
        if not pending:
            print(f"[bt-agent] Ignoring UI message with no pending request: {msg.get('type')}", flush=True)
            return

        msg_type = msg.get("type")
        kind = pending["kind"]
        name = pending["name"]

        if msg_type == "reject":
            print(f"[bt-agent] User rejected {kind} for {name}", flush=True)
            self._reject_pending("org.bluez.Error.Rejected", "Pairing rejected by user")
            return

        if kind in ("confirmation", "authorization") and msg_type == "confirm":
            pending = self._clear_pending()
            print(f"[bt-agent] User confirmed {kind} for {name}", flush=True)
            pending["reply"]()
            return

        if kind == "passkey" and msg_type == "passkey":
            try:
                value = dbus.UInt32(int(msg.get("value", "")))
            except (ValueError, TypeError, OverflowError):
                print(f"[bt-agent] Invalid passkey entered for {name}", flush=True)
                self._reject_pending("org.bluez.Error.Rejected", "Invalid passkey")
                return
            pending = self._clear_pending()
            print(f"[bt-agent] User entered passkey for {name}", flush=True)
            pending["reply"](value)
            return

        if kind == "pin" and msg_type == "pin":
            value = str(msg.get("value", ""))
            if not value:
                self._reject_pending("org.bluez.Error.Rejected", "Empty PIN")
                return
            pending = self._clear_pending()
            print(f"[bt-agent] User entered PIN for {name}", flush=True)
            pending["reply"](value)
            return

        print(f"[bt-agent] Unexpected UI message '{msg_type}' for pending '{kind}'", flush=True)

    def handle_ui_disconnect(self):
        """Reject any pending request if the UI disconnects."""
        if self._pending:
            print(f"[bt-agent] Rejecting pending request for {self._pending['name']} (UI disconnected)", flush=True)
            self._reject_pending("org.bluez.Error.Rejected", "Pairing UI disconnected")

    def cancel_all(self):
        """Reject any pending request on agent shutdown."""
        if self._pending:
            self._reject_pending(
                "org.bluez.Error.Canceled",
                "Pairing agent shutting down",
                notify_reason="remote",
            )

    @dbus.service.method(
        "org.bluez.Agent1",
        in_signature="ou",
        out_signature="",
        async_callbacks=("reply", "error"),
    )
    def RequestConfirmation(self, device, passkey, reply, error):
        """Ask user to confirm a numeric passkey for pairing."""
        device_str = str(device)
        name = get_device_name(device_str)
        passkey_str = f"{passkey:06d}"
        print(f"[bt-agent] RequestConfirmation: {name} passkey={passkey_str}", flush=True)

        self._start_pending(
            kind="confirmation",
            device=device_str,
            name=name,
            msg={
                "type": "request_confirmation",
                "device": device_str,
                "name": name,
                "passkey": passkey_str,
                "timeout": RESPONSE_TIMEOUT,
            },
            reply=reply,
            error=error,
        )

    @dbus.service.method(
        "org.bluez.Agent1",
        in_signature="o",
        out_signature="u",
        async_callbacks=("reply", "error"),
    )
    def RequestPasskey(self, device, reply, error):
        """Ask user to enter a numeric passkey."""
        device_str = str(device)
        name = get_device_name(device_str)
        print(f"[bt-agent] RequestPasskey: {name}", flush=True)

        self._start_pending(
            kind="passkey",
            device=device_str,
            name=name,
            msg={
                "type": "request_passkey",
                "device": device_str,
                "name": name,
                "timeout": RESPONSE_TIMEOUT,
            },
            reply=reply,
            error=error,
        )

    @dbus.service.method(
        "org.bluez.Agent1",
        in_signature="o",
        out_signature="s",
        async_callbacks=("reply", "error"),
    )
    def RequestPinCode(self, device, reply, error):
        """Ask user to enter a PIN code."""
        device_str = str(device)
        name = get_device_name(device_str)
        print(f"[bt-agent] RequestPinCode: {name}", flush=True)

        self._start_pending(
            kind="pin",
            device=device_str,
            name=name,
            msg={
                "type": "request_pin",
                "device": device_str,
                "name": name,
                "timeout": RESPONSE_TIMEOUT,
            },
            reply=reply,
            error=error,
        )

    @dbus.service.method(
        "org.bluez.Agent1",
        in_signature="o",
        out_signature="",
        async_callbacks=("reply", "error"),
    )
    def RequestAuthorization(self, device, reply, error):
        """Ask user to authorize a pairing request (no passkey)."""
        device_str = str(device)
        name = get_device_name(device_str)
        print(f"[bt-agent] RequestAuthorization: {name}", flush=True)

        self._start_pending(
            kind="authorization",
            device=device_str,
            name=name,
            msg={
                "type": "request_authorization",
                "device": device_str,
                "name": name,
                "timeout": RESPONSE_TIMEOUT,
            },
            reply=reply,
            error=error,
        )

    @dbus.service.method(
        "org.bluez.Agent1", in_signature="os", out_signature=""
    )
    def AuthorizeService(self, device, uuid):
        """Auto-authorize service access (standard behavior)."""
        name = get_device_name(str(device))
        print(f"[bt-agent] AuthorizeService: {name} uuid={uuid} (auto-accepted)", flush=True)
        return

    @dbus.service.method(
        "org.bluez.Agent1", in_signature="ouq", out_signature=""
    )
    def DisplayPasskey(self, device, passkey, entered):
        """Display a passkey and progress for the user to enter on the remote device."""
        device_str = str(device)
        name = get_device_name(device_str)
        passkey_str = f"{passkey:06d}"
        print(f"[bt-agent] DisplayPasskey: {name} passkey={passkey_str} entered={entered}", flush=True)

        self._bridge.send({
            "type": "display_passkey",
            "device": device_str,
            "name": name,
            "passkey": passkey_str,
            "entered": int(entered),
        })

    @dbus.service.method(
        "org.bluez.Agent1", in_signature="", out_signature=""
    )
    def Cancel(self):
        """BlueZ cancelled the current request."""
        print("[bt-agent] Cancel", flush=True)
        if self._pending:
            self._reject_pending(
                "org.bluez.Error.Canceled",
                "Pairing canceled",
                notify_reason="remote",
            )
        else:
            self._bridge.send({"type": "cancel", "reason": "remote"})

    @dbus.service.method(
        "org.bluez.Agent1", in_signature="", out_signature=""
    )
    def Release(self):
        """Agent unregistered."""
        print("[bt-agent] Released", flush=True)
        self.cancel_all()


def main():
    lock = claim_single_instance()  # noqa: F841 - held open for the process lifetime
    parent = exit_with_parent()

    try:
        dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
        bus = dbus.SystemBus()
    except Exception as e:
        print(f"[bt-agent] D-Bus SystemBus not available: {e}", flush=True)
        sys.exit(0)

    agent_ref: list[BluezAgent] = []
    bridge = SocketBridge(
        on_message=lambda msg: agent_ref[0].handle_ui_message(msg) if agent_ref else None,
        on_disconnect=lambda: agent_ref[0].handle_ui_disconnect() if agent_ref else None,
    )
    bridge.start()

    agent = BluezAgent(bus, bridge)
    agent_ref.append(agent)

    manager = None
    try:
        manager = dbus.Interface(
            bus.get_object("org.bluez", "/org/bluez"),
            "org.bluez.AgentManager1",
        )
        manager.RegisterAgent(AGENT_PATH, AGENT_CAPABILITY)
        manager.RequestDefaultAgent(AGENT_PATH)
        print(f"[bt-agent] Registered as default agent (capability={AGENT_CAPABILITY})", flush=True)
    except Exception as e:
        print(f"[bt-agent] BlueZ AgentManager1 not available (Bluetooth may be uninstalled or disabled): {e}", flush=True)

    loop = GLib.MainLoop()

    def shutdown(_signum=None, _frame=None):
        print("[bt-agent] Shutting down...", flush=True)
        agent.cancel_all()
        if manager:
            try:
                manager.UnregisterAgent(AGENT_PATH)
            except Exception:
                pass
        bridge.stop()
        loop.quit()

    signal.signal(signal.SIGTERM, shutdown)
    signal.signal(signal.SIGINT, shutdown)

    def check_parent():
        if os.getppid() != parent:
            print("[bt-agent] Parent process gone, exiting", flush=True)
            shutdown()
            return False
        return True

    GLib.timeout_add(PARENT_POLL_MS, check_parent)

    try:
        loop.run()
    except KeyboardInterrupt:
        shutdown()


if __name__ == "__main__":
    main()
