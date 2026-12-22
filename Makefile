# Entry point for the build, the development VM and the tests.
# Every target delegates to a script; configuration lives in branding.env
# and build/config.env.

SHELL := /bin/bash
.SHELLFLAGS := -euo pipefail -c
.NOTPARALLEL:
.DEFAULT_GOAL := help

SCRIPTS := build/scripts
DEVVM := build/devvm/devvm.sh

ARCH ?= amd64

.PHONY: help container packages repo repo-serve repo-serve-stop lint shellcheck clean \
        vm-create vm-start vm-stop vm-status vm-ssh vm-info vm-install \
        vm-screenshot vm-destroy smoke perf perf-memory perf-frames privacy gallery iso test-boot test-install \
        lint-strings lint-consistency lint-accessibility lint-contrast lint-corners lint-features lint-actions lint-panorama-glass lint-fastfetch test-actions test-rings-restore test-shell backup-local backup-key apt-public

help:
	@echo "Build:"
	@echo "  make container        build the Debian build container image"
	@echo "  make packages         build every package in packages/ (out/packages/)"
	@echo "  make repo             build packages and publish the signed APT repo (out/repo/)"
	@echo "  make repo-serve       serve out/repo to the dev VM (systemd user unit)"
	@echo "  make repo-serve-stop  stop serving out/repo"
	@echo "  make lint             lintian on the built packages"
	@echo "  make shellcheck       shellcheck on every shell script"
	@echo "  sudo make iso ARCH=amd64|arm64  live ISO in out/iso/ (root: live-build needs a privileged container)"
	@echo "  make clean            remove build outputs (keeps the dev VM and caches)"
	@echo "Dev VM:"
	@echo "  make vm-create        create and provision the Plasma dev VM"
	@echo "  make vm-start | vm-stop | vm-status | vm-info | vm-ssh"
	@echo "  make vm-install PKG=<name>   install the latest built .deb of a package"
	@echo "  make vm-screenshot [FILE=out/devvm/screen.png]"
	@echo "  make vm-destroy       delete the VM disk"
	@echo "Tests:"
	@echo "  make test-boot ARCH=amd64|arm64  boot the ISO in QEMU (UEFI, and BIOS for amd64), out/test/"
	@echo "  make test-install          live, offline install, installed system, smoke and privacy (UEFI with Secure Boot, BIOS), out/iso-test/"
	@echo "  make privacy [PRIVACY_ARGS=--apps]  reboot the dev VM and report its outbound connections (out/privacy/)"
	@echo "  make gallery          smoke test in the dark and light theme, out/gallery.html"
	@echo "  make perf             only the performance checks of make smoke (ADR-0158)"
	@echo "  make perf-memory      only the low-memory test of make smoke (ADR-0173)"
	@echo "  make perf-frames PERF_VM=DIR PERF_OUT=DIR [DEVVM_GPU=virgl]"
	@echo "                        KWin frame times per animation on a copy of an installed system"
	@echo "  make smoke            smoke test of the shell and key apps in the running dev VM (out/smoke/)"
	@echo "  make lint-strings     no system jargon in any interface string (ADR-0171)"
	@echo "  make lint-consistency every colour and font size from the design tokens (ADR-0171)"
	@echo "  make lint-accessibility every control has a name for screen readers (spec 15)"
	@echo "  make lint-corners     no dark pixels in the rounded corners of any control (Nightly 3)"
	@echo "  make lint-contrast    every text colour of the design tokens reaches WCAG AA (spec 15)"
	@echo "  make test-shell       names and icons of third-party apps (ADR-0437; the shell's C++ tests run in its package build)"
	@echo "  make lint-actions     every action of the Actions menu complete in six languages (ADR-0461)"
	@echo "  make lint-fastfetch   the system fastfetch output fits the default terminal window"
	@echo "  make test-actions     the Actions registry against the shortcut daemon, and the menu (ADR-0461)"
	@echo "  make lint-features    every feature has a Welcome page and a slide, complete texts (ADR-0425)"
	@echo "Local:"
	@echo "  make apt-public       build the public APT repository in out/apt-public/, signed with the release key"
	@echo "  make backup-local     back up the untracked notes and the dev keys (encrypted) to ~/Backups/selvara/"
	@echo "  make backup-key       create the key that encrypts the dev-key backup (run once)"

container:
	$(SCRIPTS)/container.sh build

packages:
	$(SCRIPTS)/build-packages.sh

repo: packages
	$(SCRIPTS)/publish-repo.sh

apt-public: packages
	mkdir -p out && flock out/.build.lock CONTAINER_RELEASE_KEY=1 $(SCRIPTS)/container.sh run env RELEASE_GNUPGHOME=/dev-state/release-gnupg build/scripts/inner/publish-public.sh

repo-serve:
	$(SCRIPTS)/publish-repo.sh serve

repo-serve-stop:
	$(SCRIPTS)/publish-repo.sh serve-stop

lint:
	$(SCRIPTS)/build-packages.sh lint

shellcheck:
	$(SCRIPTS)/container.sh run build/scripts/inner/shellcheck.sh

clean:
	rm -rf out/build out/packages out/repo out/logs

vm-create:
	$(DEVVM) create

vm-start:
	$(DEVVM) start

vm-stop:
	$(DEVVM) stop

vm-status:
	$(DEVVM) status

vm-ssh:
	$(DEVVM) ssh

vm-info:
	$(DEVVM) info

vm-install:
	@test -n "$(PKG)" || { echo "usage: make vm-install PKG=<package>"; exit 2; }
	$(SCRIPTS)/build-packages.sh vm-install $(PKG)

FILE ?= out/devvm/screen.png
vm-screenshot:
	$(DEVVM) screenshot $(FILE)

vm-destroy:
	$(DEVVM) destroy --yes

smoke:
	tests/smoke/smoke.sh

perf:
	SMOKE_PERF_ONLY=1 tests/smoke/smoke.sh

perf-memory:
	SMOKE_PERF_ONLY=memory tests/smoke/smoke.sh

perf-frames:
	build/scripts/vm-slot.sh tests/perf/frames.sh vm $(PERF_VM) $(PERF_OUT)

privacy:
	tests/privacy/privacy.sh $(PRIVACY_ARGS)

gallery:
	tests/smoke/gallery.sh

iso:
	$(SCRIPTS)/build-iso.sh $(ARCH)

test-boot:
	tests/vm/test-boot.sh $(ARCH)

test-install:
	tests/vm/test-install.sh

lint-strings:
	python3 -I tests/lint/strings.py

lint-consistency:
	python3 -I tests/lint/consistency.py

lint-accessibility:
	python3 -I tests/lint/accessibility.py

lint-fastfetch:
	python3 -I tests/fastfetch/check-width.py

lint-corners:
	tests/design/corners/check.sh

lint-contrast:
	python3 -I tests/lint/contrast.py
	python3 -I tests/lint/gtk-contrast.py

lint-features:
	python3 -I tests/features/check-features.py

lint-actions:
	python3 -I tests/actions/check-catalogue.py

lint-panorama-glass:
	python3 -I tests/shell/check-panorama-glass.py

test-actions:
	tests/actions/run.sh

test-rings-restore:
	tests/rings/marker-test.sh
	tests/drivers/test-undo-595.sh

test-shell:
	python3 -I tests/shell/check-app-names.py
	python3 -I tests/shell/check-motion.py
	python3 -I tests/shell/check-update-policy.py

backup-local:
	@test -x $(SCRIPTS)/backup-local.sh || { echo "backup-local.sh is a local-only helper and is not in this checkout"; exit 1; }
	$(SCRIPTS)/backup-local.sh

backup-key:
	$(SCRIPTS)/backup-local.sh --setup-key
