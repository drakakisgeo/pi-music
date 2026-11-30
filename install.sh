#!/bin/bash
# Install pi-music: a USB music drive on a Raspberry Pi, shared to Sonos.
# Safe to run again: every step checks before it changes anything.
#
#   git clone https://github.com/drakakisgeo/pi-music.git
#   cd pi-music && sudo ./install.sh
#
# Settings live in /etc/pi-music.conf (see config/pi-music.conf.example).
# On the first run the installer asks which drive to use and writes that file.

set -euo pipefail
cd "$(dirname "$0")"

[ "$(id -u)" -eq 0 ] || { echo "Run with sudo: sudo ./install.sh"; exit 1; }

CONF=/etc/pi-music.conf
step() { echo; echo "==> $*"; }

step "Settings ($CONF)"
if [ -f "$CONF" ]; then
    echo "Using the existing $CONF."
else
    echo "Partitions on USB drives:"
    lsblk -o NAME,SIZE,FSTYPE,LABEL,UUID,TRAN | awk 'NR==1 || /usb/ || /sd[a-z][0-9]/'
    read -r -p "UUID of the music partition: " uuid
    [ -n "$uuid" ] || { echo "No UUID given."; exit 1; }
    fstype=$(blkid -s TYPE -o value "/dev/disk/by-uuid/$uuid" 2>/dev/null || true)
    sed -e "s/^MUSIC_UUID=.*/MUSIC_UUID=$uuid/" \
        -e "s/^MUSIC_FSTYPE=.*/MUSIC_FSTYPE=${fstype:-exfat}/" \
        config/pi-music.conf.example > "$CONF"
    echo "Wrote $CONF. Edit it to change the mount point or add a USB quirk."
fi
# shellcheck source=/dev/null
. "$CONF"
: "${MUSIC_UUID:?MUSIC_UUID is not set in $CONF}"
MUSIC_MOUNT=${MUSIC_MOUNT:-/mnt/music}
MUSIC_FSTYPE=${MUSIC_FSTYPE:-exfat}
echo "Drive UUID $MUSIC_UUID ($MUSIC_FSTYPE) -> $MUSIC_MOUNT"

step "Packages"
if [ "${SKIP_PACKAGES:-0}" = 1 ]; then
    echo "Skipped (SKIP_PACKAGES=1)."
else
    apt-get update -qq
    apt-get install -y samba curl python3
    # exFAT: Bookworm and later have it in the kernel and need only exfatprogs;
    # Buster needs the FUSE driver.
    if [ "$MUSIC_FSTYPE" = exfat ]; then
        apt-get install -y exfatprogs 2>/dev/null || apt-get install -y exfat-fuse exfat-utils
    fi
fi

step "Mount point and /etc/fstab"
mkdir -p "$MUSIC_MOUNT"
if grep -q "UUID=$MUSIC_UUID" /etc/fstab; then
    echo "fstab already has the music drive."
else
    cp /etc/fstab "/etc/fstab.bak-$(date +%F)"
    line="UUID=$MUSIC_UUID  $MUSIC_MOUNT  $MUSIC_FSTYPE  defaults,uid=1000,gid=1000,umask=0002,nofail  0  0"
    echo "$line" >> /etc/fstab
    echo "Added: $line"
fi
systemctl daemon-reload

step "Samba [music] share"
if grep -q '^\[music\]' /etc/samba/smb.conf; then
    echo "smb.conf already has a [music] share."
else
    cp /etc/samba/smb.conf "/etc/samba/smb.conf.bak-$(date +%F)"
    { echo; sed "s|@MOUNT@|$MUSIC_MOUNT|" config/smb-music.conf.in; } >> /etc/samba/smb.conf
    echo "Added the [music] share."
fi
if grep -qiE '^\s*map to guest\s*=\s*bad user' /etc/samba/smb.conf; then
    :   # already set
elif grep -qi '^\s*map to guest' /etc/samba/smb.conf; then
    sed -i 's/^\(\s*map to guest\s*=\).*/\1 Bad User/I' /etc/samba/smb.conf
else
    sed -i '/^\[global\]/a \   map to guest = Bad User' /etc/samba/smb.conf
fi
testparm -s >/dev/null 2>&1 || { echo "smb.conf has an error, check: testparm"; exit 1; }

step "Commands and automation"
install -m 755 bin/music-* /usr/local/bin/
install -m 755 sbin/music-autoconnect sbin/sonos-rescan /usr/local/sbin/
install -m 644 systemd/music-autoconnect.service /etc/systemd/system/
sed "s/@UUID@/$MUSIC_UUID/" udev/99-music-drive.rules.in > /etc/udev/rules.d/99-music-drive.rules
chmod 644 /etc/udev/rules.d/99-music-drive.rules
systemctl daemon-reload
udevadm control --reload-rules
echo "Installed: $(ls /usr/local/bin/music-* | xargs -n1 basename | tr '\n' ' ')"

NEED_REBOOT=0
if [ -n "${MUSIC_USB_QUIRK:-}" ]; then
    step "USB driver quirk for $MUSIC_USB_QUIRK (use usb-storage instead of uas)"
    QUIRK="usb-storage.quirks=$MUSIC_USB_QUIRK:u"
    CMDLINE=/boot/firmware/cmdline.txt          # Bookworm and later
    [ -f "$CMDLINE" ] || CMDLINE=/boot/cmdline.txt
    if grep -q "$QUIRK" "$CMDLINE"; then
        echo "$CMDLINE already has the quirk."
    else
        cp "$CMDLINE" "$CMDLINE.bak-$(date +%F)"
        sed -i "1 s/\$/ $QUIRK/" "$CMDLINE"   # cmdline.txt must stay ONE line
        echo "Added $QUIRK to $CMDLINE"
        NEED_REBOOT=1
    fi
fi

step "Services"
systemctl enable --now smbd nmbd
mount -a 2>/dev/null || true

step "Samba password for user pi"
if pdbedit -L 2>/dev/null | grep -q '^pi:'; then
    echo "pi already has a Samba password."
else
    echo "Set the password Sonos will use for //$(hostname -I | awk '{print $1}')/music:"
    smbpasswd -a pi
fi

echo
echo "✅ Done. Run music-help to see the commands."
[ "$NEED_REBOOT" = 1 ] && echo "⚠️  Reboot once for the USB driver change: sudo reboot"
exit 0
