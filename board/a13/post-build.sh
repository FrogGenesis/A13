#!/bin/sh
set -e

TARGET_DIR="$1"
BOARD_DIR="$(dirname "$0")"
IMAGES_DIR="${BINARIES_DIR:-$TARGET_DIR/../images}"
HOST_BIN="$(cd "$TARGET_DIR/../host/bin" 2>/dev/null && pwd || true)"

[ -n "$HOST_BIN" ] && export PATH="$HOST_BIN:$PATH"

# Автозапуск Midnight Commander на экране планшета (tty1) в UTF-8 без наложения окон
if [ -f "$TARGET_DIR/etc/inittab" ]; then
    sed -i '/^tty1::/d' "$TARGET_DIR/etc/inittab"
    echo 'tty1::respawn:/sbin/getty -n -l /usr/bin/mc-autostart -L tty1 0 linux' >> "$TARGET_DIR/etc/inittab"
fi

cat << 'EOF' > "$TARGET_DIR/usr/bin/mc-autostart"
#!/bin/sh
export HOME=/root
export LANG=ru_RU.UTF-8
export LC_ALL=ru_RU.UTF-8
export TERM=linux
printf '\033%%G'
clear
exec /usr/bin/mc -c
EOF
chmod +x "$TARGET_DIR/usr/bin/mc-autostart"

# Собираем boot.scr из boot.cmd в каталог образов для genimage
if [ -f "$BOARD_DIR/boot.cmd" ]; then
    mkdir -p "$IMAGES_DIR"
    mkimage -A arm -O linux -T script -C none -d "$BOARD_DIR/boot.cmd" "$IMAGES_DIR/boot.scr"
fi

# Инициализация дисплея и яркости подсветки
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

# Автозапуск демона курсора мыши gpm (подхватывает любую USB-мышь на лету)
cat << 'EOF' > "${TARGET_DIR}/etc/init.d/S20gpm"
#!/bin/sh
case "$1" in
  start)
    /usr/sbin/gpm -m /dev/input/mice -t imps2 &
    ;;
  stop)
    killall gpm 2>/dev/null || true
    ;;
esac
EOF
chmod +x "${TARGET_DIR}/etc/init.d/S20gpm"
