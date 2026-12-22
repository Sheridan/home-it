#!/bin/bash
# bash-тест retention-логики kernel-retention.sh на фиктивном каталоге
# (проверка задачи 3.4 openspec change kernel-update-automation; та же база —
# для проверки задачи 4.3).
#
# Сценарии:
#   1. --dry-run: план печатается, файлы не трогаются;
#   2. реальный прогон (N=2): остаются top-2 сборки + safety (последняя сборка
#      предыдущего kver) + legacy running-ядра + файлы вне паттернов;
#      кладбище (.bak-*, .old, legacy чужих версий) удаляется;
#   3. --protect: защищённый файл выживает, его собратья — нет;
#   4. --keep 1: остаётся top-1 + safety + protected-множество.
#
# Запуск: tools/test-kernel-retention.sh  (exit 0 — все сценарии зелёные)
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RETENTION="$REPO_ROOT/roles/kernel/files/kernel-retention.sh"
[ -f "$RETENTION" ] || { printf 'нет скрипта: %s\n' "$RETENTION" >&2; exit 1; }

KRA=6.99.1-test   # самый свежий kver (4 сборки)
KRB=6.98.1-test   # предыдущий kver (2 сборки) -> safety
KRUN=6.97.1-test  # «running» ядро (legacy-именование)
KOLD=6.96.1-test  # древняя версия (кладбище)

STAMPS_A=(2026_01_01-00_00_01 2026_01_01-00_00_02 2026_01_01-00_00_03 2026_01_01-00_00_04)
STAMPS_B=(2025_12_31-00_00_01 2025_12_31-00_00_02)

fail() { printf 'TEST FAIL: %s\n' "$*" >&2; exit 1; }

setup_dir() {
    local d="$1"
    rm -rf -- "$d"
    mkdir -p "$d/grub" "$d/lost+found"
    touch "$d/grub/theme.txt" "$d/lost+found/keepme" "$d/amd-uc.img" "$d/intel-uc.img"
    local s
    for s in "${STAMPS_A[@]}"; do
        touch "$d/vmlinuz-$KRA-$s" "$d/initramfs-$KRA-$s.img" \
              "$d/System.map-$KRA-$s" "$d/config-$KRA-$s"
    done
    for s in "${STAMPS_B[@]}"; do
        touch "$d/vmlinuz-$KRB-$s" "$d/initramfs-$KRB-$s.img" \
              "$d/System.map-$KRB-$s" "$d/config-$KRB-$s"
    done
    # legacy running-ядро (стиль ai/gate: без buildstamp)
    touch "$d/kernel-$KRUN" "$d/initramfs-genkernel-x86_64-$KRUN" \
          "$d/config-$KRUN" "$d/System.map-$KRUN"
    # кладбище: ручные .bak-копии, .old, legacy чужой версии
    touch "$d/vmlinuz-$KRA-2025_12_30-00_00_00.bak-20260101"
    touch "$d/initramfs-$KRA-2026_01_01-00_00_02.img.bak-x"
    touch "$d/vmlinuz-$KOLD" "$d/vmlinuz-$KOLD.old" \
          "$d/initramfs-genkernel-x86_64-$KOLD"
}

list_files() {
    (cd "$1" && find . -type f | sed 's|^\./||' | LC_ALL=C sort)
}

expected_default() {
    cat <<EOF
amd-uc.img
config-$KRUN
config-$KRB-2025_12_31-00_00_02
config-$KRA-2026_01_01-00_00_03
config-$KRA-2026_01_01-00_00_04
grub/theme.txt
initramfs-$KRB-2025_12_31-00_00_02.img
initramfs-$KRA-2026_01_01-00_00_03.img
initramfs-$KRA-2026_01_01-00_00_04.img
initramfs-genkernel-x86_64-$KRUN
intel-uc.img
kernel-$KRUN
lost+found/keepme
System.map-$KRUN
System.map-$KRB-2025_12_31-00_00_02
System.map-$KRA-2026_01_01-00_00_03
System.map-$KRA-2026_01_01-00_00_04
vmlinuz-$KRB-2025_12_31-00_00_02
vmlinuz-$KRA-2026_01_01-00_00_03
vmlinuz-$KRA-2026_01_01-00_00_04
EOF
}

TMP="$(mktemp -d /tmp/opencode/retention-test.XXXXXX)"
trap 'rm -rf -- "$TMP"' EXIT

# --- Сценарий 1: dry-run не мутирует -----------------------------------------
D1="$TMP/d1"
setup_dir "$D1"
before="$(list_files "$D1")"
out="$TMP/d1.out"
bash "$RETENTION" --boot-dir "$D1" --kver "$KRUN" --dry-run >"$out"
after="$(list_files "$D1")"
[ "$before" = "$after" ] || fail "dry-run изменил каталог"
grep -q "DELETE" "$out" || fail "dry-run: нет DELETE в плане"
grep -q "vmlinuz-$KRA-2026_01_01-00_00_01" "$out" || fail "dry-run: старой сборки нет в плане"
grep -q "KEEP" "$out" || fail "dry-run: нет KEEP в плане"
printf 'scenario 1 (dry-run): OK\n'

# --- Сценарий 2: реальный прогон N=2 ------------------------------------------
D2="$TMP/d2"
setup_dir "$D2"
bash "$RETENTION" --boot-dir "$D2" --kver "$KRUN" >"$TMP/d2.out"
actual="$(list_files "$D2")"
expected="$(expected_default | LC_ALL=C sort)"
if [ "$actual" != "$expected" ]; then
    diff <(printf '%s\n' "$expected") <(printf '%s\n' "$actual") >&2 || true
    fail "сценарий 2: набор файлов != ожидаемого (N=2+safety)"
fi
printf 'scenario 2 (real, N=2+safety): OK\n'

# --- Сценарий 3: --protect переживает -----------------------------------------
D3="$TMP/d3"
setup_dir "$D3"
bash "$RETENTION" --boot-dir "$D3" --kver "$KRUN" \
    --protect "$D3/vmlinuz-$KRB-2025_12_31-00_00_01" >"$TMP/d3.out"
[ -f "$D3/vmlinuz-$KRB-2025_12_31-00_00_01" ] || fail "сценарий 3: protected-файл удалён"
[ ! -f "$D3/initramfs-$KRB-2025_12_31-00_00_01.img" ] || fail "сценарий 3: собратья protected-файла не удалены"
printf 'scenario 3 (--protect): OK\n'

# --- Сценарий 4: --keep 1 ------------------------------------------------------
D4="$TMP/d4"
setup_dir "$D4"
bash "$RETENTION" --boot-dir "$D4" --keep 1 --kver "$KRUN" >"$TMP/d4.out"
[ ! -f "$D4/vmlinuz-$KRA-2026_01_01-00_00_03" ] || fail "сценарий 4: сборка 03 должна быть удалена при keep=1"
[ -f "$D4/vmlinuz-$KRA-2026_01_01-00_00_04" ] || fail "сценарий 4: top-1 сборка удалена"
[ -f "$D4/vmlinuz-$KRB-2025_12_31-00_00_02" ] || fail "сценарий 4: safety-сборка удалена"
printf 'scenario 4 (--keep 1): OK\n'

printf 'RETENTION_TEST_OK\n'