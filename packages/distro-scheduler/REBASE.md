# Moving distro-scheduler to another scx tag

1. Read the new tag's commit (`git ls-remote https://github.com/sched-ext/scx 'refs/tags/vX.Y.Z^{}'`)
   and put tag, commit and the SHA256 of GitHub's archive into
   `debian/upstream-tarball.conf`.
2. Check `rust-version` of `scheds/rust/scx_lavd/Cargo.toml` against the Rust compiler
   `cargo vendor --locked /out/vendor` in the unpacked tree, then
   `cargo tree --locked -p scx_lavd --prefix none -e normal,build > tree.txt`, then
   `python3 -I tools/crates.py generate vendor tree.txt debian/crates.list`.
   Read every change of licence in `debian/crates.list`, regenerate the crates part of
   `debian/copyright` with `tools/crates.py copyright debian/crates.list`.
4. Test on a computer with a kernel that has sched_ext before releasing.

The build fails by itself when the vendored crates or their licences differ from
`debian/crates.list`.
