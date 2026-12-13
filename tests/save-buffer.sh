#!/bin/sh
# Run from the build directory with: sh tests/save-buffer.sh
set -eu
dir=$(mktemp -d "${TMPDIR:-/tmp}/qe-save.XXXXXXXX")
trap 'chmod u+w "$dir/locked" 2>/dev/null || :; rm -rf "$dir"' EXIT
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

# Creating either a visited file or a region output obeys the same umask
# as shell redirection. Saving an existing private file retains its mode.
(
    for mask in 077 002 022; do
        umask "$mask"
        file=$dir/new-$mask
        ref=$dir/reference-$mask
        printf A > "$ref"
        run_qe +eval 'self_insert_command(65)' +eval 'save_buffer()' \
               +eval 'mark_whole_buffer()' +eval "write_region(\"$file.region\")"
        for path in "$file" "$file.region"; do
            cmp "$ref" "$path"
            test "$(ls -ld "$path" | cut -c2-10)" = "$(ls -ld "$ref" | cut -c2-10)"
        done
    done
    file=$dir/new-077
    for backup in 0 1; do
        run_qe +eval "backup_inhibited = $backup" +eval 'self_insert_command(66)' \
               +eval 'save_buffer()'
        test "$(ls -ld "$file" | cut -c2-10)" = 'rw-------'
    done
    printf BBA | cmp - "$file"
)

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

# write-file changes the destination even if the write fails. Undo to
# the original text must still leave it eligible for a batch save.
edit +eval 'self_insert_command(65)' +eval "write_file(\"$dir/missing/out\")" \
     +eval 'undo()' +eval "set_visited_file_name(\"$dir/retry\", \"n\")" \
     +eval 'save_some_buffers(1)'
printf test | cmp - "$dir/retry"

# Rename the file out from under its buffer. Explicit saves recreate
# even a clean file; batch saves should accept a missing modified file.
removed_file() {
    edit +eval "$1" +eval 'switch_to_buffer("renamer")' \
         +eval "set_visited_file_name(\"$file\", \"n\")" \
         +eval "set_visited_file_name(\"$dir/gone\", \"y\")" \
         +eval 'switch_to_buffer("test.txt")' +eval "$2"
    printf test | cmp - "$dir/gone"
}
removed_file 'beginning_of_buffer()' 'save_buffer()'
printf test | cmp - "$file"
removed_file 'self_insert_command(65)' 'save_some_buffers(1)'
printf Atest | cmp - "$file"
removed_file 'self_insert_command(66)' 'save_buffer()'
printf Btest | cmp - "$file"

# Use the temporary directory as the minibuffer's initial directory.
(
    QE=${QE:-./qe}
    case "$QE" in /*) ;; *) QE=$PWD/$QE ;; esac
    cd "$dir"
    file=$PWD/test.txt
    draft() {
        run_qe +eval 'switch_to_buffer("draft")' \
            +eval "define_kbd_macro(\"save\", \"$1\", \"\")" +eval 'save()' \
            +eval "define_kbd_macro(\"answer\", \"${2-}\", \"\")" +eval 'answer()'
    }
    # A clean unnamed buffer needs no prompt; the first save accepts
    # the buffer name, and the next one uses the visited file directly.
    draft 'C-x C-s X C-x C-s RET Y C-x C-s'
    printf XY | cmp - draft
    draft 'X C-x C-s C-g' 'Y C-x C-s n e w RET'
    printf XY | cmp - new
    printf keep > old
    draft 'X C-x C-s o l d RET' 'n Y C-x C-s o t h e r RET'
    printf keep | cmp - old
    printf XY | cmp - other
    draft 'X C-x C-s o l d RET' 'y Z C-x C-s'
    printf XZ | cmp - old
    rm old
)

# Exercise the key dispatcher and single-key save prompts, newest file first.
batch() {
    printf old > "$dir/second"
    edit +eval 'self_insert_command(65)' \
        +eval "find_file(\"$dir/second\")" +eval 'self_insert_command(66)' \
        +eval 'define_kbd_macro("ask", "C-x s", "")' +eval 'ask()' \
        +eval "define_kbd_macro(\"reply\", \"$1\", \"\")" +eval 'reply()' \
        +eval "define_kbd_macro(\"nextreply\", \"${2-}\", \"\")" +eval 'nextreply()'
}
# Each new prompt deliberately stops keyboard macro replay.
batch n '!'
printf Atest | cmp - "$file"
printf old | cmp - "$dir/second"
batch '.'
printf test | cmp - "$file"
printf Bold | cmp - "$dir/second"
batch '!'
printf Atest | cmp - "$file"
printf Bold | cmp - "$dir/second"
batch 'C-g'
printf test | cmp - "$file"
printf old | cmp - "$dir/second"

# Changing the visited name must not carry over the old file's timestamp.
printf keep > "$dir/conflict"
touch -r "$file" "$dir/conflict"
run_qe +eval 'self_insert_command(65)' \
    +eval "set_visited_file_name(\"$dir/conflict\", \"n\")" \
    +eval 'save_some_buffers(1)'
printf keep | cmp - "$dir/conflict"

# Simulate an external replacement through a different buffer. The first
# editing key checks the file before inserting at the restored line/column.
external_change() {
    keys=$1
    shift
    printf 'abc\ndef\n' > "$file"
    printf 'new header\nxyz\n' > "$dir/source"
    run_qe +eval 'next_line()' +eval 'forward_char(2)' "$@" \
        +eval "find_file(\"$dir/source\")" +eval 'mark_whole_buffer()' \
        +eval "write_region(\"$file\")" +eval 'switch_to_buffer("test.txt")' \
        +eval "define_kbd_macro(\"edit\", \"$keys\", \"\")" +eval 'edit()' \
        +eval 'define_kbd_macro("cancel", "C-g", "")' +eval 'cancel()' \
        +eval 'mark_whole_buffer()' +eval "write_region(\"$dir/snapshot\")"
    cmp "$file" "$dir/source"
}
external_change X
printf 'new header\nxyXz\n' | cmp - "$dir/snapshot"
# Undo the typed X, then the entire automatic reload. Redo only the reload.
external_change 'X C-_ C-_'
printf 'abc\ndef\n' | cmp - "$dir/snapshot"
external_change 'X C-_ C-_ C-x r'
cmp "$dir/source" "$dir/snapshot"
external_change X +eval 'self_insert_command(65)'
printf 'abc\ndeAf\n' | cmp - "$dir/snapshot"
external_change X +eval 'global_auto_revert_mode(0)'
printf 'abc\ndef\n' | cmp - "$dir/snapshot"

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

# Simulate a second writer while the sibling temp file is being prepared.
if test "$(uname -s)" = Linux && ldd "${QE:-./qe}" >/dev/null 2>&1; then
    (
        ${CC:-cc} -shared -fPIC "$(dirname "$0")/save-race.c" -o "$dir/race.so"
        file=$(realpath "$dir")/race.txt
        QE_TEST_TARGET=$file
        QE_TEST_REPLACEMENT=$file.other
        export QE_TEST_TARGET QE_TEST_REPLACEMENT
        printf original > "$file"
        printf replacement > "$file.other"
        LD_PRELOAD="$dir/race.so" run_qe +eval 'self_insert_command(65)' +eval 'save_buffer()'
        printf replacement | cmp - "$file"
        unset QE_TEST_REPLACEMENT
        if command -v getfattr >/dev/null && setfattr -n user.qe -v test "$file" 2>/dev/null; then
            LD_PRELOAD="$dir/race.so" run_qe +eval 'self_insert_command(65)' +eval 'save_buffer()'
            test "$(getfattr --only-values -n user.qe-added "$file" 2>/dev/null)" = 1
            printf replacement | cmp - "$file"
        fi
        for tmp in "$dir"/.qe-*; do test ! -e "$tmp"; done
    )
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

# Directory permissions forbid replacement but allow writing the file.
# Skip when privileges or the filesystem override the mode bits.
mkdir "$dir/locked"
mv "$file" "$dir/locked/large.txt"
printf test > "$dir/locked/short.txt"
ln -s locked/short.txt "$dir/short-link"
printf keep > "$dir/locked/shared.txt"
ln "$dir/locked/shared.txt" "$dir/alias"
chmod 0555 "$dir/locked"
if test ! -w "$dir/locked"; then
    file=$dir/short-link
    run_qe +eval 'delete_char(2)' +eval 'save_buffer()'
    test -L "$file"
    printf st | cmp - "$file"
    run_qe +eval 'mark_whole_buffer()' +eval 'kill_region()' +eval 'save_buffer()'
    cmp /dev/null "$file"

    # In-place writes must not silently change other hard links.
    file=$dir/locked/shared.txt
    run_qe +eval 'self_insert_command(65)' +eval 'save_buffer()'
    printf keep | cmp - "$dir/alias"
    printf keep | cmp - "$file"

    # Shifting the whole mapping exposes reads from already overwritten
    # pages. A second save must still see the original buffer contents.
    file=$dir/locked/large.txt
    run_qe +eval 'self_insert_command(65)' +eval 'save_buffer()' \
           +eval 'self_insert_command(66)' +eval 'save_buffer()'
    { printf AB; cat "$dir/expected"; } | cmp - "$file"

    # Truncate the mapped file from another buffer, then read every page.
    printf new > "$dir/source.txt"
    run_qe +eval "find_file(\"$dir/source.txt\")" +eval 'mark_whole_buffer()' \
           +eval "write_region(\"$file\")" +eval 'switch_to_buffer("large.txt")' \
           +eval 'mark_whole_buffer()' +eval "write_region(\"$dir/snapshot\")"
    printf new | cmp - "$file"
    { printf AB; cat "$dir/expected"; } | cmp - "$dir/snapshot"

    file=$dir/readonly.txt
    for inhibit in 1 0; do
        rm -f "$file"
        printf keep > "$file"
        chmod 0444 "$file"
        for answer in n y; do
            run_qe +eval "backup_inhibited = $inhibit" \
                   +eval 'toggle_read_only()' +eval 'self_insert_command(65)' \
                   +eval 'define_kbd_macro("save", "C-x C-s", "")' +eval 'save()' \
                   +eval "define_kbd_macro(\"reply\", \"$answer\", \"\")" +eval 'reply()'
            test "$(ls -ld "$file" | cut -c2-10)" = 'r--r--r--'
            if test "$answer" = n; then
                printf keep | cmp - "$file"
            else
                printf Akeep | cmp - "$file"
            fi
        done
    done
    # A failed batch save during exit must leave the editor and edits live.
    run_qe +eval 'toggle_read_only()' +eval 'self_insert_command(88)' \
           +eval 'define_kbd_macro("quit", "C-x C-c", "")' +eval 'quit()' \
           +eval 'define_kbd_macro("reply", "!", "")' +eval 'reply()' \
           +eval 'mark_whole_buffer()' +eval "write_region(\"$dir/after-exit\")"
    printf XAkeep | cmp - "$dir/after-exit"
    printf Akeep | cmp - "$file"
fi

# With a writable directory but a different owner, fchown fails. Check
# both the saved data and the identity of the original file.
if test "$(id -u)" = 0 && command -v setpriv >/dev/null &&
   setpriv --reuid=1000 --regid=1000 --clear-groups test -x "${QE:-./qe}"; then
    chmod 0711 "$dir"
    mkdir "$dir/other"
    file=$dir/other/test.txt
    printf test > "$file"
    chown 65534:65534 "$file"
    chmod 0666 "$file"
    chown 1000:1000 "$dir/other"
    before=$(stat -c '%i:%u:%g:%a' "$file")
    setpriv --reuid=1000 --regid=1000 --clear-groups "${QE:-./qe}" \
        -q -nw -c utf-8 "$file" +eval 'self_insert_command(65)' \
        +eval 'save_buffer()' +eval 'exit_qemacs(1)' </dev/null >/dev/null
    printf Atest | cmp - "$file"
    test "$before" = "$(stat -c '%i:%u:%g:%a' "$file")"
    for tmp in "$dir/other"/.qe-*; do test ! -e "$tmp"; done
fi
