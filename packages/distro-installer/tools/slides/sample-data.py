#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
"""Invented files for the home folder of the capture session.

Usage: sample-data.py HOME ID
Pictures are copies of wallpapers the system ships; every text is made up.
"""

import shutil
import sys
from pathlib import Path


def pdf(path, title, lines):
    """A one page PDF with a title and some lines, written by hand."""
    def escape(text):
        return text.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")

    content = ["BT /F2 24 Tf 64 760 Td (%s) Tj ET" % escape(title)]
    y = 718
    for line in lines:
        content.append("BT /F1 12 Tf 64 %d Td (%s) Tj ET" % (y, escape(line)))
        y -= 22
    stream = "\n".join(content).encode("latin-1")
    objects = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R "
        b"/Resources << /Font << /F1 5 0 R /F2 6 0 R >> >> >>",
        b"<< /Length %d >>\nstream\n" % len(stream) + stream + b"\nendstream",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>",
    ]
    data = bytearray(b"%PDF-1.4\n")
    offsets = []
    for number, body in enumerate(objects, 1):
        offsets.append(len(data))
        data += b"%d 0 obj\n" % number + body + b"\nendobj\n"
    xref = len(data)
    data += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objects) + 1)
    for offset in offsets:
        data += b"%010d 00000 n \n" % offset
    data += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objects) + 1, xref)
    path.write_bytes(bytes(data))


def main(home, distro_id):
    home = Path(home)
    folders = {name: home / name for name in
               ("Desktop", "Documents", "Downloads", "Music", "Pictures", "Videos")}
    for folder in folders.values():
        folder.mkdir(parents=True, exist_ok=True)

    wallpapers = Path("/usr/share/wallpapers")
    for name, source in (("Lake", "lago"), ("Mountains", "montagne"), ("Clearing", "radura"),
                         ("Hills", "colline"), ("Forest", "foresta"), ("Path", "sentiero"),
                         ("Valley", "valle"), ("Stream", "torrente")):
        pictures = sorted(wallpapers.glob(f"{distro_id}-{source}/contents/images*/*.jpg"))
        if pictures:
            shutil.copy(pictures[0], folders["Pictures"] / f"{name}.jpg")

    (folders["Documents"] / "Trip plan.md").write_text(
        "# Weekend in the mountains\n\n"
        "## Saturday\n\n"
        "- Leave at 8:00\n"
        "- Walk to the lake, about two hours\n"
        "- Dinner at the lodge\n\n"
        "## Sunday\n\n"
        "- Early photos from the ridge\n"
        "- Back home before dark\n\n"
        "## To pack\n\n"
        "- Boots, jacket, water\n"
        "- Camera and a spare battery\n", encoding="utf-8")
    (folders["Documents"] / "Shopping list.txt").write_text("Bread\nCoffee\nApples\n", encoding="utf-8")
    (folders["Documents"] / "recipe.py").write_text(
        "def scale(amounts, people):\n"
        "    return {name: grams * people / 4 for name, grams in amounts.items()}\n\n\n"
        "print(scale({'flour': 400, 'water': 260, 'salt': 8}, 6))\n", encoding="utf-8")
    for name in ("Projects", "Recipes", "School"):
        (folders["Documents"] / name).mkdir(exist_ok=True)
    pdf(folders["Documents"] / "Garden project.pdf", "A small garden, season by season", [
        "Spring", "  Sow lettuce and radishes in the first bed.", "  Plant two rows of strawberries by the wall.", "",
        "Summer", "  Water early in the morning.", "  Tie the tomatoes to their canes every week.", "",
        "Autumn", "  Collect seeds from the best plants.", "  Cover the soil with fallen leaves.", "",
        "Winter", "  Draw next year's plan and mend the tools."])
    (folders["Downloads"] / "Invoice example.pdf").write_bytes(
        (folders["Documents"] / "Garden project.pdf").read_bytes())


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
