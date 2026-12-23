#!/usr/bin/env python3
"""bake-drive.py — serial-оркестрация bake (задача 5.3 полигона tests/qemu).

Подключается к serial-сокету qemu, ждёт консоль livecd (login/shell),
логинится (root без пароля), отправляет команду запуска guest-скрипта
(вывод скрипта идёт на /dev/console => виден здесь и в serial.log),
стримит до маркера __BAKE_RC__=<n>, захватывает manifest между
__MANIFEST_BEGIN__/__MANIFEST_END__ и пишет в --manifest-out, затем
шлёт QMP system_powerdown (выход qemu НЕ ждёт — это делает bake.sh
перед sha-сверкой баз, см. шаг 6b; гонка sha/flush — урок 2026-12-23).
"""

import argparse
import os
import re
import sys
import time

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "lib"))
from console import Console  # noqa: E402
from qmp import Qmp  # noqa: E402

SHELL_PROMPT = re.compile(r"(login:|[#$] ?$)", re.MULTILINE)


def log(msg, logf):
    line = "[bake-drive %s] %s" % (time.strftime("%H:%M:%S"), msg)
    print(line, flush=True)
    if logf:
        with open(logf, "a", encoding="utf-8") as f:
            f.write(line + "\n")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--serial-sock", required=True)
    ap.add_argument("--qmp", required=True)
    ap.add_argument("--command", required=True, help="командная строка guest-установки")
    ap.add_argument("--manifest-out", required=True)
    ap.add_argument("--log", dest="logf", default=None)
    ap.add_argument("--boot-timeout", type=float, default=900.0)
    ap.add_argument("--bake-timeout", type=float, default=6 * 3600.0)
    args = ap.parse_args()

    con = Console(args.serial_sock, connect_timeout=120)
    log("serial подключён; ожидание консоли livecd", args.logf)

    # 1) консоль: ждём login: или shell-приглашение
    try:
        hit = con.wait_for(SHELL_PROMPT, args.boot_timeout,
                           echo=lambda d: None)
    except TimeoutError as e:
        log("консоль не появилась: %s" % e, args.logf)
        return 1
    if hit.startswith("login:"):
        log("login: -> отправляю root", args.logf)
        con.send("root\n")
        try:
            con.wait_for(SHELL_PROMPT, 60)
        except TimeoutError:
            log("shell-приглашение после логина не появилось", args.logf)
            return 1
    else:
        con.send("\n")  # добить приглашение
        time.sleep(0.5)
    log("консоль гостя доступна; запускаю guest-скрипт", args.logf)

    # 2) запуск установки (вывод — на /dev/console, т.е. сюда же)
    con.send(args.command + "\n")

    # 3) стрим до __BAKE_RC__ с захватом manifest
    manifest_lines = []
    in_manifest = False
    deadline = time.monotonic() + args.bake_timeout
    rc = None
    tail = ""  # только НЕЗАвершённая последняя строка (иначе дубли в логе)
    try:
        while time.monotonic() < deadline:
            data = con.read(1.0)
            if not data:
                continue
            text = tail + data
            lines = text.split("\n")
            tail = lines[-1]
            for line in lines[:-1]:
                if line.startswith("__MANIFEST_BEGIN__"):
                    in_manifest = True
                    continue
                if line.startswith("__MANIFEST_END__"):
                    in_manifest = False
                    continue
                if in_manifest:
                    manifest_lines.append(line)
                m = re.match(r"__BAKE_RC__=(\d+)", line)
                if m:
                    rc = int(m.group(1))
                    break
                if line.startswith("[bake "):
                    log(line, args.logf)
            if rc is not None:
                break
    except ConnectionError as e:
        # qemu вышел раньше маркера (упал/убит) — не traceback, а diagnose
        log("serial-поток оборвался: %s (qemu завершился раньше __BAKE_RC__?)" % e,
            args.logf)

    with open(args.manifest_out, "w", encoding="utf-8") as f:
        f.write("\n".join(manifest_lines) + "\n")
    log("manifest: %d строк -> %s" % (len(manifest_lines), args.manifest_out), args.logf)

    if rc is None:
        log("таймаут ожидания __BAKE_RC__", args.logf)
        _poweroff(args.qmp, args.logf)
        return 1
    log("__BAKE_RC__=%d" % rc, args.logf)

    _poweroff(args.qmp, args.logf)
    return 0 if rc == 0 else 1


def _poweroff(qmp_path, logf):
    try:
        q = Qmp(qmp_path)
        q.cmd("system_powerdown")
        log("QMP system_powerdown отправлен", logf)
        q.close()
    except Exception as e:  # noqa: BLE001 — qemu мог уже выйти
        log("powerdown не выполнен: %s" % e, logf)


if __name__ == "__main__":
    sys.exit(main())