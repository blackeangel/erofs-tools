#!/bin/sh
# special-bits.sh - setuid, setgid and sticky bits must reach fs_config and come back
#
#   mkfs.erofs makes an image from a tree that has 4755, 2755, 6755, 2775 and 1777 entries,
#   extract.erofs writes fs_config for it, and each of those modes must be in it with its first
#   digit (extract.erofs used to write the low nine bits only: 0755 for a 4755 file, 0777 for a
#   1777 directory, so an image packed again from the extracted tree lost the bits).
#   Then the extracted tree is packed again with that fs_config, and the fs_config of the second
#   image must be the first one, line for line.
#
# usage:  tests/special-bits.sh TOOLS_DIR      TOOLS_DIR has mkfs.erofs and extract.erofs
# needs:  chmod, grep, diff, mkdir, mktemp, printf
# exit:   0 passed, 1 failed

set -u
tools=${1:-}
if [ -z "$tools" ] || [ ! -x "$tools/mkfs.erofs" ] || [ ! -x "$tools/extract.erofs" ]; then
  echo "usage: $0 TOOLS_DIR    (a folder with mkfs.erofs and extract.erofs)" >&2
  exit 1
fi
mkfs=$tools/mkfs.erofs
extract=$tools/extract.erofs

work=$(mktemp -d "${TMPDIR:-/tmp}/erofs-special-bits.XXXXXX") || exit 1
trap 'rm -rf "$work"' EXIT HUP INT TERM
src=$work/src
mkdir -p "$src/bin" "$src/etc/sgid_dir" "$src/tmp" "$work/out1" "$work/out2"

# --- the tree ----------------------------------------------------------------------------------
printf 'x' > "$src/bin/plain"
printf 'x' > "$src/etc/plain.conf"
printf 'x' > "$src/etc/setuid_file"
printf 'x' > "$src/etc/setgid_file"
printf 'x' > "$src/etc/both_bits"
chmod 0755 "$src/bin/plain"
chmod 0644 "$src/etc/plain.conf"
chmod 4755 "$src/etc/setuid_file"
chmod 2755 "$src/etc/setgid_file"
chmod 6755 "$src/etc/both_bits"
chmod 2775 "$src/etc/sgid_dir"
chmod 1777 "$src/tmp"

# what fs_config has to say about them (uid and gid are 0 because of --all-root)
expected='/bin/plain 0 0 0755
/etc/both_bits 0 0 6755
/etc/plain.conf 0 0 0644
/etc/setgid_file 0 0 2755
/etc/setuid_file 0 0 4755
/etc/sgid_dir 0 0 2775
/tmp 0 0 1777'

fail=0
check_config() { # FS_CONFIG LABEL
  printf '%s\n' "$expected" | while IFS= read -r line; do
    grep -Fxq -- "$line" "$1" || echo "$line"
  done > "$work/missing.txt"
  if [ -s "$work/missing.txt" ]; then
    echo "FAIL: $2: fs_config has not these lines:"
    sed 's/^/        /' "$work/missing.txt"
    echo "      and it has for the same paths:"
    printf '%s\n' "$expected" | while IFS= read -r line; do
      grep -F -- "${line%% *} " "$1"
    done | sed 's/^/        /'
    fail=1
  fi
}

# --- image 1: from the tree ----------------------------------------------------------------------
if ! "$mkfs" --all-root -T 1230768000 "$work/image1.img" "$src" > "$work/mkfs1.log" 2>&1; then
  echo "FAIL: mkfs.erofs could not make the image"
  sed 's/^/        /' "$work/mkfs1.log"
  exit 1
fi

# --- extract: the tree and fs_config -----------------------------------------------------------
if ! "$extract" -x -f -s -i "$work/image1.img" -o "$work/out1" > "$work/extract1.log" 2>&1; then
  echo "FAIL: extract.erofs could not unpack the image"
  sed 's/^/        /' "$work/extract1.log"
  exit 1
fi
config1=$work/out1/config/image1_fs_config
if [ ! -s "$config1" ] || [ ! -d "$work/out1/image1" ]; then
  echo "FAIL: extract.erofs wrote no fs_config or no tree (looked for out/config/image1_fs_config and out/image1)"
  find "$work/out1" | sed 's/^/        /'
  exit 1
fi
check_config "$config1" "first image"

# --- image 2: the extracted tree packed again with that fs_config -------------------------------
if ! "$mkfs" -T 1230768000 --fs-config-file="$config1" "$work/image2.img" "$work/out1/image1" \
    > "$work/mkfs2.log" 2>&1; then
  echo "FAIL: mkfs.erofs could not pack the extracted tree again"
  sed 's/^/        /' "$work/mkfs2.log"
  exit 1
fi
if ! "$extract" -x --only-cfg -f -s -i "$work/image2.img" -o "$work/out2" > "$work/extract2.log" 2>&1; then
  echo "FAIL: extract.erofs could not read the second image"
  sed 's/^/        /' "$work/extract2.log"
  exit 1
fi
config2=$work/out2/config/image2_fs_config
check_config "$config2" "second image"
if ! diff "$config1" "$config2" > "$work/config.diff"; then
  echo "FAIL: the fs_config of the second image is not the one of the first:"
  sed 's/^/        /' "$work/config.diff"
  fail=1
fi

if [ "$fail" -ne 0 ]; then
  exit 1
fi
echo "PASS: setuid, setgid and sticky bits are in fs_config and survive the second pack"
