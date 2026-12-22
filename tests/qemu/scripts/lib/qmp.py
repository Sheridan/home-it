#!/usr/bin/env python3
"""qmp.py — минимальный QMP-клиент полигона (unix-сокет monitor).
(openspec change kernel-update-automation, задачи 5.3–5.5; spec
tests/qemu-testbed «Доступ к гостям мимо ssh — serial и QMP»: питание, reset,
«извлечение» дисков на лету.)

Использование:
    q = Qmp("/path/qmp.sock")
    q.cmd("system_powerdown")
    q.cmd("device_del", **{"id": "flash0"})
"""

import json
import socket
import time


class Qmp:
    def __init__(self, path, timeout=30.0):
        self.path = path
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        deadline = time.monotonic() + timeout
        while True:
            try:
                self.sock.connect(path)
                break
            except (FileNotFoundError, ConnectionRefusedError):
                if time.monotonic() > deadline:
                    raise TimeoutError(f"qmp-сокет недоступен: {path}")
                time.sleep(0.2)
        self._id = 0
        # 1) greeting-объект QMP
        self._read_until(lambda o: "QMP" in o, timeout)
        # 2) capability-negotiation — без неё qemu отвергает команды
        #    (итерация 14:33: CommandNotFound 'Expecting capabilities
        #    negotiation with qmp_capabilities')
        self._raw_send({"execute": "qmp_capabilities"})
        self._read_until(lambda o: o.get("return") is not None or "error" in o,
                         timeout)

    def _raw_send(self, obj):
        self.sock.settimeout(30)
        self.sock.sendall((json.dumps(obj) + "\n").encode())

    def _recv_line(self, timeout):
        self.sock.settimeout(timeout)
        data = b""
        while not data.endswith(b"\n"):
            chunk = self.sock.recv(1)
            if not chunk:
                raise ConnectionError("qmp-соединение закрыто")
            data += chunk
        return json.loads(data.decode("utf-8"))

    def _read_until(self, pred, timeout):
        end = time.monotonic() + timeout
        while time.monotonic() < end:
            obj = self._recv_line(max(0.5, end - time.monotonic()))
            if pred(obj):
                return obj
        raise TimeoutError("qmp: ожидание условия")

    def cmd(self, command, **args):
        """Отправить команду; дождаться return-ответа (events пропускаются).
        При error — RuntimeError с описанием."""
        self._id += 1
        mid = self._id
        self._raw_send(
            {"execute": command, "arguments": args, "id": mid})

        def is_reply(o):
            return o.get("return") is not None or o.get("error") is not None

        obj = self._read_until(is_reply, 30)
        if "error" in obj:
            err = obj["error"]
            raise RuntimeError(f"qmp {command}: {err.get('class')}: {err.get('desc')}")
        return obj.get("return")

    def close(self):
        try:
            self.sock.close()
        except OSError:
            pass