name: Build A13 JWM & Locales Only

on: workflow_dispatch

jobs:
  build:
    runs-on: ubuntu-22.04
    steps:
      - name: Checkout repository
        uses: actions/checkout@v4

      - name: Install build dependencies
        run: |
          sudo apt-get update
          sudo apt-get install -y build-essential libncurses-dev bc cpio unzip rsync wget python3 libssl-dev flex bison file

      - name: Clone Buildroot
        run: |
          git clone --depth 1 --branch 2024.02.8 https://github.com/buildroot/buildroot.git

      - name: Cache Buildroot downloads
        uses: actions/cache@v4
        with:
          path: buildroot/dl
          key: br-dl-a13-v2
          restore-keys: br-dl-

      - name: Prepare and Build JWM + Locales
        run: |
          cd buildroot
          make BR2_EXTERNAL="$GITHUB_WORKSPACE/br2-external" BR2_DEFCONFIG="$GITHUB_WORKSPACE/configs/a13_defconfig" defconfig

          set +e
          make -j$(nproc) toolchain glibc jwm > build.log 2>&1
          rc=$?
          set -e

          if [ "$rc" -ne 0 ]; then
            echo "================ REAL ERROR ================"
            grep -n -B 20 -A 5 -E "(make(\[[0-9]+\])?: \*\*\*|fatal error:|configure: error:|no include path in which to search)" build.log | tail -n 60 || tail -n 60 build.log
            echo "============================================"
            exit "$rc"
          fi

          # Собираем всё в одну папку для удобного переноса на SD-карту
          mkdir -p patch_files
          cp output/target/usr/bin/jwm patch_files/
          cp output/target/usr/bin/locale patch_files/
          cp output/host/arm-buildroot-linux-gnueabihf/sysroot/usr/bin/localedef patch_files/
          tar -czf patch_files/i18n.tar.gz -C output/host/arm-buildroot-linux-gnueabihf/sysroot/usr/share i18n

          echo "================ VERIFY OUTPUT FILES ================"
          ls -lh patch_files/
          strings patch_files/jwm | grep -E "compiled options|iconv" | head -n 10 || true
          echo "====================================================="

      - name: Upload JWM and Locale files
        uses: actions/upload-artifact@v4
        with:
          name: a13-jwm-locale-patch
          path: buildroot/patch_files/*
