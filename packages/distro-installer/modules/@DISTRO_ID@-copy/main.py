#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later
"""Copies the system from the installation medium to the disk.

unsquashfs reads the image of the system and unpacks it with every
processor, where Calamares' unpackfs mounts it and copies one file at a
time. Should it fail, the files are copied again with rsync from the image
mounted read-only, so a problem of the fast way never ends an installation.
"""

import os
import re
import subprocess
import tempfile

import libcalamares


def pretty_name():
    return ""


def follow(command, pattern):
    """Runs command and passes its percentages on to the progress bar."""
    libcalamares.utils.debug("running " + " ".join(command))
    process = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    tail = b""
    shown = -1
    while True:
        block = os.read(process.stdout.fileno(), 4096)
        if not block:
            break
        tail = (tail + block)[-4096:]
        found = pattern.findall(tail)
        if found and int(found[-1]) != shown:
            shown = int(found[-1])
            libcalamares.job.setprogress(min(shown, 100) / 100)
    code = process.wait()
    if code != 0:
        libcalamares.utils.warning("ended with {}: {}".format(code, tail.decode("utf-8", "replace")[-1500:]))
    return code


def run():
    root = libcalamares.globalstorage.value("rootMountPoint")
    image = libcalamares.job.configuration.get("source", "")
    if not root or not os.path.ismount(root) or os.path.realpath(root) == "/":
        return ("The disk is not ready", "The place to install to is not mounted: {}".format(root))
    if not os.path.isfile(image):
        return ("The system could not be copied", "The installation medium has no {}".format(image))

    if follow(["unsquashfs", "-force", "-percentage", "-dest", root, image], re.compile(rb"(?:^|\n)(\d{1,3})(?=\n)")) == 0:
        return None

    with tempfile.TemporaryDirectory(prefix="copy-") as mounted:
        subprocess.run(["mount", "-t", "squashfs", "-o", "loop,ro", image, mounted], check=True)
        try:
            code = follow(["rsync", "-aHAXS", "--info=progress2", "--no-inc-recursive", mounted + "/", root + "/"],
                          re.compile(rb"\s(\d{1,3})%"))
        finally:
            subprocess.run(["umount", "--lazy", mounted], check=False)
    if code != 0:
        return ("The system could not be copied",
                "Reading the installation medium or writing to the disk failed. Try another USB port or write the USB stick again.")
    return None
