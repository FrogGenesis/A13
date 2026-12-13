#!/bin/sh
set -e

TARGET_DIR="$1"
BOARD_DIR="$(dirname "$0")"
IMAGES_DIR="${BINARIES_DIR:-$TARGET_DIR/../images}"
HOST_BIN="$(cd "$TARGET_DIR/../host/bin" 2>/dev/null && pwd || true)"

[ -n "$HOST_BIN" ] && export PATH="$HOST_BIN:$PATH"

# Автозапуск Midnight Commander на экране планшета (tty1) без ввода пароля
if [ -f "$TARGET_DIR/etc/inittab" ]; then
    sed -i '/^tty1::/d' "$TARGET_DIR/etc/inittab"
    echo 'tty1::respawn:/bin/sh -c "HOME=/root TERM=linux exec /usr/bin/mc </dev/tty1 >/dev/tty1 2>&1"' >> "$TARGET_DIR/etc/inittab"
fi

# Собираем boot.scr из boot.cmd в каталог образов для genimage
if [ -f "$BOARD_DIR/boot.cmd" ]; then
    mkdir -p "$IMAGES_DIR"
    mkimage -A arm -O linux -T script -C none -d "$BOARD_DIR/boot.cmd" "$IMAGES_DIR/boot.scr"
fi

cat << 'EOF' > "${TARGET_DIR}/etc/init.d/S10lcd"
#!/bin/sh
case "$1" in
  start)
    (
      for i in $(seq 1 30); do
        if grep -q "sun4i-drm" /proc/fb 2>/dev/null; then
          sleep 1
          devmem 0x01c0c088 32 0x10ffffff
          if [ -f /etc/backlight.conf ]; then
            VAL=$(cat /etc/backlight.conf)
            [ -n "$VAL" ] && echo "$VAL" > /sys/class/backlight/backlight/brightness 2>/dev/null
          fi
          break
        fi
        sleep 1
      done
    ) &
    ;;
esac
EOF
chmod +x "${TARGET_DIR}/etc/init.d/S10lcd"