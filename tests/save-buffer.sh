#!/bin/sh
# Run from the build directory with: sh tests/save-buffer.sh
set -eu
dir=$(mktemp -d "${TMPDIR:-/tmp}/qe-save.XXXXXXXX")
trap 'rm -rf "$dir"' EXIT
file=$dir/test.txt

edit() {
    printf test > "$file"
    "${QE:-./qe}" -q -nw -c utf-8 "$file" "$@" \
        +eval 'exit_qemacs(1)' </dev/null >/dev/null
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
