#!/bin/sh
# Run from the build directory with: sh tests/save-buffer.sh
set -eu
dir=$(mktemp -d "${TMPDIR:-/tmp}/qe-save.XXXXXXXX")
trap 'rm -rf "$dir"' EXIT
file=$dir/test.txt

run_qe() {
    "${QE:-./qe}" -q -nw -c utf-8 "$file" "$@" \
        +eval 'exit_qemacs(1)' </dev/null >/dev/null
}

edit() {
    printf test > "$file"
    run_qe "$@"
}

# Saving an undone state moves the save point without discarding redo.
edit +eval 'end_of_buffer()' +eval 'self_insert_command(65)' \
     +eval 'beginning_of_buffer()' +eval 'self_insert_command(66)' \
     +eval 'save_buffer()' +eval 'undo()' +eval 'save_buffer()' \
     +eval 'redo()' +eval 'save_buffer()'
printf BtestA | cmp - "$file"

# Adjacent typing must not coalesce across a save.
edit +eval 'self_insert_command(65)' +eval 'save_buffer()' \
     +eval 'self_insert_command(66)' +eval 'undo()' \
     +eval 'self_insert_command(67)' +eval 'save_buffer()'
printf ACtest | cmp - "$file"

# A new branch can reuse the byte offset of a discarded save point.
edit +eval 'self_insert_command(65)' +eval 'save_buffer()' +eval 'undo()' \
     +eval 'self_insert_command(66)' +eval 'end_of_buffer()' \
     +eval 'self_insert_command(67)' +eval 'undo()' +eval 'save_buffer()'
printf Btest | cmp - "$file"

# Hit the 16 MiB mmap threshold. Both saves must keep the original
# mapping readable, even though no backup rename precedes the write.
file=$dir/large.txt
awk 'BEGIN { for (i = 0; i < 1048576; i++) print "abcdefghijklmno" }' > "$file"
cp "$file" "$dir/expected"
# A directory at the backup path prevents even the tiny build (which
# lacks the backup-inhibited variable) from moving the file aside.
mkdir "$file~"
run_qe +eval 'end_of_buffer()' \
       +eval 'self_insert_command(88)' +eval 'save_buffer()' \
       +eval 'self_insert_command(89)' +eval 'save_buffer()'
printf XY >> "$dir/expected"
cmp "$dir/expected" "$file"
