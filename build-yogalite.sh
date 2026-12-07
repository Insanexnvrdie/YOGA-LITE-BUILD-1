#!/usr/bin/env bash
# YogaLite OS builder
# A lightweight, touch-friendly Debian 13 (trixie) live/installable image
# tuned for old 2-in-1 laptops (Lenovo Yoga 2 11/13 and similar):
#   - XFCE desktop, on-screen keyboard, touch-friendly login
#   - Auto screen rotation (accelerometer) with touchscreen matrix fix
#   - zram compressed swap + sysctl tuning for 2-4 GB RAM
#   - TLP + thermald for battery life
#   - Wi-Fi/Bluetooth/audio firmware for typical Bay Trail / Haswell machines
#   - Optional 32-bit UEFI boot patch (Bay Trail Yoga 2 11 has 32-bit UEFI)
#
# Boots straight into the YogaLite tile shell (chromium kiosk) with a real app store.
# Run on a Debian machine (trixie), as root:   sudo ./build-yogalite.sh
# Output: yogalite-build/YogaLite-amd64.iso  (and ...-ia32.iso if patch succeeds)

set -euo pipefail

[ "$(id -u)" -eq 0 ] || { echo "Please run as root: sudo $0"; exit 1; }

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OS_NAME="YogaLite"
SUITE="trixie"
BUILD_DIR="${BUILD_DIR:-$PWD/yogalite-build}"

echo "==> Installing build tools"
apt-get update
apt-get install -y live-build debootstrap xorriso mtools dosfstools \
    grub-common grub-efi-ia32-bin squashfs-tools

mkdir -p "$BUILD_DIR"
cd "$BUILD_DIR"
lb clean --purge >/dev/null 2>&1 || true

echo "==> Configuring live-build"
lb config \
    --distribution "$SUITE" \
    --architectures amd64 \
    --linux-flavours amd64 \
    --archive-areas "main contrib non-free non-free-firmware" \
    --binary-images iso-hybrid \
    --bootloaders "grub-efi,syslinux" \
    --debian-installer none \
    --firmware-chroot true \
    --apt-recommends false \
    --iso-application "$OS_NAME" \
    --iso-volume "$OS_NAME" \
    --bootappend-live "boot=live components quiet splash"

mkdir -p config/package-lists config/hooks/normal \
         config/includes.chroot/etc/default \
         config/includes.chroot/etc/sysctl.d \
         config/includes.chroot/etc/tlp.d \
         config/includes.chroot/etc/lightdm/lightdm-gtk-greeter.conf.d \
         config/includes.chroot/etc/xdg/autostart \
         config/includes.chroot/usr/local/bin

# ---------------------------------------------------------------- packages
cat > config/package-lists/yogalite.list.chroot <<'EOF'
# Base / desktop
xorg
xserver-xorg-input-libinput
x11-xserver-utils
xinput
xfce4
xfce4-terminal
xfce4-power-manager
xfce4-whiskermenu-plugin
xfce4-notifyd
xfce4-pulseaudio-plugin
thunar
mousepad
ristretto
lightdm
lightdm-gtk-greeter
gvfs
gvfs-backends
fonts-noto-core
fonts-dejavu
arc-theme
papirus-icon-theme

# Touch / tablet features
onboard
iio-sensor-proxy
libinput-tools

# Network / audio / bluetooth
network-manager
network-manager-gnome
bluez
blueman
pipewire-audio
pavucontrol
alsa-utils
alsa-ucm-conf

# Power and memory
tlp
thermald
zram-tools
intel-microcode

# Apps
firefox-esr
vlc
file-roller

# Shell session + store helper
chromium
openbox
python3
polkitd
sudo
curl

# Installer
calamares
calamares-settings-debian

# Firmware (Wi-Fi, Bluetooth, GPU, sound)
firmware-linux
firmware-linux-nonfree
firmware-misc-nonfree
firmware-realtek
firmware-atheros
firmware-iwlwifi
firmware-brcm80211
firmware-intel-sound
EOF

# ---------------------------------------------------------------- tuning
cat > config/includes.chroot/etc/default/zramswap <<'EOF'
ALGO=zstd
PERCENT=60
PRIORITY=100
EOF

cat > config/includes.chroot/etc/sysctl.d/99-yogalite.conf <<'EOF'
vm.swappiness=100
vm.vfs_cache_pressure=50
vm.page-cluster=0
EOF

cat > config/includes.chroot/etc/tlp.d/10-yogalite.conf <<'EOF'
CPU_SCALING_GOVERNOR_ON_AC=powersave
CPU_SCALING_GOVERNOR_ON_BAT=powersave
CPU_ENERGY_PERF_POLICY_ON_BAT=power
USB_AUTOSUSPEND=1
WIFI_PWR_ON_BAT=on
EOF

# Touch-friendly login: bigger UI + on-screen keyboard button
cat > config/includes.chroot/etc/lightdm/lightdm-gtk-greeter.conf.d/50-yogalite.conf <<'EOF'
[greeter]
a11y-states=+keyboard
keyboard=onboard
font-name=Noto Sans 12
xft-dpi=110
EOF

# ---------------------------------------------------------------- auto-rotate
cat > config/includes.chroot/usr/local/bin/yoga-autorotate <<'EOF'
#!/bin/sh
# Rotates the screen and touchscreen when the accelerometer reports a new
# orientation. Needs iio-sensor-proxy (monitor-sensor).

OUT=$(xrandr | awk '/ connected/ {print $1; exit}')

touch_ids() {
    xinput list --name-only | grep -i -E 'touch|goodix|elan|atmel|wacom|hid-over' |
    while read -r name; do
        xinput list --id-only "$name" 2>/dev/null
    done
}

apply() {
    rot="$1"; m="$2"
    xrandr --output "$OUT" --rotate "$rot"
    for id in $(touch_ids); do
        xinput set-prop "$id" "Coordinate Transformation Matrix" $m 2>/dev/null
    done
}

monitor-sensor 2>/dev/null | while read -r line; do
    case "$line" in
        *"orientation changed: normal"*)    apply normal   "1 0 0 0 1 0 0 0 1" ;;
        *"orientation changed: left-up"*)   apply left     "0 -1 1 1 0 0 0 0 1" ;;
        *"orientation changed: right-up"*)  apply right    "0 1 0 -1 0 1 0 0 1" ;;
        *"orientation changed: bottom-up"*) apply inverted "-1 0 1 0 -1 1 0 0 1" ;;
    esac
done
EOF
chmod +x config/includes.chroot/usr/local/bin/yoga-autorotate

cat > config/includes.chroot/etc/xdg/autostart/yoga-autorotate.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=YogaLite Auto-Rotate
Exec=/usr/local/bin/yoga-autorotate
OnlyShowIn=XFCE;
EOF

# ---------------------------------------------------------------- YogaLite shell
mkdir -p config/includes.chroot/usr/share/yogalite \
         config/includes.chroot/usr/share/xsessions \
         config/includes.chroot/etc/systemd/system/multi-user.target.wants \
         config/includes.chroot/etc/lightdm/lightdm.conf.d
cp -r "$SCRIPT_DIR/shell" config/includes.chroot/usr/share/yogalite/shell
cp "$SCRIPT_DIR/daemon/yogalite-store.py" config/includes.chroot/usr/local/bin/yogalite-store
cp "$SCRIPT_DIR/session/yogalite-session" config/includes.chroot/usr/local/bin/yogalite-session
cp "$SCRIPT_DIR/session/yogalite.desktop" config/includes.chroot/usr/share/xsessions/yogalite.desktop
cp "$SCRIPT_DIR/session/yogalite-store.service" config/includes.chroot/etc/systemd/system/yogalite-store.service
chmod +x config/includes.chroot/usr/local/bin/yogalite-store config/includes.chroot/usr/local/bin/yogalite-session
ln -sf /etc/systemd/system/yogalite-store.service \
   config/includes.chroot/etc/systemd/system/multi-user.target.wants/yogalite-store.service

cat > config/includes.chroot/etc/lightdm/lightdm.conf.d/60-yogalite.conf <<'EOF'
[Seat:*]
autologin-user=user
autologin-user-timeout=0
autologin-session=yogalite
user-session=yogalite
EOF

# ---------------------------------------------------------------- hooks
cat > config/hooks/normal/9000-branding.hook.chroot <<'EOF'
#!/bin/sh
set -e
sed -i 's/^PRETTY_NAME=.*/PRETTY_NAME="YogaLite (Debian 13 based)"/' /etc/os-release || true
sed -i 's/^NAME=.*/NAME="YogaLite"/' /etc/os-release || true
EOF
chmod +x config/hooks/normal/9000-branding.hook.chroot

# ---------------------------------------------------------------- build
echo "==> Building image (this takes a while and downloads ~1-2 GB)"
lb build

ISO=$(ls -1 *.iso | head -n1)
mv "$ISO" "${OS_NAME}-amd64.iso"
ISO="${OS_NAME}-amd64.iso"

# ---------------------------------------------------------------- 32-bit UEFI
# Bay Trail machines (e.g. Yoga 2 11") have a 64-bit CPU but 32-bit UEFI
# firmware, which refuses to boot a normal 64-bit-only USB. Add bootia32.efi.
add_ia32_efi() {
    local iso="$1" out="${1%-amd64.iso}-amd64-ia32.iso" t
    t=$(mktemp -d)

    cat > "$t/embed.cfg" <<'CFG'
search --no-floppy --file --set=root /.disk/info
set prefix=($root)/boot/grub
configfile $prefix/grub.cfg
CFG

    grub-mkstandalone -O i386-efi -d /usr/lib/grub/i386-efi \
        --modules="part_gpt part_msdos fat iso9660 search search_fs_file configfile normal linux" \
        -o "$t/bootia32.efi" "boot/grub/grub.cfg=$t/embed.cfg"

    xorriso -osirrox on -indev "$iso" -extract /boot/grub/efi.img "$t/efi.img"
    chmod u+w "$t/efi.img"
    mmd -i "$t/efi.img" ::/EFI/boot 2>/dev/null || true
    mcopy -o -i "$t/efi.img" "$t/bootia32.efi" ::/EFI/boot/bootia32.efi

    xorriso -indev "$iso" -outdev "$out" -boot_image any replay \
        -map "$t/efi.img" /boot/grub/efi.img \
        -map "$t/bootia32.efi" /EFI/boot/bootia32.efi \
        -commit
    rm -rf "$t"
}

echo "==> Adding 32-bit UEFI support (best effort)"
add_ia32_efi "$ISO" || echo "WARNING: ia32 patch failed; use the plain ISO on 64-bit UEFI machines only."

echo
echo "Done. Images in: $BUILD_DIR"
ls -lh "$BUILD_DIR"/*.iso
echo "Flash with:  sudo dd if=<image>.iso of=/dev/sdX bs=4M status=progress conv=fsync"
