#!/bin/sh
# Run from the build directory with: sh tests/save-buffer.sh
set -eu
dir=$(mktemp -d "${TMPDIR:-/tmp}/qe-save.XXXXXXXX")
trap 'rm -rf "$dir"' EXIT
file=$dir/test.txt

run_qe() {
    set -- "${QE:-./qe}" -q -nw -c utf-8 "$file" "$@" +eval 'exit_qemacs(1)'
    if command -v timeout >/dev/null; then
        set -- timeout 30 "$@"
    fi
    "$@" </dev/null >/dev/null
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

# A short write must leave the original intact, including below the
# mmap threshold. Ignore SIGXFSZ so write() reports the failure.
file=$dir/small.txt
awk 'BEGIN { for (i = 0; i < 8192; i++) print "abcdefghijklmno" }' > "$file"
cp "$file" "$dir/expected"
(
    trap '' XFSZ
    ulimit -f 64
    run_qe +eval 'end_of_buffer()' +eval 'self_insert_command(88)' \
           +eval 'save_buffer()'
)
cmp "$dir/expected" "$file"
for tmp in "$dir"/.qe-*; do test ! -e "$tmp"; done

# Replace the symlink target, leaving its other hard link alone.
ln "$file" "$dir/old"
ln -s small.txt "$dir/link"
file=$dir/link
run_qe +eval 'end_of_buffer()' +eval 'self_insert_command(88)' +eval 'save_buffer()'
test -L "$file"
cmp "$dir/expected" "$dir/old"
printf X >> "$dir/expected"
cmp "$dir/expected" "$file"

# Check metadata where the filesystem and Linux attribute tools support it.
file=$dir/small.txt
if test "$(uname -s)" = Linux && command -v getfattr >/dev/null &&
   setfattr -n user.qe -v test "$file" 2>/dev/null; then
    run_qe +eval 'self_insert_command(65)' +eval 'save_buffer()'
    test "$(getfattr --only-values -n user.qe "$file" 2>/dev/null)" = test
    { printf A; cat "$dir/expected"; } | cmp - "$file"
fi

# Compare against a file with a different timestamp that is a strict
# prefix of the edited buffer. EOF must prompt, not spin or overwrite.
printf abc > "$file"
cp "$file" "$dir/prefix"
touch -t 200001010000 "$dir/prefix"
run_qe +eval 'end_of_buffer()' +eval 'self_insert_command(88)' \
       +eval "set_visited_file_name(\"$dir/prefix\", \"n\")" +eval 'save_buffer()'
printf abc | cmp - "$dir/prefix"

# Hit the 16 MiB mmap threshold. Both saves must keep the original
# mapping readable, even though no backup rename precedes the write.
file=$dir/large.txt
awk 'BEGIN { for (i = 0; i < 1048576; i++) print "abcdefghijklmno" }' > "$file"
cp "$file" "$dir/expected"
run_qe +eval 'end_of_buffer()' \
       +eval 'self_insert_command(88)' +eval 'save_buffer()' \
       +eval 'self_insert_command(89)' +eval 'save_buffer()'
printf XY >> "$dir/expected"
cmp "$dir/expected" "$file"
test ! -e "$file~"
