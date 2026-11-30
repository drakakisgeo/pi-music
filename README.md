# pi-music

Turn a Raspberry Pi into a plug-and-play music server for Sonos.

Keep your music library on one external drive that moves around: plug it into
a PC or Mac to add music (or to DJ with Serato), and when it goes back into the
Pi it mounts by itself and shows up as the Sonos music library. A handful of
`music-*` commands tell you what's going on, including how far along a Sonos
library scan is.

📖 The story behind it: [My vinyl collection on every Sonos speaker, with a Raspberry Pi and one plug](https://george.drakakis.gr/sonos-music-collection-for-geeks)

## Features

- **Plug in and it mounts.** A udev rule spots the drive by its filesystem UUID,
  mounts it, starts the Samba share, and clears a stale mount if the drive
  dropped off the USB bus and came back.
- **Sonos rescans only when needed.** A full rescan can take a while (about 10
  minutes for ~22,000 files), so plugging in does not trigger one. Run
  `music-scan` after adding music. The exception: if the Sonos library is empty,
  plugging in rescans on its own.
- **Scan progress.** Sonos never says how far along a scan is.
  `music-status` estimates a percentage and the time left.
- **Fix for flaky USB enclosures.** Some USB-SATA bridges (JMicron `152d:0583`
  is a well-known one) keep disconnecting on a Pi 4 under the `uas` driver. One
  setting switches that device to the stable `usb-storage` driver. The drive's
  format is not touched.
- **No fixed speaker IPs.** Sonos speakers are found on the network with SSDP,
  and the rescan uses the same local UPnP call as "Update Music Library Now" in
  the app.

## Commands

| Command | What it does |
|---|---|
| `music-status` | Is the drive mounted, is Samba up, is Sonos scanning? During a scan: rough progress % and time left |
| `music-scan` | Ask, then tell Sonos to rescan the library. `music-scan -y` skips the question |
| `music-connect` | Mount the drive and start the share by hand (then asks to rescan) |
| `music-disconnect` | Stop the share and unmount so the drive is safe to unplug |
| `music-help` | List these commands |

## Requirements

- A Raspberry Pi (tested on a Pi 4) running Raspberry Pi OS, with a static IP.
- An external drive. **exFAT** is the best choice if it should also work on
  Windows and macOS.
- Sonos speakers on the same network.

## Install

```
sudo apt-get install -y git
git clone https://github.com/drakakisgeo/pi-music.git
cd pi-music && sudo ./install.sh
```

The installer is safe to run again. It:

1. asks for the UUID of your music partition (it lists the USB partitions) and
   writes `/etc/pi-music.conf`,
2. installs Samba, curl, python3 and exFAT support,
3. adds the drive to `/etc/fstab` (with `nofail`, so boot never hangs without it),
4. adds a `[music]` Samba share,
5. installs the commands, the udev rule and the systemd service,
6. optionally adds the USB quirk (see below),
7. asks for a Samba password for the user `pi`.

Then, in the Sonos app, add a music library folder (a network share):

```
\\<pi-ip>\music      user: pi      password: the Samba password
```

### Settings

`/etc/pi-music.conf` (template: [`config/pi-music.conf.example`](config/pi-music.conf.example)):

| Setting | Meaning |
|---|---|
| `MUSIC_UUID` | Filesystem UUID of the music partition (`sudo blkid`) |
| `MUSIC_MOUNT` | Mount point, default `/mnt/music` |
| `MUSIC_FSTYPE` | Filesystem type for fstab, default `exfat` |
| `MUSIC_USB_QUIRK` | Optional `vendor:product` (from `lsusb`) of an enclosure that keeps dropping off. Re-run `install.sh` and reboot after setting it |

### Is my drive dropping off?

If Sonos says tracks are "not encoded correctly", or `dmesg` shows
`uas_eh_abort_handler`, `error -71` or `USB disconnect` for the drive, set
`MUSIC_USB_QUIRK` to the ID that `lsusb` shows for it, re-run the installer and
reboot. Also try the other USB 3.0 (blue) port and a different cable: a bad
contact looks the same.

## How it works

```
bin/      music-* commands                 -> /usr/local/bin
sbin/     music-autoconnect (on plug-in)   -> /usr/local/sbin
          sonos-rescan (SSDP discovery + RefreshShareIndex / track count)
systemd/  music-autoconnect.service        -> /etc/systemd/system
udev/     99-music-drive.rules.in          -> /etc/udev/rules.d (UUID filled in)
config/   pi-music.conf.example, smb-music.conf.in
```

Things learned the hard way:

- **Mount through systemd, not plain `mount`.** On older Raspberry Pi OS
  (Buster) exFAT is a FUSE filesystem. A FUSE process started from a oneshot
  systemd service is killed when the service exits, and the mount silently
  disappears a few seconds later. `music-autoconnect` therefore runs
  `systemctl start mnt-music.mount`, so the process belongs to the mount unit.
- **Only one speaker does the indexing.** `GetShareIndexInProgress` returns 1
  on just one speaker in the household; the others always say 0. So
  `music-status` asks every speaker.
- **Sonos shows an empty library during a scan.** It swaps in the new index
  when the scan finishes, so an empty app mid-scan is normal.
- **The progress estimate is rough.** Sonos walks the share roughly in reverse
  of `find` order, so the position of the file it is reading gives an
  approximate percentage.

## Rebuilding after an SD card failure

The music lives on the drive, not the SD card. Flash a new card, give the Pi
the same static IP, clone this repo, run `sudo ./install.sh` with the same
Samba password, and reboot. Sonos reconnects without any change in the app.

## License

[MIT](LICENSE)
