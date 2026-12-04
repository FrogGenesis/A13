#!/bin/sh
set -e

TARGET_DIR="$1"

# Добавляем консоль на экран (tty1) в дополнение к UART (ttyS0)
if [ -f "$TARGET_DIR/etc/inittab" ]; then
    grep -q "^tty1::" "$TARGET_DIR/etc/inittab" || \
        echo "tty1::respawn:/sbin/getty -L tty1 0 vt100" >> "$TARGET_DIR/etc/inittab"
fi
