#!/bin/bash
# vm.sh — общая сборка аргументов qemu-system-x86_64 для bake/run полигона
# (openspec change kernel-update-automation, задачи 5.3–5.5).
#
# Единственный источник qemu-команды полигона: bake.sh и run.sh собирают
# аргументы через эти хелперы. Изоляция (spec tests/qemu-testbed): только
# файлы .qemu/, user-mode сеть (slirp) + hostfwd ssh, единственная
# host-аппаратура — KVM.
#
# Хелперы дописывают аргументы в массив, переданный по имени (nameref):
#   QEMU_ARGS=()
#   vm_firmware_args ai "$run_dir" QEMU_ARGS
#   vm_disk_args "$run_dir/pool-0.qcow2" QTST-POOL-0 "" QEMU_ARGS
#   "${QEMU_ARGS[@]}"

QEMU_BIN="${QEMU_BIN:-qemu-system-x86_64}"

# vm_firmware_args <model> <run_dir> <array-name>
# OVMF: pflash code (readonly из системных прошивок) + копия vars на прогон
# (NVRAM мутурирует при загрузке — база не трогается, run изолирован).
# SeaBIOS: встроен в qemu-system-x86_64 (machine pc/q35), аргументов нет.
# shellcheck disable=SC2178  # nameref на массив вызывающего — ложное срабатывание
vm_firmware_args() {
    local model="$1" run_dir="$2" arr="$3" fw code vars_tpl
    local -n _a="$arr"
    fw="${QTO_FIRMWARE:-seabios}"
    case "$fw" in
        ovmf)
            code="${QTO_OVMF_CODE:-}"
            vars_tpl="${QTO_OVMF_VARS_TEMPLATE:-}"
            if [ ! -r "$code" ] || [ ! -r "$vars_tpl" ]; then
                printf 'vm: не найдены OVMF-прошивки (%s / %s) — нужен sys-firmware/edk2-bin\n' \
                    "$code" "$vars_tpl" >&2
                return 1
            fi
            cp -- "$vars_tpl" "$run_dir/ovmf-vars.fd"
            _a+=(
                -drive "if=pflash,format=raw,unit=0,file=$code,readonly=on"
                -drive "if=pflash,format=raw,unit=1,file=$run_dir/ovmf-vars.fd"
            )
            ;;
        seabios|"")
            ;;
        *)
            printf 'vm: неизвестная прошивка: %s\n' "$fw" >&2
            return 1
            ;;
    esac
}

# vm_disk_args <file.qcow2> <QTST-серийник> <bus: virtio|sata> [mode] <array-name>
# серийник виден гостю в lsblk SERIAL — по нему работают guards (allowlist
# QTST-*) и резолв без sdX (правило D8).
# sata: свой ahci-контроллер на диск (порт .0) — «эмуляция флешки» (D9);
# virtio: пул-диски (производительность; серийник тоже виден).
# shellcheck disable=SC2178  # nameref на массив вызывающего — ложное срабатывание
vm_disk_args() {
    local file="$1" serial="$2" bus="$3" mode="${4:-}" arr="$5" extra=""
    local -n _a="$arr"
    case "$mode" in
        readonly) extra="readonly=on" ;;
        removable) extra="removable=on" ;;
        "") ;;
        *) printf 'vm_disk_args: неизвестный режим: %s\n' "$mode" >&2; return 1 ;;
    esac
    local drv="file=$file,if=none,id=drv-$serial,format=qcow2"
    [ -n "$extra" ] && drv="$drv,$extra"
    _a+=(-drive "$drv")
    case "$bus" in
        virtio)
            # id=vblk-<serial> — сценарии T4/T5 делают device_del по нему
            _a+=(-device "virtio-blk-pci,drive=drv-$serial,serial=$serial,id=vblk-$serial")
            ;;
        sata)
            _a+=(
                -device "ahci,id=ahci-$serial"
                # id=hd-<serial> — сценарий T4 делает device_del по нему
                -device "ide-hd,drive=drv-$serial,bus=ahci-$serial.0,serial=$serial,id=hd-$serial"
            )
            ;;
        *)
            printf 'vm_disk_args: неизвестная шина: %s\n' "$bus" >&2
            return 1
            ;;
    esac
}

# vm_cdrom_args <file.iso> <array-name> [id-суффикс]
# SATA CD-ROM на своём ahci (второй -cdrom/qemu legacy-шине не доверяем).
# shellcheck disable=SC2178,SC2054  # nameref-массив; перечисление аргументов
vm_cdrom_args() {
    local file="$1" arr="$2" sfx="${3:-cd0}"
    local -n _a="$arr"
    _a+=(
        -drive "file=$file,if=none,id=drv-$sfx,format=raw,media=cdrom,readonly=on"
        -device "ahci,id=ahci-$sfx"
        -device "ide-cd,drive=drv-$sfx,bus=ahci-$sfx.0"
    )
}

# vm_qemu_base_args <model> <run_dir> <array-name>
# Базовая машина: ресурсы из топологии, slirp-сеть с hostfwd ssh
# (порт — $QEMU_SSH_PORT, выбирает run.sh; для bake не нужен — задел),
# serial unix-сокет + logfile, QMP-сокет, daemonize + pidfile.
# shellcheck disable=SC2178,SC2054  # nameref-массив; перечисление аргументов
vm_qemu_base_args() {
    local model="$1" run_dir="$2" arr="$3"
    local -n _a="$arr"
    mkdir -p "$run_dir"
    _a+=(
        "$QEMU_BIN"
        -name "qtestbed-$model"
        -machine q35
        -m "${QTO_MEMORY_MB:-8192}"
        -smp "${QTO_CPUS:-6}"
        -cpu host
        -accel "${QTO_ACCEL:-kvm}"
        -display none
        # БЕЗ -no-reboot (урок полигона 22.12): с ним QMP system_reset И
        # guest-reboot превращаются в ВЫХОД qemu (команда принимается — {},
        # но ВМ умирает, сброса нет) — эмпирически проверено. Матрица T1/T2/
        # T3/T7/T8 целиком зависит от ребутов (T3: panic=-1 -> ребут гостя ->
        # GRUB recordfail -> safety). Цикл ребута огорожен таймаутами
        # сценариев (wait_ssh) и trap-остановкой qemu в run.sh.
        -netdev "user,id=net0,hostfwd=tcp:127.0.0.1:${QEMU_SSH_PORT:-2222}-:22"
        -device virtio-net-pci,netdev=net0
        -serial "unix:$run_dir/serial.sock,server=on,wait=off,logfile=$run_dir/serial.log"
        -qmp "unix:$run_dir/qmp.sock,server=on,wait=off"
        -pidfile "$run_dir/qemu.pid"
        -daemonize
    )
}