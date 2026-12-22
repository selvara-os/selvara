#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Builds the fake Linux installs the Migration Assistant is tested with.

Usage: fake_system.py OUT_DIR

Writes OUT_DIR/ubuntu.img (ext4, a whole Ubuntu-like system with a home
folder, a Firefox and a Chrome profile, a saved Wi-Fi network owned by the
administrator, a list of programs and a list of Flatpak apps) and
OUT_DIR/fedora.img (Btrfs with the subvolumes @ and @home, /home listed in
its fstab). No privileges are needed: the images are filled from folders
(mke2fs -d, mkfs.btrfs --rootdir), under fakeroot for the owners.
"""

import json
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile
from pathlib import Path

# A 1x1 PNG.
PNG = bytes.fromhex("89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c4890000000d49444154789c6360000002000001e221bc330000000049454e44ae426082")


def write(path, data=""):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data if isinstance(data, bytes) else data.encode())


def places(path):
    path.parent.mkdir(parents=True, exist_ok=True)
    db = sqlite3.connect(path)
    db.executescript("""
    CREATE TABLE moz_places (id INTEGER PRIMARY KEY, url TEXT);
    CREATE TABLE moz_bookmarks (id INTEGER PRIMARY KEY, type INTEGER, fk INTEGER, parent INTEGER, position INTEGER, title TEXT, dateAdded INTEGER, guid TEXT);
    INSERT INTO moz_places VALUES (1,'https://www.debian.org/'),(2,'https://kde.org/'),(3,'https://www.mozilla.org/');
    INSERT INTO moz_bookmarks VALUES (1,2,NULL,0,0,'',0,'root________'),(2,2,NULL,1,0,'menu',0,'menu________'),
      (3,2,NULL,1,1,'Bookmarks Toolbar',0,'toolbar_____'),(4,2,NULL,1,2,'Other',0,'unfiled_____'),
      (5,1,1,3,0,'Debian',1700000000000000,'aaaaaaaaaaaa'),(6,1,2,3,1,'KDE',1700000000000000,'bbbbbbbbbbbb'),
      (7,1,3,4,0,'Mozilla',1700000000000000,'cccccccccccc');
    """)
    db.commit()
    db.close()


def logins(path):
    path.parent.mkdir(parents=True, exist_ok=True)
    db = sqlite3.connect(path)
    db.executescript("CREATE TABLE logins (origin_url TEXT, username_value TEXT, password_value BLOB); "
                     "INSERT INTO logins VALUES ('https://a.example','x',X'763130'),('https://b.example','y',X'763130'),('https://c.example','z',X'763130');")
    db.commit()
    db.close()


def files_fixture(home):
    """Small, checkable files for the file import test (FAKE_FILES=1), including two that cannot be read."""
    for name, size in [("tenere/dati.bin", 120_000), ("tenere/sotto/b.bin", 4_000), ("tenere/vuota/.gitkeep", 0), ("escludere/c.bin", 3_000), ("ticchettio.bin", 70_000)]:
        write(home / "Documenti/verifica" / name, os.urandom(size))
    # Big enough to fill the target in the middle of the copy; it lies in the folder the first import unticks.
    write(home / "Documenti/verifica/escludere/grande.bin", os.urandom(40_000_000))
    # Three more names for the same file: the size scan counts it once, the copy writes it four times,
    # so the copy needs more room than the choice said and a disk with just enough fills up in the middle.
    for n in (2, 3, 4):
        os.link(home / "Documenti/verifica/escludere/grande.bin", home / f"Documenti/verifica/escludere/grande{n}.bin")
    write(home / "Documenti/verifica/tenere/bloccato.bin", os.urandom(2_000))
    write(home / "Documenti/verifica/tenere/chiusa/dentro.bin", os.urandom(2_000))
    # The modes are set later, under fakeroot (see main): the image builder still has to read these files.


def ubuntu(root):
    write(root / "etc/os-release", 'PRETTY_NAME="Ubuntu 24.04.1 LTS"\nNAME="Ubuntu"\nVERSION_ID="24.04"\nID=ubuntu\n')
    write(root / "etc/fstab", "UUID=1111 / ext4 defaults 0 1\n")
    wifi = root / "etc/NetworkManager/system-connections"
    write(wifi / "Casa Rossi.nmconnection",
          "[connection]\nid=Casa Rossi\nuuid=11111111-2222-3333-4444-555555555555\ntype=wifi\nautoconnect=true\n\n"
          "[wifi]\nmode=infrastructure\nssid=Casa Rossi\n\n[wifi-security]\nauth-alg=open\nkey-mgmt=wpa-psk\npsk=correct horse battery\n\n"
          "[ipv4]\nmethod=auto\n\n[ipv6]\nmethod=auto\n")
    write(wifi / "Universita.nmconnection",
          "[connection]\nid=Universita\ntype=wifi\n\n[wifi]\nssid=Universita\n\n[wifi-security]\nkey-mgmt=wpa-eap\n\n[802-1x]\neap=peap;\nidentity=anna\n")
    write(wifi / "Bar.nmconnection", "[connection]\nid=Bar\ntype=wifi\n\n[wifi]\nssid=Bar Centrale\n\n[wifi-security]\nkey-mgmt=none\n")
    # Programs.
    status = ""
    for name in ["gimp", "inkscape", "google-chrome-stable", "vlc", "firefox", "acme-private-tool", "libfoo", "gnome-calculator"]:
        status += f"Package: {name}\nStatus: install ok installed\nArchitecture: amd64\n\n"
    write(root / "var/lib/dpkg/status", status)
    write(root / "var/lib/apt/extended_states", "Package: libfoo\nArchitecture: amd64\nAuto-Installed: 1\n\n")
    for name, title in [("gimp", "GNU Image Manipulation Program"), ("inkscape", "Inkscape"), ("google-chrome-stable", "Google Chrome"), ("vlc", "VLC media player"),
                        ("firefox", "Firefox"), ("acme-private-tool", "Acme Private Tool"), ("libfoo", "Foo"), ("gnome-calculator", "Calculator")]:
        write(root / f"var/lib/dpkg/info/{name}.list", f"/usr/bin/{name}\n/usr/share/applications/{name}.desktop\n")
        write(root / f"usr/share/applications/{name}.desktop", f"[Desktop Entry]\nName={title}\nType=Application\n")
    # Flatpak apps.
    for app, title in [("org.gnome.Chess", "Chess"), ("org.videolan.VLC", "VLC")]:
        write(root / f"var/lib/flatpak/app/{app}/current/active/export/share/applications/{app}.desktop", f"[Desktop Entry]\nName={title}\n")

    home = root / "home/anna"
    write(home / ".bashrc", "# anna\n")
    write(home / ".config/user-dirs.dirs", 'XDG_DESKTOP_DIR="$HOME/Scrivania"\nXDG_DOCUMENTS_DIR="$HOME/Documenti"\nXDG_PICTURES_DIR="$HOME/Immagini"\n'
                                           'XDG_MUSIC_DIR="$HOME/Musica"\nXDG_VIDEOS_DIR="$HOME/Video"\nXDG_DOWNLOAD_DIR="$HOME/Download"\n')
    write(home / "Documenti/lettera.txt", "Caro Marco,\n" * 200)
    write(home / "Documenti/progetti/tesi.odt", os.urandom(300_000))
    # A big nested tree: 200 folders of 100 small files, a link that leads back
    # up (a loop) in each of the first ones, and a folder of snapshots.
    for d in range(200):
        for f in range(100):
            write(home / f"Documenti/storico/d{d:03d}/f{f:03d}.txt", f"{d}-{f}\n")
        if d < 5:
            (home / f"Documenti/storico/d{d:03d}/loop").symlink_to("../..")
    write(home / "Documenti/.snapshots/1/vecchio.txt", "old\n")
    if os.environ.get("FAKE_FILES"):
        files_fixture(home)
    write(home / "Immagini/foto.png", PNG)
    write(home / "Immagini/vacanze/mare.png", PNG)
    write(home / "Musica/canzone.mp3", os.urandom(50_000))
    write(home / "Download/programma.deb", os.urandom(80_000))
    write(home / "Scrivania/nota.txt", "da fare\n")
    # Firefox.
    ff = home / ".mozilla/firefox"
    write(ff / "profiles.ini", "[Profile0]\nName=default-release\nIsRelative=1\nPath=ab12cd34.default-release\nDefault=1\n\n[General]\nVersion=2\n")
    prof = ff / "ab12cd34.default-release"
    places(prof / "places.sqlite")
    write(prof / "logins.json", json.dumps({"nextId": 3, "logins": [{"id": 1, "hostname": "https://a.example"}, {"id": 2, "hostname": "https://b.example"}]}))
    write(prof / "key4.db", os.urandom(4096))
    write(prof / "extensions.json", json.dumps({"addons": [
        {"id": "uBlock0@raymondhill.net", "type": "extension", "location": "app-profile", "defaultLocale": {"name": "uBlock Origin"}},
        {"id": "pocket@mozilla.org", "type": "extension", "location": "app-system-defaults", "defaultLocale": {"name": "Pocket"}}]}))
    write(prof / "extensions/uBlock0@raymondhill.net.xpi", os.urandom(20_000))
    # Chrome.
    chrome = home / ".config/google-chrome"
    write(chrome / "Local State", json.dumps({"profile": {"info_cache": {"Default": {"name": "Anna"}}}}))
    write(chrome / "Default/Preferences", "{}")
    write(chrome / "Default/Bookmarks", json.dumps({"roots": {
        "bookmark_bar": {"type": "folder", "name": "Bookmarks bar", "children": [
            {"type": "url", "name": "Wikipedia", "url": "https://it.wikipedia.org/", "date_added": "13350000000000000"},
            {"type": "folder", "name": "Lavoro", "children": [{"type": "url", "name": "GitHub", "url": "https://github.com/", "date_added": "13350000000000000"}]}]},
        "other": {"type": "folder", "name": "Other bookmarks", "children": []}}}))
    logins(chrome / "Default/Login Data")
    write(chrome / "Default/Extensions/abcdefghijklmnopabcdefghijklmnop/1.0_0/manifest.json", json.dumps({"name": "__MSG_appName__", "default_locale": "en"}))
    write(chrome / "Default/Extensions/abcdefghijklmnopabcdefghijklmnop/1.0_0/_locales/en/messages.json", json.dumps({"appName": {"message": "Dark Reader"}}))


def fedora(top):
    write(top / "@/etc/os-release", 'PRETTY_NAME="Fedora Linux 41 (Workstation Edition)"\nNAME="Fedora Linux"\nID=fedora\n')
    write(top / "@/etc/fstab", "UUID=2222 / btrfs subvol=root 0 0\nUUID=2222 /home btrfs subvol=@home 0 0\n")
    write(top / "@/var/lib/rpm/rpmdb.sqlite", "x")
    home = top / "@home/marco"
    write(home / ".bashrc", "# marco\n")
    write(home / "Documents/relazione.txt", "Fedora\n" * 100)
    write(home / "Pictures/gatto.png", PNG)


def image(name, args, size_mb):
    with open(name, "wb") as out:
        out.truncate(size_mb * 1024 * 1024)


def main():
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="fake-system-"))
    try:
        tree = work / "ubuntu"
        ubuntu(tree)
        lock = ""
        if os.environ.get("FAKE_FILES"):
            lock = f"chmod 000 {tree}/home/anna/Documenti/verifica/tenere/bloccato.bin {tree}/home/anna/Documenti/verifica/tenere/chiusa"
        script = f"""
set -e
chown -R 0:0 {tree}/etc {tree}/var {tree}/usr
chmod 700 {tree}/etc/NetworkManager/system-connections
chmod 600 {tree}/etc/NetworkManager/system-connections/*
chown -R 1000:1000 {tree}/home
{lock}
rm -f {out}/ubuntu.img
truncate -s 320M {out}/ubuntu.img
mke2fs -q -t ext4 -N 40000 -L ubuntu-root -U 11111111-1111-1111-1111-111111111111 -d {tree} {out}/ubuntu.img
"""
        subprocess.run(["fakeroot", "sh", "-c", script], check=True)
        top = work / "fedora"
        fedora(top)
        script = f"""
set -e
chown -R 0:0 {top}
chown -R 1000:1000 {top}/@home
rm -f {out}/fedora.img
truncate -s 256M {out}/fedora.img
mkfs.btrfs -q -L fedora -U 22222222-2222-2222-2222-222222222222 --rootdir {top} --subvol @ --subvol @home {out}/fedora.img
"""
        subprocess.run(["fakeroot", "sh", "-c", script], check=True)
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
