#!/usr/bin/env python3
"""Check Calculator packaging, accessibility, and privacy boundaries."""

from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PACKAGE = ROOT / "packages/distro-calculator"
CONTROL = (PACKAGE / "debian/control").read_text(encoding="utf-8")
CMAKE = (PACKAGE / "CMakeLists.txt").read_text(encoding="utf-8")
ENGINE = (PACKAGE / "src/calculatorengine.cpp").read_text(encoding="utf-8")
MAIN = (PACKAGE / "src/qml/Main.qml").read_text(encoding="utf-8")
KEY = (PACKAGE / "src/qml/CalculatorKey.qml").read_text(encoding="utf-8")
HISTORY = (PACKAGE / "src/qml/HistoryPanel.qml").read_text(encoding="utf-8")
PROGRAMMER = (PACKAGE / "src/qml/ProgrammerBits.qml").read_text(encoding="utf-8")
APP = (PACKAGE / "src/main.cpp").read_text(encoding="utf-8")
ICON = (PACKAGE / "data/@DISTRO_ID@-calculator.svg").read_text(encoding="utf-8")
DESKTOP = (PACKAGE / "data/@DISTRO_ID@-calculator.desktop").read_text(encoding="utf-8")
DOC = (ROOT / "docs/design/calculator.md").read_text(encoding="utf-8")

assert "libmpfr-dev (>= 4.2.2)" in CONTROL
assert "libgmp-dev (>= 2:6.3.0)" in CONTROL
assert "pkg_check_modules(MPFR REQUIRED IMPORTED_TARGET mpfr)" in CMAKE
assert "pkg_check_modules(GMP REQUIRED IMPORTED_TARGET gmp)" in CMAKE
assert "mpfr_init2(value, Precision)" in ENGINE and "constexpr mpfr_prec_t Precision = 256" in ENGINE
assert "mpz_ior" in ENGINE and "mpz_xor" in ENGINE and "mpz_tstbit" in ENGINE
assert "Motion.reduced" in MAIN and "Motion.fade" in MAIN
assert "org.selvara.controls" in MAIN and "org.selvara.design" in MAIN
assert "calculator: window.calcController" in MAIN
assert "i18n(calculator.error)" in MAIN
assert 'i18nd("selvara-calculator", calculator.error)' not in MAIN
assert "Tokens.font.mono" not in MAIN and "Tokens.font.mono" not in HISTORY
assert "Tokens.font.display" in MAIN and "fontSizeMode: Text.HorizontalFit" in MAIN
assert 'i18n("Calculator")' not in MAIN and 'i18n("A clear view of every step.")' not in MAIN
assert "availableSize()" in APP and "window->showNormal()" in APP
assert "Flickable.VerticalFlick" in MAIN and "sideHistory" in MAIN
assert "span: 2" in MAIN and "flat: false" in KEY and "Tokens.font.title + Tokens.spacing.xs" in KEY
assert "columns: 8" in PROGRAMMER and "uniformCellWidths: true" in PROGRAMMER
assert 'xmlns="http://www.w3.org/2000/svg"' in ICON and "#6BB383" in ICON and "#FF7A00" in ICON
assert "Accessible.name" in MAIN and "Accessible.name" in KEY
for shortcut in ("Ctrl+1", "Ctrl+2", "Ctrl+3", "Ctrl+C", "Ctrl+Z", "Space"):
    assert shortcut in MAIN
assert "selvara-calculator.desktop" in DOC and "defaultLaunchers()" in DOC
assert "Name=Calculator" in DESKTOP and "Name[it]=Calcolatrice" in DESKTOP
for network_marker in ("QNetworkAccessManager", "QNetworkRequest", "https://"):
    assert network_marker not in ENGINE and network_marker not in MAIN
print("Selvara Calculator static checks passed")
