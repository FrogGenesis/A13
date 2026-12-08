setenv bootargs "console=ttyS1,115200 console=tty0 root=/dev/mmcblk0p2 rootwait rw"
fatload mmc 0:1 0x42000000 zImage
fatload mmc 0:1 0x43000000 sun5i-a13-tablet-800x480.dtb
bootz 0x42000000 - 0x43000000
