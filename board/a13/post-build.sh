#!/bin/sh
set -e

TARGET_DIR="$1"

# Добавляем консоль на экран (tty1) в дополнение к serial getty (настраивается через BR2_TARGET_GENERIC_GETTY_PORT)
if [ -f "$TARGET_DIR/etc/inittab" ]; then
    grep -q "^tty1::" "$TARGET_DIR/etc/inittab" || \
        echo "tty1::respawn:/sbin/getty -L tty1 0 vt100" >> "$TARGET_DIR/etc/inittab"
fi
