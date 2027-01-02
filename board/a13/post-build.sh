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
[ -f /etc/TZ ] && export TZ=$(cat /etc/TZ)
printf '\033%%G'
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

echo "EET-2EEST,M3.5.0/3,M10.5.0/4" > "${TARGET_DIR}/etc/TZ"

# Сборка boot.scr из boot.cmd
if [ -f "$BOARD_DIR/boot.cmd" ]; then
    mkdir -p "$IMAGES_DIR"
    mkimage -A arm -O linux -T script -C none -d "$BOARD_DIR/boot.cmd" "$IMAGES_DIR/boot.scr"
fi

# Инициализация дисплея, шрифта кириллицы, яркости подсветки и энергосбережения
cat << 'EOF' > "${TARGET_DIR}/etc/init.d/S10lcd"
#!/bin/sh
case "$1" in
  start)
    (
      for i in $(seq 1 30); do
        if grep -q "sun4i-drm" /proc/fb 2>/dev/null; then
          sleep 1
          devmem 0x01c0c088 32 0x10ffffff
          setfont -C /dev/tty1 UniCyr_8x16 2>/dev/null || true
          if [ -f /etc/backlight.conf ]; then
            VAL=$(cat /etc/backlight.conf)
            [ -n "$VAL" ] && echo "$VAL" > /sys/class/backlight/backlight/brightness 2>/dev/null
          fi
          if [ -f /etc/blank.conf ]; then
            BLK=$(cat /etc/blank.conf)
            [ -n "$BLK" ] && printf "\033[9;%s]" "$BLK" > /dev/tty1 2>/dev/null || true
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
    i=0
    while [ ! -e /dev/input/mice ] && [ $i -lt 20 ]; do
      sleep 0.1
      i=$((i + 1))
    done
    /usr/sbin/gpm -m /dev/input/mice -t imps2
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
[ -f /etc/TZ ] && export TZ=$(cat /etc/TZ)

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
            "0" "Выход" 3>&1 1>&2 2>&3)
        [ $? -ne 0 ] && exit 0
        case "$CHOICE" in
            1) wifi_connect ;;
            2) wifi_status ;;
            3) wifi_disconnect ;;
            0) return ;;
        esac
    done
}

brightness_menu() {
    BL_PATH="/sys/class/backlight/backlight"
    if [ ! -d "$BL_PATH" ]; then
        dialog --title "Яркость" --msgbox "Управление подсветкой не найдено!" 7 44
        return
    fi
    CUR=$(cat "$BL_PATH/brightness" 2>/dev/null || echo "100")
    CHOICE=$(dialog --title "Яркость подсветки" --menu "Текущий уровень: ${CUR}%\nВыберите яркость экрана:" 14 44 5 \
        "1" "25%  (Низкая)" \
        "2" "50%  (Средняя)" \
        "3" "75%  (Высокая)" \
        "4" "100% (Максимальная)" \
        "0" "Назад" 3>&1 1>&2 2>&3)
    [ $? -ne 0 ] && exit 0
    case "$CHOICE" in
        1) LVL="25" ;;
        2) LVL="50" ;;
        3) LVL="75" ;;
        4) LVL="100" ;;
        0) return ;;
    esac
    echo "$LVL" > "$BL_PATH/brightness" 2>/dev/null
    echo "$LVL" > /etc/backlight.conf
    dialog --title "Яркость подсветки" --msgbox "Установлена яркость: ${LVL}%\nСохранено для следующей загрузки." 8 44
}

timezone_menu() {
    CUR_TZ=$(cat /etc/TZ 2>/dev/null || echo "EET-2EEST,M3.5.0/3,M10.5.0/4")
    case "$CUR_TZ" in
        "UTC0") CUR_NAME="UTC+0 (Всемирное время)" ;;
        "CET-1CEST,M3.5.0,M10.5.0/3") CUR_NAME="UTC+1/+2 (Центральная Европа)" ;;
        "EET-2EEST,M3.5.0/3,M10.5.0/4") CUR_NAME="UTC+2/+3 (Киев / Восточная Европа)" ;;
        "MSK-3") CUR_NAME="UTC+3 (Минск / Москва)" ;;
        "SAMT-4") CUR_NAME="UTC+4 (Самара / Баку / Тбилиси)" ;;
        "YEKT-5") CUR_NAME="UTC+5 (Екатеринбург / Ташкент)" ;;
        *) CUR_NAME="$CUR_TZ" ;;
    esac

    TZ_SEL=$(dialog --title "Часовой пояс" --menu "Текущий пояс: $CUR_NAME\nВыберите часовой пояс:" 16 56 7 \
        "UTC0" "UTC+0 (Всемирное время)" \
        "CET-1CEST,M3.5.0,M10.5.0/3" "UTC+1/+2 (Центральная Европа)" \
        "EET-2EEST,M3.5.0/3,M10.5.0/4" "UTC+2/+3 (Киев / Восточная Европа)" \
        "MSK-3" "UTC+3 (Минск / Москва)" \
        "SAMT-4" "UTC+4 (Самара / Баку / Тбилиси)" \
        "YEKT-5" "UTC+5 (Екатеринбург / Ташкент)" \
        "0" "Назад" 3>&1 1>&2 2>&3)
    [ $? -ne 0 ] && exit 0
    [ "$TZ_SEL" = "0" ] && return

    echo "$TZ_SEL" > /etc/TZ
    export TZ="$TZ_SEL"
    dialog --title "Часовой пояс" --msgbox "Часовой пояс сохранён.\nТекущее местное время:\n$(date '+%Y-%m-%d %H:%M:%S')" 8 46
}

datetime_menu() {
    while true; do
        [ -f /etc/TZ ] && export TZ=$(cat /etc/TZ)
        NOW=$(date "+%Y-%m-%d %H:%M:%S")
        CHOICE=$(dialog --title "Дата и время" --menu "Текущее время: $NOW" 14 52 4 \
            "1" "Установить дату и время вручную" \
            "2" "Синхронизировать по интернету" \
            "3" "Выбрать часовой пояс" \
            "0" "Назад" 3>&1 1>&2 2>&3)
        [ $? -ne 0 ] && exit 0
        case "$CHOICE" in
            1)
                NEW_DT=$(dialog --title "Ввод даты и времени" --inputbox "Введите в формате ГГГГ-ММ-ДД ЧЧ:ММ:СС" 9 48 "$NOW" 3>&1 1>&2 2>&3)
                if [ $? -eq 0 ] && [ -n "$NEW_DT" ]; then
                    if date -s "$NEW_DT" >/dev/null 2>&1; then
                        hwclock -w -u 2>/dev/null || true
                        dialog --title "Дата и время" --msgbox "Время установлено и записано в часы RTC:\n$(date '+%Y-%m-%d %H:%M:%S')" 8 48
                    else
                        dialog --title "Ошибка" --msgbox "Неверный формат даты/времени!" 7 40
                    fi
                fi
                ;;
            2)
                dialog --title "Синхронизация" --infobox "Запрос точного времени..." 5 38
                HTTP_DATE=$(wget -q -S -T 5 -O /dev/null http://google.com 2>&1 | awk '/^[[:space:]]*Date:/ {
                    m["Jan"]="01"; m["Feb"]="02"; m["Mar"]="03"; m["Apr"]="04";
                    m["May"]="05"; m["Jun"]="06"; m["Jul"]="07"; m["Aug"]="08";
                    m["Sep"]="09"; m["Oct"]="10"; m["Nov"]="11"; m["Dec"]="12";
                    printf "%s-%s-%02d %s\n", $5, m[$4], $3, $6; exit
                }')
                if [ -n "$HTTP_DATE" ] && date -u -s "$HTTP_DATE" >/dev/null 2>&1; then
                    hwclock -w -u 2>/dev/null || true
                    dialog --title "Синхронизация" --msgbox "Время синхронизировано:\n$(date '+%Y-%m-%d %H:%M:%S')" 8 46
                else
                    dialog --title "Ошибка" --msgbox "Не удалось получить время.\nПроверьте доступ в интернет." 8 44
                fi
                ;;
            3) timezone_menu ;;
            0) return ;;
        esac
    done
}

skin_menu() {
    MC_INI="/root/.config/mc/ini"
    CUR_SKIN=$(awk -F'=' '/^skin=/ {print $2}' "$MC_INI" 2>/dev/null || echo "default")
    CHOICE=$(dialog --title "Цветовая тема MC" --menu "Текущая тема: ${CUR_SKIN:-default}\nВыберите тему:" 15 54 6 \
        "1" "default" \
        "2" "gotar" \
        "3" "darkfar" \
        "4" "nicedark" \
        "5" "double-lines" \
        "0" "Назад" 3>&1 1>&2 2>&3)
    [ $? -ne 0 ] && exit 0
    case "$CHOICE" in
        1) SKIN="default" ;;
        2) SKIN="gotar" ;;
        3) SKIN="darkfar" ;;
        4) SKIN="nicedark" ;;
        5) SKIN="double-lines" ;;
        0) return ;;
    esac
    sed -i '/^skin=/d' "$MC_INI"
    sed -i "/^\[Midnight-Commander\]/a skin=$SKIN" "$MC_INI"
    killall -9 mc 2>/dev/null || true
    exit 0
}

power_menu() {
    CUR_BLK=$(cat /etc/blank.conf 2>/dev/null || echo "0")
    CHOICE=$(dialog --title "Энергосбережение" --menu "Гашение экрана при бездействии (сейчас: ${CUR_BLK} мин):" 15 54 6 \
        "1" "Не выключать экран (0 мин)" \
        "2" "Через 1 минуту" \
        "3" "Через 3 минуты" \
        "4" "Через 5 минут" \
        "5" "Через 10 минут" \
        "0" "Назад" 3>&1 1>&2 2>&3)
    [ $? -ne 0 ] && exit 0
    case "$CHOICE" in
        1) BLK="0" ;;
        2) BLK="1" ;;
        3) BLK="3" ;;
        4) BLK="5" ;;
        5) BLK="10" ;;
        0) return ;;
    esac
    echo "$BLK" > /etc/blank.conf
    printf "\033[9;%s]" "$BLK" > /dev/tty1 2>/dev/null || true
    dialog --title "Энергосбережение" --msgbox "Таймер гашения экрана установлен: ${BLK} мин." 7 48
}

sound_test() {
    dialog --title "Тест звука" --infobox "Воспроизведение звукового сигнала..." 5 44
    awk 'BEGIN {
        for (i = 0; i < 66000; i++) {
            p = (i < 33000) ? 44 : 28;
            v = ((i % p) < (p / 2)) ? "\x20\x30" : "\xe0\xcf";
            printf "%s%s", v, v;
        }
    }' | aplay -q -f S16_LE -r 44100 -c 2 2>/dev/null || true
}

settings_menu() {
    while true; do
        CHOICE=$(dialog --title "Настройки" --menu "Выберите параметр:" 16 54 7 \
            "1" "Яркость подсветки" \
            "2" "Звук (alsamixer, выход: Esc)" \
            "3" "Тест звука" \
            "4" "Дата и время" \
            "5" "Цветовая схема" \
            "6" "Энергосбережение" \
            "0" "Выход" 3>&1 1>&2 2>&3)
        [ $? -ne 0 ] && exit 0
        case "$CHOICE" in
            1) brightness_menu ;;
            2) alsamixer ;;
            3) sound_test ;;
            4) datetime_menu ;;
            5) skin_menu ;;
            6) power_menu ;;
            0) return ;;
        esac
    done
}

system_info() {
    CPU_HW=$(awk -F': ' '/Hardware/ {print $2; exit}' /proc/cpuinfo)
    [ -z "$CPU_HW" ] && CPU_HW=$(tr -d '\0' < /proc/device-tree/compatible 2>/dev/null | awk -F',' '{print $2}')
    CPU_MIPS=$(awk -F': ' '/BogoMIPS/ {print $2; exit}' /proc/cpuinfo)
    if [ -r /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq ]; then
        CPU_FREQ=$(awk '{printf "%.0f МГц", $1/1000}' /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq)
    else
        CPU_FREQ="${CPU_MIPS:-н/д} BogoMIPS"
    fi
    MEM_INFO=$(free -m | awk '/Mem:/ {printf "Использовано: %d МБ из %d МБ (свободно %d МБ)", $3, $2, $4}')
    DISK_INFO=$(df -h / | awk 'NR==2 {printf "Занято: %s из %s (%s)", $3, $2, $5}')
    UP_INFO=$(uptime | sed 's/^.*up /Работает: /; s/,  load.*//')
    IP_INFO=$(ip -4 addr show wlan0 2>/dev/null | awk '/inet / {print $2}' | head -n 1)

    BAT_DIR="/sys/class/power_supply/axp20x-battery"
    if [ -d "$BAT_DIR" ]; then
        BAT_CAP=$(cat "$BAT_DIR/capacity" 2>/dev/null || echo "н/д")
        BAT_VOLT=$(awk '{printf "%.2f В", $1/1000000}' "$BAT_DIR/voltage_now" 2>/dev/null || echo "н/д")
        BAT_STAT=$(cat "$BAT_DIR/status" 2>/dev/null)
        case "$BAT_STAT" in
            Charging) BAT_ST="заряжается" ;;
            Discharging) BAT_ST="от батареи" ;;
            Full) BAT_ST="заряжена" ;;
            *) BAT_ST="$BAT_STAT" ;;
        esac
        BAT_LINE="Батарея: ${BAT_CAP}% (${BAT_VOLT}, ${BAT_ST})"
    else
        BAT_LINE="Батарея: н/д"
    fi

    dialog --title "Информация о системе" --msgbox \
"Процессор: ${CPU_HW:-ARMv7} ($CPU_FREQ)
ОЗУ: $MEM_INFO
Диск (/): $DISK_INFO
$BAT_LINE
Wi-Fi IP: ${IP_INFO:-не подключён}
$UP_INFO" 13 58
}

dmesg_lsmod() {
    TMP="/tmp/diag_klog.txt"
    {
        echo "=== ЗАГРУЖЕННЫЕ МОДУЛИ (lsmod) ==="
        lsmod 2>&1 || true
        echo ""
        echo "=== ОШИБКИ / ПРЕДУПРЕЖДЕНИЯ DMESG ==="
        dmesg | grep -iE "err|warn|fail|axp|sunxi|drm|panel|mmc|mtd|nand|usb|rtl" | tail -n 120 || dmesg | tail -n 80
    } > "$TMP"
    dialog --title "Журнал ядра и модули" --textbox "$TMP" 24 78
    rm -f "$TMP"
}

usb_input() {
    TMP="/tmp/diag_usb.txt"
    {
        echo "=== USB УСТРОЙСТВА (lsusb) ==="
        lsusb 2>&1 || true
        echo ""
        echo "=== УСТРОЙСТВА ВВОДА (/dev/input) ==="
        ls -la /dev/input 2>&1 || true
        echo ""
        awk '/^N: Name=|^H: Handlers=/ {print}' /proc/bus/input/devices 2>/dev/null || true
    } > "$TMP"
    dialog --title "USB и устройства ввода" --textbox "$TMP" 22 76
    rm -f "$TMP"
}

storage() {
    TMP="/tmp/diag_sd.txt"
    {
        echo "=== КАРТА SD (РАЗДЕЛЫ) ==="
        lsblk -o NAME,SIZE,TYPE,MOUNTPOINT,FSTYPE 2>/dev/null || cat /proc/partitions
        echo ""
        echo "=== МЕСТО НА SD ==="
        df -h 2>/dev/null || true
    } > "$TMP"
    dialog --title "SD-карта" --textbox "$TMP" 24 78
    rm -f "$TMP"
}

reboot_confirm_menu() {
    RES=$(dialog --title "Подтверждение перезагрузки" \
        --checklist "Отметьте пункт и нажмите ОК для перезагрузки:" 10 54 1 \
        "reboot" "Перезагрузить планшет" off 3>&1 1>&2 2>&3)
    [ $? -ne 0 ] && return
    if echo "$RES" | grep -q "reboot"; then
        clear
        sync
        reboot
    else
        dialog --title "Перезагрузка" --msgbox "Отменено (галочка не установлена)." 7 44
    fi
}

poweroff_confirm_menu() {
    RES=$(dialog --title "Подтверждение выключения" \
        --checklist "Отметьте пункт и нажмите ОК для выключения:" 10 54 1 \
        "poweroff" "Выключить планшет" off 3>&1 1>&2 2>&3)
    [ $? -ne 0 ] && return
    if echo "$RES" | grep -q "poweroff"; then
        clear
        sync
        poweroff
    else
        dialog --title "Выключение" --msgbox "Отменено (галочка не установлена)." 7 44
    fi
}

system_menu() {
    while true; do
        CHOICE=$(dialog --title "Система" --menu "Выберите раздел:" 17 52 9 \
            "1" "Сводка о системе и батарее" \
            "2" "Журнал ядра (dmesg) и модули (lsmod)" \
            "3" "Диспетчер задач (htop, выход: F10/q)" \
            "4" "USB и устройства ввода (lsusb, input)" \
            "5" "Флеш-память SD (lsblk, df)" \
            "6" "Анализатор диска (ncdu, выход: q)" \
            "7" "Перезагрузить планшет..." \
            "8" "Выключить планшет..." \
            "0" "Выход" 3>&1 1>&2 2>&3)
        [ $? -ne 0 ] && exit 0
        case "$CHOICE" in
            1) system_info ;;
            2) dmesg_lsmod ;;
            3) htop ;;
            4) usb_input ;;
            5) storage ;;
            6) ncdu / ;;
            7) reboot_confirm_menu ;;
            8) poweroff_confirm_menu ;;
            0) return ;;
        esac
    done
}

diag_net_test() {
    TMP="/tmp/diag_net.txt"
    {
        echo "=== ИНТЕРФЕЙСЫ И IP ==="
        ip -br addr 2>/dev/null || ip addr
        echo ""
        echo "=== МАРШРУТЫ ==="
        ip route 2>/dev/null || route -n
        echo ""
        echo "=== PING 1.1.1.1 (3 пакета) ==="
        ping -c 3 -W 2 1.1.1.1 2>&1 || true
        echo ""
        echo "=== DNS И СКОРОСТЬ (wget 1 МБ / заголовки) ==="
        T0=$(date +%s 2>/dev/null || echo 0)
        if wget -q -T 8 -O /tmp/dl_test.bin http://speed.cloudflare.com/__down?bytes=1048576 2>/dev/null; then
            T1=$(date +%s 2>/dev/null || echo 0)
            DT=$((T1 - T0))
            [ "$DT" -le 0 ] && DT=1
            echo "Загружено 1 МБ за ~${DT} сек (~$((1024 / DT)) КБ/с)"
            rm -f /tmp/dl_test.bin
        else
            echo "Тест загрузки не прошёл (нет сети/DNS/доступа)"
        fi
    } > "$TMP"
    dialog --title "Тест сети и интернета" --textbox "$TMP" 22 76
    rm -f "$TMP"
}

diag_menu() {
    while true; do
        CHOICE=$(dialog --title "Диагностика" --menu "Выберите инструмент:" 16 58 7 \
            "1" "Трафик по соединениям (iftop, выход: q)" \
            "2" "Тест сети и интернета (ip/ping/wget)" \
            "0" "Выход" 3>&1 1>&2 2>&3)
        [ $? -ne 0 ] && exit 0
        case "$CHOICE" in
            1) if ip link show wlan0 >/dev/null 2>&1; then iftop -i wlan0; else iftop; fi ;;
            2) diag_net_test ;;
            0) return ;;
        esac
    done
}

desktop_start() {
    /etc/init.d/S20gpm stop >/dev/null 2>&1 || true
    startx
    setfont -C /dev/tty1 UniCyr_8x16 2>/dev/null || true
    /etc/init.d/S20gpm start >/dev/null 2>&1 || true
}

about_box() {
    KVER=$(uname -r)
    dialog --title "О сборке" --msgbox \
"Устройство: P7110 (Allwinner A13)
Система: Minimal Linux (Buildroot 2024.02.8)
Ядро: Linux $KVER
Оболочка: Midnight Commander (UTF-8)

Горячие клавиши:
F2      - Меню планшета
Ctrl+O  - Свернуть в командную строку
F10     - Перезапустить оболочку" 15 54
}

case "$1" in
    desktop) desktop_start ;;
    wifi) wifi_menu ;;
    settings) settings_menu ;;
    diag) diag_menu ;;
    system) system_menu ;;
    media) dialog --title "Мультимедиа" --msgbox "Раздел \"Мультимедиа\" в разработке." 7 44 ;;
    apps) dialog --title "Программы" --msgbox "Раздел \"Программы\" в разработке." 7 42 ;;
    games) dialog --title "Игры" --msgbox "Раздел \"Игры\" в разработке." 7 38 ;;
    about) about_box ;;
esac
EOF
chmod +x "${TARGET_DIR}/usr/bin/tablet-menu"

# Привязка пунктов меню к клавише F2 в Midnight Commander (/root/.config/mc/menu)
mkdir -p "${TARGET_DIR}/root/.config/mc"
cat << 'EOF' > "${TARGET_DIR}/root/.config/mc/menu"
shell_patterns=0

x       Рабочий стол (JWM)
        /usr/bin/tablet-menu desktop

w       Wi-Fi
        /usr/bin/tablet-menu wifi

s       Настройка
        /usr/bin/tablet-menu settings

d       Диагностика
        /usr/bin/tablet-menu diag

i       Система
        /usr/bin/tablet-menu system

m       Мультимедиа
        /usr/bin/tablet-menu media

p       Программы
        /usr/bin/tablet-menu apps

g       Игры
        /usr/bin/tablet-menu games

o       О системе
        /usr/bin/tablet-menu about
EOF

# Удаляем автозапуск Xorg при загрузке системы (Xorg запускается только из меню F2)
rm -f "${TARGET_DIR}/etc/init.d/S40xorg"

# Настройка видеовывода Xorg через DRM/modesetting
mkdir -p "${TARGET_DIR}/etc/X11/xorg.conf.d"
cat << 'EOF' > "${TARGET_DIR}/etc/X11/xorg.conf.d/10-modesetting.conf"
Section "Device"
    Identifier  "Allwinner DRM"
    Driver      "modesetting"
EndSection
EOF

# Восстанавливаем полные локали X11 (включая en_US.UTF-8 и locale.dir) из STAGING_DIR
if [ -d "${STAGING_DIR}/usr/share/X11/locale" ]; then
    rm -rf "${TARGET_DIR}/usr/share/X11/locale"
    mkdir -p "${TARGET_DIR}/usr/share/X11"
    cp -a "${STAGING_DIR}/usr/share/X11/locale" "${TARGET_DIR}/usr/share/X11/"
fi

# Компактные подписи служебных клавиш и крупный шрифт 9x15bold в русской раскладке xvkbd
if [ -f "${TARGET_DIR}/usr/share/X11/app-defaults/XVkbd-russian" ]; then
    sed -i \
      -e '/KeyLabels:/,$ s/BackSpace/Bksp/g' \
      -e '/KeyLabels:/,$ s/Backspace/Bksp/g' \
      -e '/KeyLabels:/,$ s/Escape/Esc/g' \
      -e '/KeyLabels:/,$ s/Delete/Del/g' \
      -e '/KeyLabels:/,$ s/Control/Ctrl/g' \
      -e '/KeyLabels:/,$ s/Return/Ret/g' \
      -e 's/space\.width: 80/space.width: 45/g' \
      -e 's/letterFont:.*/letterFont: -misc-fixed-bold-r-normal--15-140-75-75-c-90-koi8-r/' \
      -e 's/generalFont:.*/generalFont: -misc-fixed-medium-r-normal--14-130-75-75-c-70-koi8-r/' \
      "${TARGET_DIR}/usr/share/X11/app-defaults/XVkbd-russian"
fi

# Автозапуск JWM при вызове startx
cat << 'EOF' > "${TARGET_DIR}/root/.xinitrc"
#!/bin/sh
export LANG=ru_RU.UTF-8
export LC_ALL=ru_RU.UTF-8
export ENV=/root/.profile
[ -f /etc/TZ ] && export TZ=$(cat /etc/TZ)
setxkbmap -layout "us,ru" -option "grp:ctrl_shift_toggle"
xrdb -merge /root/.Xdefaults 2>/dev/null || true
exec jwm
EOF
chmod +x "${TARGET_DIR}/root/.xinitrc"

# Базовая конфигурация панели и меню "Пуск" для JWM
cat << 'EOF' > "${TARGET_DIR}/root/.jwmrc"
<?xml version="1.0" encoding="UTF-8"?>
<JWM>
    <RootMenu onroot="123">
        <Program label="Терминал">xterm -u8 -tn xterm-xfree86 -fa "DejaVu Sans Mono" -fs 10</Program>
        <Program label="Midnight Commander">xterm -u8 -tn xterm-xfree86 -fa "DejaVu Sans Mono" -fs 10 -e env TERM=xterm-xfree86 mc -c -x</Program>
        <Separator/>
        <Menu label="Мультимедиа">
            <Program label="В разработке">true</Program>
        </Menu>
        <Menu label="Офис">
            <Program label="В разработке">true</Program>
        </Menu>
        <Menu label="Программы">
            <Program label="В разработке">true</Program>
        </Menu>
        <Menu label="Игры">
            <Program label="В разработке">true</Program>
        </Menu>
        <Separator/>
        <Restart label="Перезапустить JWM"/>
        <Exit label="Выход в консоль (MC)" confirm="false"/>
    </RootMenu>

    <Tray x="0" y="-1" height="28" autohide="off">
        <TrayButton label="Меню">root:1</TrayButton>
        <TrayButton label="Терминал">exec:xterm -u8 -tn xterm-xfree86 -fa "DejaVu Sans Mono" -fs 10</TrayButton>
        <TrayButton label="Клавиатура">exec:sh -c "killall xvkbd || xvkbd -geometry 800x200+0+252 -no-keypad -no-functionkey &amp;"</TrayButton>
        <TaskList maxwidth="200"/>
        <Pager/>
        <Dock/>
        <Clock format="%H:%M"/>
    </Tray>

    <Desktops width="2" height="1">
        <Background type="solid">#1e2430</Background>
    </Desktops>

    <WindowStyle>
        <Font>DejaVu Sans-10:bold</Font>
        <Width>4</Width>
        <Height>24</Height>
        <Active>
            <Foreground>#ffffff</Foreground>
            <Background>#2b5b84</Background>
        </Active>
        <Foreground>#cccccc</Foreground>
        <Background>#2e3440</Background>
    </WindowStyle>

    <TrayStyle>
        <Font>DejaVu Sans-10</Font>
        <Background>#2e3440</Background>
        <Foreground>#eceff4</Foreground>
    </TrayStyle>

    <TaskListStyle>
        <Font>DejaVu Sans-10</Font>
    </TaskListStyle>

    <MenuStyle>
        <Font>DejaVu Sans-10</Font>
        <Background>#2e3440</Background>
        <Foreground>#eceff4</Foreground>
        <Active>
            <Foreground>#ffffff</Foreground>
            <Background>#2b5b84</Background>
        </Active>
    </MenuStyle>

    <!-- Горячие клавиши JWM -->
    <Key mask="A" key="Tab">nextstacked</Key>
    <Key mask="A" key="F4">close</Key>
    <Key mask="A" key="F1">root:1</Key>
    <Key mask="A" key="F10">maximize</Key>
    <Key mask="A" key="F6">minimize</Key>
    <Key mask="A" key="1">ldesktop</Key>
    <Key mask="A" key="2">rdesktop</Key>
    <Key mask="CA" key="t">exec:xterm -u8 -tn xterm-xfree86 -fa "DejaVu Sans Mono" -fs 10</Key>
    <Key mask="CA" key="Cyrillic_ie">exec:xterm -u8 -tn xterm-xfree86 -fa "DejaVu Sans Mono" -fs 10</Key>
    <Key mask="CA" key="m">exec:xterm -u8 -tn xterm-xfree86 -fa "DejaVu Sans Mono" -fs 10 -e env TERM=xterm-xfree86 mc -c -x</Key>
    <Key mask="CA" key="Cyrillic_softsign">exec:xterm -u8 -tn xterm-xfree86 -fa "DejaVu Sans Mono" -fs 10 -e env TERM=xterm-xfree86 mc -c -x</Key>
    <Key mask="CA" key="k">exec:sh -c "killall xvkbd || xvkbd -geometry 800x200+0+252 -no-keypad -no-functionkey &amp;"</Key>
    <Key mask="CA" key="Cyrillic_el">exec:sh -c "killall xvkbd || xvkbd -geometry 800x200+0+252 -no-keypad -no-functionkey &amp;"</Key>
</JWM>
EOF

# Настройка кириллической раскладки, шрифтов и мыши для xvkbd и xterm
cat << 'EOF' > "${TARGET_DIR}/root/.Xdefaults"
XVkbd*Font: -misc-fixed-medium-r-normal--14-130-75-75-c-70-iso10646-1
XVkbd*generalFont: -misc-fixed-medium-r-normal--14-130-75-75-c-70-iso10646-1
XVkbd*letterFont: -misc-fixed-bold-r-normal--15-140-75-75-c-90-iso10646-1
XVkbd*specialFont: -misc-fixed-medium-r-normal--13-120-75-75-c-60-iso10646-1
XVkbd*Command.internalWidth: 1
XVkbd*Command.internalHeight: 2
XVkbd.keypad: false
XVkbd.functionkey: false
XVkbd.compact: true
XVkbd.modalKeytop: true
XVkbd.xtest: false
XTerm*utf8: 1
XTerm*locale: false
XTerm*termName: xterm-xfree86
XTerm*faceName: DejaVu Sans Mono
XTerm*faceSize: 10
XTerm*background: #141414
XTerm*foreground: #e0e0e0
XTerm*saveLines: 2000
XTerm*allowSendEvents: true
XTerm*allowMouseOps: true
XTerm*disallowedMouseOps:
XTerm*backarrowKey: false
XTerm*ttyModes: erase ^?
XTerm*deleteIsDEL: true
EOF
cat << 'EOF' > "${TARGET_DIR}/root/.profile"
export ENV=/root/.profile
alias mc='mc -c -x'
EOF