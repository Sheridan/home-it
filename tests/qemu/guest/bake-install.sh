#!/bin/bash
# bake-install.sh — guest-шаг bake: установка Gentoo с livecd в ВМ полигона
# (openspec change kernel-update-automation, задача 5.3; spec
# tests/qemu-testbed «Bake базовых образов с livecd»).
#
# Запускается из livecd-окружения (хост bake.sh → tools-ISO → serial; вывод
# скрипта перенаправлен на /dev/console — host видит его в serial.log).
# Guards: require_qemu + QTST-allowlist на КАЖДЫЙ диск перед мутацией.
# Имена /dev/sdX не hardcoded — резолв только по серийнику (правило D8).
#
# Параметры (от bake.sh, который знает топологию):
#   --model <m>              модель топологии (ai|spc|gate)
#   --pool-serials "S1 S2"   серийники дисков пула (QTST-POOL-*)
#   --flash-serials "S1 S2"  серийники «флешек» (QTST-FLASH-*)
#   --pool-bytes <n>         точный байтовый размер диска пула (fallback-резолв)
#   --flash-bytes <n>        точный байтовый размер «флешки»
#   --pool-count <n>         число дисков пула (уникальность fallback-резолва)
#   --flash-count <n>        число «флешек»
#   --tools-dir <path>       смонтированный tools-ISO (скрипты+stage3+ключ+config)
#   --stage3 <path>          tar.xz stage3
#   --firmware ovmf|seabios
#
# Выход: 0 — успех. Протокол с хостом (bake-drive.py):
#   manifest — между __MANIFEST_BEGIN__/__MANIFEST_END__;
#   последняя строка — __BAKE_RC__=<код>.
set -Eeu
# ERR-trap: строка+код на stderr (stderr НЕ захватывается $() — диагностика
# доживает до консоли даже внутри command substitution)
trap 'printf "[bake] ОШИБКА: строка %s, код %s, команда: %s\n" "$LINENO" "$?" "$BASH_COMMAND" >&2' ERR
# EXIT-trap: маркер завершения ВСЕГДА (любой путь выхода — die, set -e,
# сигнал): драйвер ждёт __BAKE_RC__ и без него висит до таймаута
# (урок итерации 14:26: скрипт умер без маркера, прогон завис)
trap 'printf "__BAKE_RC__=%s\n" "$?"' EXIT

MODEL=""
POOL_SERIALS=""
FLASH_SERIALS=""
TOOLS_DIR=""
STAGE3=""
FIRMWARE="ovmf"
POOL_BYTES=""
FLASH_BYTES=""
POOL_COUNT=2
FLASH_COUNT=2

while [ $# -gt 0 ]; do
    case "$1" in
        --model) MODEL="$2"; shift 2 ;;
        --pool-serials) POOL_SERIALS="$2"; shift 2 ;;
        --flash-serials) FLASH_SERIALS="$2"; shift 2 ;;
        --pool-bytes) POOL_BYTES="$2"; shift 2 ;;
        --flash-bytes) FLASH_BYTES="$2"; shift 2 ;;
        --pool-count) POOL_COUNT="$2"; shift 2 ;;
        --flash-count) FLASH_COUNT="$2"; shift 2 ;;
        --tools-dir) TOOLS_DIR="$2"; shift 2 ;;
        --stage3) STAGE3="$2"; shift 2 ;;
        --firmware) FIRMWARE="$2"; shift 2 ;;
        *) printf 'bake-install: неизвестный аргумент: %s\n' "$1" >&2; exit 2 ;;
    esac
done
case "$POOL_BYTES$FLASH_BYTES" in
    ''|*[!0-9]*) printf 'bake-install: --pool-bytes/--flash-bytes обязательны (точные байты виртуального размера)\n' >&2; exit 2 ;;
esac

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=/dev/null
. "$HERE/guards.sh"
require_qemu

POOL_MNT=/mnt/qt-pool
SYS_MNT=/mnt/qt-sys        # subvol root смонтирован отдельно (fstab-путь /)
ESP_MNT=/mnt/qt-esp
KVER=""
BUILDSTAMP=""

log() { printf '[bake %s] %s\n' "$(date +%H:%M:%S)" "$*"; }
die() {
    # stderr — чтобы вывод НЕ захватывался $(...) вызывающей стороны
    # (урок итерации 13:23: die внутри $() терял диагностику).
    # Маркер __BAKE_RC__ печатает EXIT-trap (единая точка) — здесь не дублируем.
    printf '[bake %s] ОШИБКА: %s\n' "$(date +%H:%M:%S)" "$*" >&2
    exit 1
}

# resolve_disks <bytes> <transport> <count> <serial...> — резолв группы
# целевых дисков с каскадом методов (итерация 14:24: на livecd НЕТ udev —
# lsblk не видит ATA-серийники, колонка SERIAL пуста). Печатает пути по
# строке, в порядке серийников (метод 1) или по сортировке имён (метод 2).
#   1. lsblk SERIAL (реальные хосты и установленный гость — udev есть);
#   2. fallback (только livecd): ТОЧНЫЙ размер в байтах + транспорт +
#      строгая уникальность (ровно count дисков этой роли) + ни один
#      кандидат не root-источник livecd и не съёмный (sr*/loop*).
#      Отклонение задокументировано в tests/qemu/README.md (раздел Guards).
resolve_disks() {
    local bytes="$1" transport="$2" count="$3"
    shift 3
    local serials="$*" serial dev ok=1
    # метод 1: серийники через lsblk (с QTST-allowlist на каждый)
    for serial in $serials; do
        if ! dev="$(find_disk_by_serial "$serial")" || [ -z "$dev" ]; then
            ok=0
            break
        fi
        assert_test_disk "$serial" || die "отказ: $serial вне allowlist QTST-*"
    done
    if [ "$ok" = "1" ]; then
        for serial in $serials; do
            find_disk_by_serial "$serial"
        done
        return 0
    fi
    # метод 2: fallback размер+транспорт (строгий замок).
    # ВНИМАНИЕ: весь вывод диагностики — только stderr; stdout захватывается
    # $(resolve_disks ...) вызывающей стороной и должен содержать РОВНО пути
    # (урок итерации 14:26: WARN в stdout попадал в значение POOL0)
    printf '[bake %s] WARN: серийники не видны (livecd без udev?) — fallback size=%s transport=%s\n' \
        "$(date +%H:%M:%S)" "$bytes" "$transport" >&2
    lsblk -o NAME,SIZE,TRAN,SERIAL >&2 || true
    local matches n rootsrc m
    matches="$(lsblk -rbo NAME,SIZE,TRAN |
        awk -v b="$bytes" -v t="$transport" '$2 == b && $3 == t {print "/dev/" $1}' | sort)"
    n="$(printf '%s\n' "$matches" | grep -c . || true)"
    if [ "$n" -ne "$count" ]; then
        die "fallback-резолв: ожидалось $count дисков по $bytes байт ($transport), найдено $n"
    fi
    rootsrc="$(findmnt -no SOURCE / 2>/dev/null || echo '')"
    while IFS= read -r m; do
        [ -n "$m" ] || continue
        case "$m" in
            /dev/sr*|/dev/loop*) die "fallback-резолв: кандидат $m — съёмный/loop, отказ" ;;
        esac
        if [ -n "$rootsrc" ] && { [ "$m" = "$rootsrc" ] || [ "$rootsrc" = "${m}1" ] || [ "$rootsrc" = "${m}p1" ]; }; then
            die "fallback-резолв: кандидат $m — root-источник livecd, отказ"
        fi
    done <<EOF
$matches
EOF
    printf '%s\n' "$matches"
}

# --- 1. сеть livecd -----------------------------------------------------------
log "сеть: dhcpcd"
if command -v dhcpcd >/dev/null 2>&1; then
    dhcpcd -t 30 >/dev/null 2>&1 || die "dhcpcd не поднял сеть"
else
    udhcpc -t 5 -n >/dev/null 2>&1 || die "DHCP-клиент не поднял сеть"
fi

# ранняя диагностика дисков (итерация 13:23: непонятно, видны ли QTST-
# серийники гостю — дамп в лог до всяких мутаций)
log "диагностика дисков (lsblk)"
lsblk -o NAME,SIZE,TRAN,SERIAL,LABEL >&2 || true

# --- 2. резолв дисков ---------------------------------------------------------
# (намеренное word-splitting списков серийников)
# shellcheck disable=SC2086
POOL_DEVS="$(resolve_disks "$POOL_BYTES" sata "$POOL_COUNT" $POOL_SERIALS)"
# shellcheck disable=SC2086
FLASH_DEVS="$(resolve_disks "$FLASH_BYTES" sata "$FLASH_COUNT" $FLASH_SERIALS)"
POOL0="$(printf '%s\n' "$POOL_DEVS" | sed -n 1p)"
POOL1="$(printf '%s\n' "$POOL_DEVS" | sed -n 2p)"
FLASH0="$(printf '%s\n' "$FLASH_DEVS" | sed -n 1p)"
FLASH1="$(printf '%s\n' "$FLASH_DEVS" | sed -n 2p)"
[ -n "$POOL0" ] && [ -n "$POOL1" ] && [ -n "$FLASH0" ] && [ -n "$FLASH1" ] \
    || die "резолв дисков неполон: pool='$POOL_DEVS' flash='$FLASH_DEVS'"
log "пул: $POOL0 $POOL1; флешки: $FLASH0 $FLASH1"

# --- 3. пул: btrfs raid1 на голых дисках (семантика продакшена) ---------------
log "пул: wipefs + mkfs.btrfs -d raid1 -m raid1"
wipefs -a "$POOL0" >/dev/null 2>&1 || true
wipefs -a "$POOL1" >/dev/null 2>&1 || true
mkfs.btrfs -f -d raid1 -m raid1 "$POOL0" "$POOL1" >/dev/null
mkdir -p "$POOL_MNT" "$SYS_MNT" "$ESP_MNT"
mount "$POOL0" "$POOL_MNT"
btrfs subvolume create "$POOL_MNT/root"
# UUID: строка "Label: none  uuid: <uuid>" — вырезаем ровно uuid (итерация
# 14:33: прежний awk захватывал "Label: none  <uuid>" целиком)
POOL_UUID="$(btrfs filesystem show "$POOL_MNT" | sed -n 's/.*uuid: \([0-9a-f-]\{36\}\).*/\1/p' | head -1)"
[ -n "$POOL_UUID" ] || die "не удалось прочитать UUID пула"
log "пул UUID: $POOL_UUID"
mount -o subvol=root "$POOL0" "$SYS_MNT"

# --- 4. флешки: разметка + FAT -----------------------------------------------
# UEFI: 1 раздел (весь диск) EFI FAT32; BIOS: 256M FAT32 + boot-флаг.
# Лейблы/ID детерминированы: ESPQTST1/51510001, ESPQTST2/51510002 ( grub
# search --label/--fs-uuid; клон-флешки не должны совпадать по UUID).
# Резолв раздела — ДЕТЕРМИНИРОВАНЫЙ ${dev}1 (SATA: sda -> sda1, без 'p'):
# на livecd без udev lsblk LABEL/SERIAL пусты (урок итерации 14:33),
# find_part_by_label здесь неприменим; узлы раздела создаёт devtmpfs.
prep_flash() { # <dev> <label> <fatid>
    local dev="$1" label="$2" fatid="$3"
    local part="${dev}1"
    log "флешка $dev: label=$label, раздел $part"
    wipefs -a "$dev" >/dev/null 2>&1 || true
    if [ "$FIRMWARE" = "seabios" ]; then
        parted -s "$dev" mklabel msdos
        parted -s "$dev" mkpart primary fat32 1MiB 257MiB
        parted -s "$dev" set 1 boot on
    else
        parted -s "$dev" mklabel gpt
        parted -s "$dev" mkpart ESP fat32 1MiB 100%
        parted -s "$dev" set 1 esp on
    fi
    partprobe "$dev" 2>/dev/null || true
    sleep 1
    [ -b "$part" ] || { partprobe "$dev" 2>/dev/null || true; sleep 2; }
    [ -b "$part" ] || die "раздел $part не появился после parted (ожидался детерминированно)"
    mkfs.fat -F32 -n "$label" -i "$fatid" "$part" >/dev/null
    sleep 1
}
prep_flash "$FLASH0" ESPQTST1 51510001
prep_flash "$FLASH1" ESPQTST2 51510002
ESP1_PART="${FLASH0}1"
ESP2_PART="${FLASH1}1"
[ -b "$ESP1_PART" ] && [ -b "$ESP2_PART" ] || die "разделы ESP отсутствуют: $ESP1_PART $ESP2_PART"
log "разделы ESP: $ESP1_PART $ESP2_PART"

# --- 5. stage3 ----------------------------------------------------------------
log "stage3: распаковка"
tar -xpf "$STAGE3" -C "$SYS_MNT"
cp /etc/resolv.conf "$SYS_MNT/etc/resolv.conf"
# ssh-ключ и конфиг livecd-ядра + bootstrap-скрипт — в систему (для chroot)
cp "$TOOLS_DIR/ssh_key.pub" "$SYS_MNT/root-ssh-key.pub"
cp "$TOOLS_DIR/kernel-bootstrap.sh" "$SYS_MNT/root/kernel-bootstrap.sh"
cp "$TOOLS_DIR/livecd.config" "$SYS_MNT/root/livecd.config"

# --- 6. chroot: базовая система ----------------------------------------------
log "chroot: bind-монты + базовая настройка"
for m in dev proc sys run; do mount --rbind "/$m" "$SYS_MNT/$m"; done

install -d "$SYS_MNT/etc/portage/package.use" "$SYS_MNT/efi"
printf 'sys-boot/grub efi\n' > "$SYS_MNT/etc/portage/package.use/grub"
{
    echo 'MAKEOPTS="-j6"'
} >> "$SYS_MNT/etc/portage/make.conf"
echo qtest-"$MODEL" > "$SYS_MNT/etc/hostname"
install -d -m700 "$SYS_MNT/root/.ssh"
cat "$SYS_MNT/root-ssh-key.pub" > "$SYS_MNT/root/.ssh/authorized_keys"
chmod 600 "$SYS_MNT/root/.ssh/authorized_keys"

# ВАЖНО: у vfat-записей НЕТ опций codepage/iocharset/utf8 — ядро полигона
# собирается localyesconfig'ом и NLS-наборы (iso8859-1 и т.п.) в нём ОТСУТСТВУЮТ;
# классическая handbook-строка с iocharset=iso8859-1 роняла /efi в emergency
# mode (FAT-fs: IO charset not found; root без пароля — консоль недоступна).
# Имена файлов на ESP — ASCII, конвертация не нужна.
cat > "$SYS_MNT/etc/fstab" <<FSTAB
UUID=$POOL_UUID  /      btrfs  rw,noatime,subvol=root  0 1
LABEL=ESPQTST1   /efi   vfat   rw,relatime,fmask=0077,dmask=0077,errors=remount-ro  0 2
LABEL=ESPQTST2   /efi2  vfat   rw,noauto,x-systemd.automount  0 2
FSTAB

install -d "$SYS_MNT/etc/systemd/network"
cat > "$SYS_MNT/etc/systemd/network/20-dhcp.network" <<'NET'
[Match]
Name=*

[Network]
DHCP=yes
NET

log "chroot: emerge базового набора (долго)"
# portage-дерево: stage3 его НЕ содержит (итерация 14:34: repos.conf
# указывает на пустой /var/db/repos/gentoo; симлинк make.profile при этом
# корректен — он указывал на ещё не распакованное дерево) — скачиваем
# snapshot (~50МБ) на livecd и распаковываем в систему до emerge
if [ ! -d "$SYS_MNT/var/db/repos/gentoo" ]; then
    log "portage: snapshot (distfiles.gentoo.org)"
    curl -sfL --retry 3 --max-time 900 -o /tmp/portage.tar.xz \
        https://distfiles.gentoo.org/snapshots/portage-latest.tar.xz \
        || die "скачивание portage-snapshot провалилось"
    mkdir -p "$SYS_MNT/var/db/repos"
    # снапшот распаковывается как portage/ — репо в repos.conf живёт как gentoo/
    tar -xJf /tmp/portage.tar.xz -C "$SYS_MNT/var/db/repos/" \
        || die "распаковка portage-snapshot провалилась"
    [ -d "$SYS_MNT/var/db/repos/portage" ] \
        || die "portage-snapshot распакован некорректно (нет portage/)"
    mv "$SYS_MNT/var/db/repos/portage" "$SYS_MNT/var/db/repos/gentoo"
    rm -f /tmp/portage.tar.xz
    [ -d "$SYS_MNT/var/db/repos/gentoo/profiles" ] \
        || die "portage-snapshot распакован некорректно (нет profiles/)"
fi
# make.profile: НЕ перенаправляем — stage3 приносит корректный относительный
# симлинк на profiles/default/linux/amd64/23.0/systemd (итерация 14:37:
# мой ln -sfn на /var/db/repos/gentoo/make.profile ЗАМЕНЯЛ его битым —
# в снапшоте такого файла нет). Проверяем, что симлинк не висит в пустоту:
MP="$SYS_MNT/etc/portage/make.profile"
if [ -L "$MP" ] && [ ! -e "$MP" ]; then
    die "make.profile висит в пустоту: $(readlink "$MP") — профиль отсутствует в снапшоте"
fi

# /efi монтируется ДО emerge: ebuild sys-boot/grub-themes-gentoo (зависимость
# grub) требует смонтированный /efi в pkg_pretend (итерация 14:38). Внутри
# livecd-chroot нет udev — монтируем устройством, не LABEL.
# shellcheck disable=SC2029  # $ESP1_PART раскрывается локально намеренно
# (путь устройства один и тот же в livecd и в её chroot — devtmpfs общий)
chroot "$SYS_MNT" /bin/bash -eu -c "
mount '$ESP1_PART' /efi
emerge --quiet-build sys-kernel/gentoo-sources sys-kernel/dracut sys-boot/grub sys-fs/btrfs-progs
systemctl enable sshd systemd-networkd serial-getty@ttyS0 2>/dev/null || true
umount /efi
" || die "emerge/chroot-настройка провалились"

# Очистка recordfail после успешной загрузки (зеркало production-сервиса
# grub-recordfail-clear, фаза 7; spec system/boot-layout D7): без очистки
# каждая перезагрузка стартовала бы с safety-записи.
cat > "$SYS_MNT/etc/systemd/system/grub-recordfail-clear.service" <<'UNIT'
[Unit]
Description=Clear GRUB recordfail after successful boot
After=local-fs.target

[Service]
Type=oneshot
ExecStart=/usr/bin/grub-editenv /efi/grub/grubenv unset recordfail

[Install]
WantedBy=multi-user.target
UNIT
chroot "$SYS_MNT" systemctl enable grub-recordfail-clear.service >/dev/null 2>&1 || true

# --- 7. ядро -------------------------------------------------------------------
log "ядро: localyesconfig + чистка (kernel-bootstrap.sh)"
# shellcheck disable=SC2016  # тело намеренно в одинарных кавычках: выполняется в chroot-bash
chroot "$SYS_MNT" /bin/bash -eu -c '
SRC=$(ls -d /usr/src/linux-*-gentoo* | head -1)
ln -sfn "$SRC" /usr/src/linux
cp /root/livecd.config /usr/src/linux/.config
bash /root/kernel-bootstrap.sh --tree /usr/src/linux
# критичные символы полигона: виртуальные контроллеры qemu + бэкэнды загрузки
for s in VIRTIO_PCI VIRTIO_BLK VIRTIO_NET ATA_AHCI BTRFS_FS SERIAL_8250 \
         BLK_DEV_SD NLS_UTF8; do
    /usr/src/linux/scripts/config --file /usr/src/linux/.config --enable "CONFIG_$s"
done
make -C /usr/src/linux olddefconfig
' || die "конфигурация ядра провалилась"

log "ядро: make -j6 (это долго)"
chroot "$SYS_MNT" /bin/bash -eu -c '
make -C /usr/src/linux -j6 || exit 1
make -C /usr/src/linux modules_install || exit 1
' || die "сборка ядра провалилась"

# --no-print-directory: без него make печатает "Entering directory" в тот
# же поток, и KVER превращается в мусор (итерация 15:32: установка
# артефактов упала на невалидном пути /boot/vmlinuz-<мусор>-<stamp>);
# tail -1 — страховка на случай служебных строк в stdout
KVER="$(chroot "$SYS_MNT" make --no-print-directory -C /usr/src/linux kernelrelease 2>/dev/null | tail -1 | tr -d '[:space:]')"
[ -n "$KVER" ] || die "не удалось определить kernelrelease"
BUILDSTAMP="$(date +%Y_%m_%d-%H_%M_%S)"
log "ядро: kver=$KVER stamp=$BUILDSTAMP"

# установка с buildstamp-именами (D7); НИКАКОГО make install/installkernel —
# kernel-install-плагины обошли бы генерируемый cfg (решение задачи 3.4)
chroot "$SYS_MNT" /bin/bash -eu -c "
install -Dm644 /usr/src/linux/arch/x86/boot/bzImage /boot/vmlinuz-$KVER-$BUILDSTAMP
install -m644 /usr/src/linux/System.map /boot/System.map-$KVER-$BUILDSTAMP
install -m644 /usr/src/linux/.config  /boot/config-$KVER-$BUILDSTAMP
" || die "установка артефактов ядра провалилась"

# каталог dracut.conf.d в системе нет (stage3 его не приносит; роль kernel
# создаёт его задачей — bake должен то же) — итерация 15:55.
# hostonly="no" + add_drivers btrfs — КАК В ПРОДЕ (host_vars/ai: kernel.dracut
# hostonly="no", add_drivers=[btrfs]; design D5 «full-режим»; шаблон роли
# 99-home-it.conf.j2 default hostonly=no). Прежний hostonly=yes (minimal
# initrd) вызывал интермиттирующее висение загрузки: udev не создавал by-uuid
# symlink для btrfs-корня (~12% быстрых загрузок, systemd device-unit ждал
# «no limit» вечно; матрица-6 T3/T4, T5). Full-initrd (hostonly=no) резолвит
# by-uuid надёжно — как на проде. Итерация 11:30.
install -d "$SYS_MNT/etc/dracut.conf.d"
cat > "$SYS_MNT/etc/dracut.conf.d/99-qtest.conf" <<'DC'
hostonly="no"
add_drivers+=" btrfs "
early_microcode=no
compress="xz"
DC
log "ядро: dracut"
chroot "$SYS_MNT" /bin/bash -eu -c "
dracut -f /boot/initramfs-$KVER-$BUILDSTAMP.img $KVER
" || die "dracut провалился"

# safety-копия (при единственном kver safety == текущая сборка; retention
# N=2 отработает в T6)
chroot "$SYS_MNT" /bin/bash -eu -c "
cp /boot/vmlinuz-$KVER-$BUILDSTAMP     /boot/vmlinuz-$KVER-$BUILDSTAMP.safety
cp /boot/initramfs-$KVER-$BUILDSTAMP.img /boot/initramfs-$KVER-$BUILDSTAMP.img.safety
"

# --- 8. grub: цепочка main -> esp-fb -> safety --------------------------------
# Кандидат (b) T7 по умолчанию: main читает подтом через путь ($root)/root/boot
# (GRUB видит btrfs-subvol как каталог FS-tree). T7 (5.7) сравнит кандидатов.
# ВАЖНО (урок полигона 22.12): синтаксис device-spec — переменная только в
# форме ($root); голый (root) GRUB парсит как NET-устройство («no server is
# specified», net.c) и запись молча падает. В heredoc без кавычек $root
# экранируется как \$root (иначе раскроется оболочкой livecd в пустоту).
log "grub: рендер grub.cfg"
# Зеркало production-шаблона (roles/grub2/.../grub.cfg.j2): load_env+recordfail
# (D7: предыдущая загрузка не завершилась -> default=safety), fallback=1
# (file not found -> переход на следующую запись — штатная деградация D1).
cat > "$SYS_MNT/root/grub-testbed.cfg" <<GCFG
if [ -s \$prefix/grubenv ]; then
  load_env
fi
set timeout=5
set fallback=1
if [ "x\${recordfail}" = "x1" ]; then
  set default=2
else
  set default=0
fi
menuentry "main (pool btrfs subvol root)" {
    set recordfail=1
    save_env recordfail
    search --fs-uuid --set=root $POOL_UUID
    linux (\$root)/root/boot/vmlinuz-$KVER-$BUILDSTAMP root=UUID=$POOL_UUID rootflags=subvol=root rw console=ttyS0,115200n8 qtst.entry=main
    initrd (\$root)/root/boot/initramfs-$KVER-$BUILDSTAMP.img
}
menuentry "esp-fb (вторая флешка)" {
    set recordfail=1
    save_env recordfail
    search --label ESPQTST2 --set=fb
    linux (\$fb)/boot/vmlinuz-$KVER-$BUILDSTAMP root=UUID=$POOL_UUID rootflags=subvol=root rw console=ttyS0,115200n8 qtst.entry=esp-fb
    initrd (\$fb)/boot/initramfs-$KVER-$BUILDSTAMP.img
}
menuentry "safety (предыдущая сборка)" {
    set recordfail=1
    save_env recordfail
    search --fs-uuid --set=root $POOL_UUID
    linux (\$root)/root/boot/vmlinuz-$KVER-$BUILDSTAMP.safety root=UUID=$POOL_UUID rootflags=subvol=root rw console=ttyS0,115200n8 qtst.entry=safety
    initrd (\$root)/root/boot/initramfs-$KVER-$BUILDSTAMP.img.safety
}
GCFG

# ESP-копии ядер (esp-fb-запись читает их со второй флешки)
copy_esp() { # <part>
    mount "$1" "$ESP_MNT"
    install -d "$ESP_MNT/boot"
    cp "$SYS_MNT/boot/vmlinuz-$KVER-$BUILDSTAMP"     "$ESP_MNT/boot/"
    cp "$SYS_MNT/boot/initramfs-$KVER-$BUILDSTAMP.img" "$ESP_MNT/boot/"
    sync
    umount "$ESP_MNT"
}

if [ "$FIRMWARE" = "seabios" ]; then
    log "grub (BIOS): i386-pc в MBR обеих флешек"
    chroot "$SYS_MNT" /bin/bash -eu -c "
mkdir -p /efi
mount '$ESP1_PART' /efi
install -d /efi/grub
install -m644 /root/grub-testbed.cfg /efi/grub/grub.cfg
grub-editenv /efi/grub/grubenv create 2>/dev/null || true
grub-install --target=i386-pc --boot-directory=/efi '$FLASH0' || exit 1
umount /efi
" || die "grub-install (BIOS, flash0) провалился"
    # flash1: свой раздел/лейбл + те же файлы + свой MBR (не клонируем dd'ом —
    # FAT-id/лейбл должны отличаться)
    F1PART="${FLASH1}1"
    mount "$F1PART" "$ESP_MNT"
    install -d "$ESP_MNT/grub" "$ESP_MNT/boot"
    cp "$SYS_MNT/root/grub-testbed.cfg" "$ESP_MNT/grub/grub.cfg"
    cp "$SYS_MNT/boot/vmlinuz-$KVER-$BUILDSTAMP" "$ESP_MNT/boot/"
    cp "$SYS_MNT/boot/initramfs-$KVER-$BUILDSTAMP.img" "$ESP_MNT/boot/"
    grub-editenv "$ESP_MNT/grub/grubenv" create 2>/dev/null || true
    sync
    umount "$ESP_MNT"
    chroot "$SYS_MNT" /bin/bash -eu -c "
mkdir -p /efi
mount '$F1PART' /efi
grub-install --target=i386-pc --boot-directory=/efi '$FLASH1' || exit 1
umount /efi
" || die "grub-install (BIOS, flash1) провалился"
else
    log "grub (UEFI): x86_64-efi на обе флешки (+removable fallback)"
    chroot "$SYS_MNT" /bin/bash -eu -c "
mkdir -p /efi
mount '$ESP1_PART' /efi
install -d /efi/grub
install -m644 /root/grub-testbed.cfg /efi/grub/grub.cfg
grub-editenv /efi/grub/grubenv create 2>/dev/null || true
grub-install --target=x86_64-efi --efi-directory=/efi --boot-directory=/efi --no-nvram || exit 1
grub-install --target=x86_64-efi --efi-directory=/efi --boot-directory=/efi --no-nvram --removable || exit 1
umount /efi
mkdir -p /efi
mount '$ESP2_PART' /efi
install -d /efi/grub
install -m644 /root/grub-testbed.cfg /efi/grub/grub.cfg
grub-editenv /efi/grub/grubenv create 2>/dev/null || true
grub-install --target=x86_64-efi --efi-directory=/efi --boot-directory=/efi --no-nvram --removable || exit 1
umount /efi
" || die "grub-install (UEFI) провалился"
fi

copy_esp "$ESP1_PART"
copy_esp "$ESP2_PART"

# гейт: sha256 пул == ESP1 == ESP2 (зеркало esp-sync.sh; D8)
log "гейт: sha256 vmlinuz/initramfs пул==ESP1==ESP2"
for esp in "$ESP1_PART" "$ESP2_PART"; do
    mount "$esp" "$ESP_MNT"
    for f in "vmlinuz-$KVER-$BUILDSTAMP" "initramfs-$KVER-$BUILDSTAMP.img"; do
        a="$(sha256sum "$SYS_MNT/boot/$f" | awk '{print $1}')"
        b="$(sha256sum "$ESP_MNT/boot/$f" | awk '{print $1}')"
        [ "$a" = "$b" ] || die "sha256 расхождение ($esp): $f"
    done
    umount "$ESP_MNT"
done

# --- 9. manifest (на консоль; host: bake-drive.py -> manifest.yaml) -----------
log "manifest"
printf '__MANIFEST_BEGIN__\n'
printf 'model: %s\n' "$MODEL"
printf 'firmware: %s\n' "$FIRMWARE"
printf 'kernel_release: %s\n' "$KVER"
printf 'buildstamp: %s\n' "$BUILDSTAMP"
printf 'stage3: %s\n' "$(basename "$STAGE3")"
printf 'pool_uuid: %s\n' "$POOL_UUID"
printf 'pool_serials: [%s]\n' "$(printf '%s' "$POOL_SERIALS" | tr ' ' ',')"
printf 'flash_serials: [%s]\n' "$(printf '%s' "$FLASH_SERIALS" | tr ' ' ',')"
printf 'artifacts:\n'
for f in "vmlinuz-$KVER-$BUILDSTAMP" "initramfs-$KVER-$BUILDSTAMP.img"; do
    printf '  %s:\n' "$f"
    printf '    pool: %s\n' "$(sha256sum "$SYS_MNT/boot/$f" | awk '{print $1}')"
done
printf 'subvolumes:\n'
btrfs subvolume list "$POOL_MNT" | sed 's/^/  /' || true
printf '__MANIFEST_END__\n'

# --- 10. финал ------------------------------------------------------------------
sync
for m in run sys proc dev; do umount -R "$SYS_MNT/$m" 2>/dev/null || true; done
umount "$SYS_MNT" 2>/dev/null || true
umount "$POOL_MNT" 2>/dev/null || true
log "ГОТОВО: $KVER $BUILDSTAMP"
# маркер __BAKE_RC__=0 печатает EXIT-trap (единая точка)
exit 0