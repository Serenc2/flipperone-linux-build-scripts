#!/usr/bin/env bash
# Exercise the real packaging script without cloning FlipCTL or compiling Rust.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
cd "$tmp"
export IMG_OUT="$tmp/images" FLIPCTL_DIR="$tmp/source" FLIPCTL_OUT="$tmp/stage"
export KEEP_SRC=yes FLIPCTL_FEATURES=device PATH="$tmp/tools:$PATH"
mkdir -p tools source/{systemd,bin/flipctl,crates/flipper-ui/assets/remote}
printf 'image fixture\n' > source/crates/flipper-ui/assets/remote/panel.txt
for file in flipctl.service flipctl.sysusers.conf 70-flipctl-devices.rules 50-flipctl-networkmanager.rules; do
    printf '%s\n' "$file" > "source/systemd/$file"
done
cat > tools/cargo <<'CARGO'
#!/usr/bin/env bash
set -eu
if [[ $1 == --version ]]; then echo "cargo $TEST_VERSION"; exit 0; fi
[[ $1 == install ]]
printf '%s\n' "$@" > install.args
mkdir -p "$FLIPCTL_OUT/bin"
printf 'test executable\n' > "$FLIPCTL_OUT/bin/flipctl"
chmod 755 "$FLIPCTL_OUT/bin/flipctl"
CARGO
cat > tools/git <<'GIT'
#!/usr/bin/env bash
case "$*" in
    "-C $FLIPCTL_DIR log -1 --format=%ct") echo 1700000000 ;;
    "-C $FLIPCTL_DIR rev-parse --short=12 HEAD") echo abcdef012345 ;;
    *) echo "Unexpected git invocation" >&2; exit 1 ;;
esac
GIT
printf '%s\n' '#!/bin/sh' 'echo aarch64' > tools/uname
chmod +x tools/*
archive=$IMG_OUT/flipctl-overlay.tar.zst
case "$1" in
    valid)
        TEST_VERSION=1.92.0 bash "$repo/build-flipctl.sh"
        grep -Fxq -- --locked install.args
        zstd -tq "$archive"
        mkdir unpacked
        tar --zstd -xf "$archive" -C unpacked
        test -x unpacked/bin/flipctl
        cmp source/crates/flipper-ui/assets/remote/panel.txt unpacked/share/flipctl/assets/remote/panel.txt
        cmp source/systemd/flipctl.service unpacked/lib/systemd/system/flipctl.service
        cmp source/systemd/flipctl.sysusers.conf unpacked/lib/sysusers.d/flipctl.conf
        cmp source/systemd/70-flipctl-devices.rules unpacked/lib/udev/rules.d/70-flipctl-devices.rules
        cmp source/systemd/50-flipctl-networkmanager.rules unpacked/share/polkit-1/rules.d/50-flipctl-networkmanager.rules
        echo "PASS: Cargo 1.92 accepted, locked install and overlay contents verified" ;;
    invalid)
        if TEST_VERSION=1.91.0 bash "$repo/build-flipctl.sh" > build.log 2>&1; then
            echo 'Old Cargo unexpectedly accepted' >&2
            exit 1
        fi
        grep -F 'cargo 1.91.0 is too old' build.log
        grep -Fq 'flipctl needs 1.92' build.log
        test ! -e install.args
        test ! -e "$archive"
        echo "PASS: Cargo 1.91 rejected before installation" ;;
    *) echo 'Expected valid or invalid' >&2; exit 2 ;;
esac
