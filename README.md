# pi-music

The Raspberry Pi that serves the external music drive to Sonos, kept here so
it can be rebuilt if the SD card dies. The music itself lives on the drive, not
on the card, so a rebuild never touches it.

## What it does

- **Plug the drive in and it mounts by itself.** A udev rule starts
  `music-autoconnect`, which mounts the drive, starts Samba, and clears a stale
  mount if the drive dropped off and came back.
- **Sonos only rescans when you ask** (`music-scan`). The one exception: if the
  Sonos library is empty, plugging in rescans on its own, otherwise the app
  would show nothing.
- **A stable USB driver.** The Intenso TX500 (JMicron `152d:0583`) drops off the
  bus on a Pi 4 under the default `uas` driver. The installer adds
  `usb-storage.quirks=152d:0583:u` to the boot command line so it uses
  `usb-storage` instead. Slower, but stable, and nothing on the drive changes:
  it stays exFAT and opens on the Mac as before.

## Commands

| Command | What it does |
|---|---|
| `music-status` | Is the drive mounted, is Samba up, is Sonos scanning? During a scan: rough progress % and time left |
| `music-scan` | Ask, then tell Sonos to rescan the library (~10 min). `music-scan -y` skips the question |
| `music-connect` | Mount the drive and start the share by hand (then asks to rescan) |
| `music-disconnect` | Stop the share and unmount so the drive is safe to unplug |
| `music-help` | List these commands |

## Rebuild on a new SD card

1. Flash Raspberry Pi OS (64-bit) with SSH enabled and user `pi`.
2. Give the Pi its static IP `192.168.1.72` again. On Bookworm this is
   NetworkManager, for example:
   ```
   sudo nmcli con mod "Wired connection 1" ipv4.method manual \
     ipv4.addresses 192.168.1.72/24 ipv4.gateway 192.168.1.1 ipv4.dns "1.1.1.1 8.8.8.8"
   sudo nmcli con up "Wired connection 1"
   ```
3. Install:
   ```
   sudo apt-get install -y git
   git clone https://github.com/drakakisgeo/pi-music.git
   cd pi-music && sudo ./install.sh
   sudo reboot
   ```
   The repo is private, so `git clone` asks for a username and password: use
   your GitHub username and a personal access token (github.com → Settings →
   Developer settings → Tokens), not your GitHub password. Or copy the folder
   over from the Mac instead: `scp -r pi-music pi@192.168.1.72:`.

   The installer asks for the Samba password for `pi`. Use the one Sonos already
   has, and Sonos reconnects without any change in the app.
4. Plug the drive into a **blue (USB 3.0)** port and run `music-status`.

If Sonos shows an empty library, run `music-scan -y`.

## Layout

```
bin/      music-* commands            -> /usr/local/bin
sbin/     music-autoconnect,          -> /usr/local/sbin
          sonos-rescan (Sonos SOAP: RefreshShareIndex, track count)
systemd/  music-autoconnect.service   -> /etc/systemd/system
udev/     99-music-drive.rules        -> /etc/udev/rules.d
config/   smb-music.conf ([music] share), fstab.line
```

## Notes

- The drive is identified by its filesystem UUID `69ED-157A`. A different drive
  means changing it in `config/fstab.line`, `udev/99-music-drive.rules`,
  `sbin/music-autoconnect` and `bin/music-connect`.
- `music-autoconnect` mounts with `systemctl start mnt-music.mount`, not plain
  `mount`. On Buster exFAT is a FUSE filesystem, and a FUSE daemon started from
  a oneshot service is killed when the service exits, which silently drops the
  mount.
- Sonos speakers are on DHCP, so the scripts find them with SSDP instead of
  fixed IPs. Only one speaker (currently the Living Room Beam) reports
  `IsIndexing=1`; the others always say 0, so `music-status` asks all of them.
- Sonos shows an empty library until a full scan finishes, then everything at
  once. A full scan of ~22,700 files takes about 10 minutes.
- No passwords are stored here. The Samba password is set by the installer.
