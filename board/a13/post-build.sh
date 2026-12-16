#!/bin/sh
set -e

TARGET_DIR="$1"
BOARD_DIR="$(dirname "$0")"
IMAGES_DIR="${BINARIES_DIR:-$TARGET_DIR/../images}"
HOST_BIN="$(cd "$TARGET_DIR/../host/bin" 2>/dev/null && pwd || true)"

[ -n "$HOST_BIN" ] && export PATH="$HOST_BIN:$PATH"

# Автозапуск Midnight Commander на экране планшета (tty1) в UTF-8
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
setfont -C /dev/tty1 UniCyr_8x16 2>/dev/null || true
clear
exec /usr/bin/mc -c
EOF
chmod +x "$TARGET_DIR/usr/bin/mc-autostart"

mkdir -p "${TARGET_DIR}/root/.config/mc"
cat << 'EOF' > "${TARGET_DIR}/root/.config/mc/ini"
[Midnight-Commander]
pause_after_run=0
confirm_exit=false
use_internal_view=true
use_internal_edit=true
mouse_move_pages=true
EOF

# Сборка boot.scr из boot.cmd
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

# Включение каналов звука при старте и настройка ALSA по умолчанию
cat << 'EOF' > "${TARGET_DIR}/etc/asound.conf"
pcm.!default {
    type plug
    slave.pcm "hw:0,0"
}
ctl.!default {
    type hw
    card 0
}
EOF

cat << 'EOF' > "${TARGET_DIR}/etc/init.d/S30audio"
#!/bin/sh
case "$1" in
  start)
    amixer cset numid=17 on >/dev/null 2>&1 || true
    amixer cset numid=8 on >/dev/null 2>&1 || true
    amixer cset numid=13 on >/dev/null 2>&1 || true
    amixer cset numid=16 on >/dev/null 2>&1 || true
    amixer cset numid=1 54 >/dev/null 2>&1 || true
    ;;
esac
EOF
chmod +x "${TARGET_DIR}/etc/init.d/S30audio"

# Автоподключение к Wi-Fi при загрузке (если включено в меню)
cat << 'EOF' > "${TARGET_DIR}/etc/init.d/S40wifi"
#!/bin/sh
case "$1" in
  start)
    (
      if [ -f /etc/wifi_autoconnect ] && [ -f /etc/wpa_supplicant.conf ]; then
        for i in $(seq 1 20); do
          if ip link show wlan0 >/dev/null 2>&1; then
            ip link set wlan0 up
            wpa_supplicant -B -i wlan0 -c /etc/wpa_supplicant.conf >/dev/null 2>&1
            udhcpc -i wlan0 -b -q >/dev/null 2>&1
            break
          fi
          sleep 1
        done
      fi
    ) &
    ;;
  stop)
    killall udhcpc wpa_supplicant 2>/dev/null || true
    ip link set wlan0 down 2>/dev/null || true
    ;;
esac
EOF
chmod +x "${TARGET_DIR}/etc/init.d/S40wifi"

# Скрипт интерактивного меню планшета (/usr/bin/tablet-menu)
cat << 'EOF' > "${TARGET_DIR}/usr/bin/tablet-menu"
#!/bin/sh
export LANG=ru_RU.UTF-8
export LC_ALL=ru_RU.UTF-8
export TERM=linux

wifi_connect() {
    if ! ip link show wlan0 >/dev/null 2>&1; then
        dialog --title "Wi-Fi" --msgbox "Адаптер wlan0 не найден!" 7 40
        return
    fi

    dialog --title "Wi-Fi" --infobox "Поиск доступных сетей Wi-Fi..." 5 42
    ip link set wlan0 up 2>/dev/null
    sleep 1

    # Сканируем и формируем список уникальных SSID
    SCAN_LIST=$(iw dev wlan0 scan 2>/dev/null | awk '
        /^[[:space:]]*SSID:/ {
            sub(/^[[:space:]]*SSID:[[:space:]]*/, "", $0)
            if (length($0) > 0 && $0 !~ /\\x00/) print $0
        }' | sort -u)

    if [ -z "$SCAN_LIST" ]; then
        dialog --title "Wi-Fi" --msgbox "Сети Wi-Fi не найдены. Попробуйте ещё раз." 7 46
        return
    fi

    # Формируем аргументы для dialog --menu
    set --
    IDX=1
    OLDIFS="$IFS"
    IFS='
'
    for NET in $SCAN_LIST; do
        set -- "$@" "$NET" "Сеть #$IDX"
        IDX=$((IDX + 1))
    done
    IFS="$OLDIFS"

    SSID=$(dialog --title "Выбор сети Wi-Fi" --menu "Выберите сеть для подключения:" 16 54 8 "$@" 3>&1 1>&2 2>&3)
    [ $? -ne 0 ] && return

    PASS=$(dialog --title "Пароль Wi-Fi" --insecure --passwordbox "Введите пароль для сети:\n$SSID\n(оставьте пустым для открытой сети)" 10 50 3>&1 1>&2 2>&3)
    [ $? -ne 0 ] && return

    AUTO=$(dialog --title "Автоподключение" --checklist "Параметры подключения:" 9 52 1 \
        "auto" "Подключаться автоматически" on 3>&1 1>&2 2>&3)
    [ $? -ne 0 ] && return

    dialog --title "Wi-Fi" --infobox "Подключение к $SSID..." 5 44

    killall udhcpc wpa_supplicant 2>/dev/null || true
    sleep 1

    if [ -z "$PASS" ]; then
        cat << WPAEOF > /etc/wpa_supplicant.conf
ctrl_interface=/var/run/wpa_supplicant
network={
    ssid="$SSID"
    key_mgmt=NONE
}
WPAEOF
    else
        cat << WPAEOF > /etc/wpa_supplicant.conf
ctrl_interface=/var/run/wpa_supplicant
network={
    ssid="$SSID"
    psk="$PASS"
}
WPAEOF
    fi

    if echo "$AUTO" | grep -q "auto"; then
        echo "1" > /etc/wifi_autoconnect
    else
        rm -f /etc/wifi_autoconnect
    fi

    wpa_supplicant -B -i wlan0 -c /etc/wpa_supplicant.conf >/dev/null 2>&1
    sleep 3
    udhcpc -i wlan0 -n -q -t 5 >/dev/null 2>&1

    IP=$(ip -4 addr show wlan0 2>/dev/null | awk '/inet / {print $2}' | head -n 1)
    if [ -n "$IP" ]; then
        dialog --title "Wi-Fi подключён" --msgbox "Сеть: $SSID\nIP-адрес: $IP\nАвтозапуск: $([ -f /etc/wifi_autoconnect ] && echo 'Да' || echo 'Нет')" 9 50
    else
        dialog --title "Ошибка Wi-Fi" --msgbox "Не удалось подключиться к $SSID.\nПроверьте правильность пароля." 8 46
    fi
}

wifi_disconnect() {
    killall udhcpc wpa_supplicant 2>/dev/null || true
    ip addr flush dev wlan0 2>/dev/null || true
    ip link set wlan0 down 2>/dev/null || true
    rm -f /etc/wifi_autoconnect
    dialog --title "Wi-Fi" --msgbox "Соединение Wi-Fi отключено.\nАвтоподключение при загрузке снято." 8 46
}

wifi_status() {
    LINK=$(iw dev wlan0 link 2>/dev/null)
    IP=$(ip -4 addr show wlan0 2>/dev/null | awk '/inet / {print $2}' | head -n 1)
    AUTO=$([ -f /etc/wifi_autoconnect ] && echo "Включено" || echo "Отключено")
    if echo "$LINK" | grep -q "Connected to"; then
        SSID=$(echo "$LINK" | awk '/SSID:/ {sub(/^[[:space:]]*SSID:[[:space:]]*/, ""); print}')
        SIG=$(echo "$LINK" | awk '/signal:/ {print $2 " " $3}')
        dialog --title "Статус Wi-Fi" --msgbox "Состояние: Подключено\nСеть: $SSID\nСигнал: $SIG\nIP-адрес: ${IP:-нет}\nАвтозапуск: $AUTO" 10 48
    else
        dialog --title "Статус Wi-Fi" --msgbox "Состояние: Не подключено\nАвтозапуск: $AUTO" 8 42
    fi
}

wifi_menu() {
    while true; do
        CHOICE=$(dialog --title "Управление Wi-Fi" --menu "Выберите действие:" 13 48 4 \
            "1" "Найти и подключиться к сети" \
            "2" "Статус подключения" \
            "3" "Отключиться от сети" \
            "0" "Назад в главное меню" 3>&1 1>&2 2>&3)
        [ $? -ne 0 ] && break
        case "$CHOICE" in
            1) wifi_connect ;;
            2) wifi_status ;;
            3) wifi_disconnect ;;
            0) break ;;
        esac
    done
}

main_menu() {
    while true; do
        CHOICE=$(dialog --title "Меню планшета P7110" --menu "Выберите раздел:" 15 48 7 \
            "1" "Wi-Fi (Сети и подключение)" \
            "2" "Настройки" \
            "3" "Архиватор" \
            "4" "Мультимедиа" \
            "5" "Система" \
            "6" "О сборке" \
            "0" "Вернуться в Midnight Commander" 3>&1 1>&2 2>&3)
        [ $? -ne 0 ] && break
        case "$CHOICE" in
            1) wifi_menu ;;
            2) dialog --title "Настройки" --msgbox "Раздел «Настройки» в разработке.\n(Яркость, звук, дата и время)" 8 46 ;;
            3) dialog --title "Архиватор" --msgbox "Раздел «Архиватор» в разработке." 7 42 ;;
            4) dialog --title "Мультимедиа" --msgbox "Раздел «Мультимедиа» в разработке." 7 42 ;;
            5) dialog --title "Система" --msgbox "Раздел «Система» в разработке." 7 42 ;;
            6) dialog --title "О сборке" --msgbox "Раздел «О сборке» в разработке." 7 42 ;;
            0) break ;;
        esac
    done
}

case "$1" in
    wifi) wifi_menu ;;
    settings) dialog --title "Настройки" --msgbox "Раздел «Настройки» в разработке." 7 42 ;;
    archive) dialog --title "Архиватор" --msgbox "Раздел «Архиватор» в разработке." 7 42 ;;
    media) dialog --title "Мультимедиа" --msgbox "Раздел «Мультимедиа» в разработке." 7 42 ;;
    system) dialog --title "Система" --msgbox "Раздел «Система» в разработке." 7 42 ;;
    about) dialog --title "О сборке" --msgbox "Раздел «О сборке» в разработке." 7 42 ;;
    *) main_menu ;;
esac
EOF
chmod +x "${TARGET_DIR}/usr/bin/tablet-menu"

# 8. Привязка пунктов меню к клавише F2 в Midnight Commander (/root/.config/mc/menu)
mkdir -p "${TARGET_DIR}/root/.config/mc"
cat << 'EOF' > "${TARGET_DIR}/root/.config/mc/menu"
shell_patterns=0

w       Wi-Fi (Сети и подключение)
        /usr/bin/tablet-menu wifi

s       Настройки
        /usr/bin/tablet-menu settings

a       Архиватор
        /usr/bin/tablet-menu archive

m       Мультимедиа
        /usr/bin/tablet-menu media

i       Система
        /usr/bin/tablet-menu system

o       О сборке
        /usr/bin/tablet-menu about
EOF
