#!/bin/bash
# Install the music drive + Sonos automation on a Raspberry Pi.
# Safe to run again: every step checks before it changes anything.
#
#   git clone <this repo> && cd pi-music && sudo ./install.sh

set -euo pipefail
cd "$(dirname "$0")"

[ "$(id -u)" -eq 0 ] || { echo "Run with sudo: sudo ./install.sh"; exit 1; }

UUID=69ED-157A
MOUNT=/mnt/music
QUIRK="usb-storage.quirks=152d:0583:u"
step() { echo; echo "==> $*"; }

step "Packages"
if [ "${SKIP_PACKAGES:-0}" = 1 ]; then
    echo "Skipped (SKIP_PACKAGES=1)."
else
    apt-get update -qq
    apt-get install -y samba curl python3
    # exFAT: Bookworm and later have it in the kernel and need only exfatprogs;
    # Buster needs the FUSE driver.
    apt-get install -y exfatprogs 2>/dev/null || apt-get install -y exfat-fuse exfat-utils
fi

step "Mount point and /etc/fstab"
mkdir -p "$MOUNT"
if grep -q "UUID=$UUID" /etc/fstab; then
    echo "fstab already has the music drive."
else
    cp /etc/fstab "/etc/fstab.bak-$(date +%F)"
    cat config/fstab.line >> /etc/fstab
    echo "Added: $(cat config/fstab.line)"
fi

step "Samba [music] share"
if grep -q '^\[music\]' /etc/samba/smb.conf; then
    echo "smb.conf already has a [music] share."
else
    cp /etc/samba/smb.conf "/etc/samba/smb.conf.bak-$(date +%F)"
    { echo; cat config/smb-music.conf; } >> /etc/samba/smb.conf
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
install -m 644 udev/99-music-drive.rules /etc/udev/rules.d/
systemctl daemon-reload
udevadm control --reload-rules
echo "Installed: $(ls /usr/local/bin/music-* | xargs -n1 basename | tr '\n' ' ')"

step "Stable USB driver for the Intenso drive (JMicron 152d:0583)"
CMDLINE=/boot/firmware/cmdline.txt          # Bookworm and later
[ -f "$CMDLINE" ] || CMDLINE=/boot/cmdline.txt
if grep -q "$QUIRK" "$CMDLINE"; then
    echo "$CMDLINE already has the quirk."
    NEED_REBOOT=0
else
    cp "$CMDLINE" "$CMDLINE.bak-$(date +%F)"
    sed -i "1 s/\$/ $QUIRK/" "$CMDLINE"   # cmdline.txt must stay ONE line
    echo "Added $QUIRK to $CMDLINE"
    NEED_REBOOT=1
fi

step "Services"
systemctl enable --now smbd nmbd
mount -a 2>/dev/null || true

step "Samba password for user pi"
if pdbedit -L 2>/dev/null | grep -q '^pi:'; then
    echo "pi already has a Samba password."
else
    echo "Set the password Sonos uses for //$(hostname -I | awk '{print $1}')/music:"
    smbpasswd -a pi
fi

echo
echo "✅ Done. Run music-help to see the commands."
[ "${NEED_REBOOT:-0}" = 1 ] && echo "⚠️  Reboot once for the USB driver change: sudo reboot"
exit 0
