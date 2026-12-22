#!/usr/bin/env python3
"""console.py — клиент serial-unix-сокета qemu для сценариев полигона
(openspec change kernel-update-automation, задача 5.3+; spec tests/qemu-testbed
«Доступ к гостям мимо ssh — serial и QMP»).

Класс Console: подключение к unix-сокету chardev qemu, чтение с таймаутом,
wait_for (regex по потоку), send. Лог ведётся отдельным qemu -chardev logfile;
здесь — только интерактивное управление.
"""

import re
import socket
import time


class Console:
    def __init__(self, path, connect_timeout=60.0):
        self.path = path
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.setblocking(False)
        deadline = time.monotonic() + connect_timeout
        while True:
            try:
                self.sock.connect(path)
                break
            except (FileNotFoundError, ConnectionRefusedError):
                if time.monotonic() > deadline:
                    raise TimeoutError(f"serial-сокет недоступен: {path}")
                time.sleep(0.2)
        self.buf = b""

    def read(self, timeout):
        """Прочитать что есть до timeout сек; вернуть новый байты."""
        end = time.monotonic() + timeout
        got = b""
        self.sock.setblocking(False)
        while True:
            try:
                chunk = self.sock.recv(65536)
                if not chunk:
                    raise ConnectionError("serial-соединение закрыто qemu")
                got += chunk
                self.buf = b""
                break
            except BlockingIOError:
                if time.monotonic() > end:
                    break
                time.sleep(0.05)
        return got

    def wait_for(self, pattern, timeout, echo=None):
        """Ждать regex в потоке (сквозной буфер). Вернуть matched str;
        при таймауте — TimeoutError с хвостом потока в сообщении."""
        rx = re.compile(pattern)
        end = time.monotonic() + timeout
        while True:
            data = self.read(0.5)
            if data:
                self.buf += data
                if echo is not None:
                    echo(data.decode("utf-8", "replace"))
                m = rx.search(self.buf)
                if m:
                    # буфер обнуляем ПОСЛЕ совпадения (хвост не теряем критично
                    # для сценариев: маркеры не пересекаются)
                    self.buf = b""
                    return m.group(0)
            if time.monotonic() > end:
                tail = self.buf[-2000:].decode("utf-8", "replace")
                raise TimeoutError(
                    f"wait_for({pattern!r}) таймаут {timeout}s; хвост: ...{tail}")

    def send(self, text):
        self.sock.setblocking(True)
        self.sock.sendall(text.encode("utf-8"))
        self.sock.setblocking(False)

    def close(self):
        try:
            self.sock.close()
        except OSError:
            pass