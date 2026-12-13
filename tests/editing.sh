#!/bin/sh
# Exercise editor commands through the same +eval interface as config files.
set -eu
dir=$(mktemp -d "${TMPDIR:-/tmp}/qe-edit.XXXXXXXX")
trap 'rm -rf "$dir"' EXIT

check() {
    file=$dir/$1
    printf '%b' "$2" > "$file"
    printf '%b' "$3" > "$dir/expected"
    shift 3
    "$QE" -q -nw -c utf-8 "$file" "$@" +eval 'save_buffer()' \
        +eval 'exit_qemacs(1)' </dev/null >/dev/null
    diff -u "$dir/expected" "$file"
}

# Keep the original column, but select only the inserted whole line.
check column.txt 'copy\noriginal\n' 'copy\ncopy\noriXginal\n' \
    +eval 'copy_region()' +eval 'next_line()' +eval 'forward_char(3)' \
    +eval 'yank()' +eval 'self_insert_command(88)'
check exchange.txt 'copy\noriginal\n' 'copy\noriginal\n' \
    +eval 'copy_region()' +eval 'next_line()' +eval 'forward_char(3)' \
    +eval 'yank()' +eval 'exchange_point_and_mark()' +eval 'kill_region()'
check pop.txt 'one\ntwo\noriginal\n' 'one\ntwo\none\noriXginal\n' \
    +eval 'copy_region()' +eval 'next_line()' +eval 'copy_region()' \
    +eval 'next_line()' +eval 'forward_char(3)' +eval 'yank()' \
    +eval 'yank_pop()' +eval 'self_insert_command(88)'
check region.txt 'abc' 'abcab' \
    +eval 'set_mark_command()' +eval 'forward_char(2)' +eval 'copy_region()' \
    +eval 'end_of_buffer()' +eval 'yank()'
check mixed-pop.txt 'one\ntwo\n' 'one\none\ntwXo\n' \
    +eval 'copy_region()' +eval 'next_line()' +eval 'set_mark_command()' \
    +eval 'forward_char(2)' +eval 'copy_region()' +eval 'yank()' \
    +eval 'yank_pop()' +eval 'self_insert_command(88)'

# Dispatch actual key sequences, including conflicts with old bindings.
check line-key.txt 'one\ntwo\n' 'two\n' \
    +eval 'define_kbd_macro("probe", "C-S-DEL", "")' +eval 'probe()'
if test "$1" = qe; then
    check sentence.txt 'Foo Bar.  Hello.\nnext\n' 'Foo   Hello.\nnext\n' \
        +eval 'forward_char(4)' +eval 'define_kbd_macro("probe", "M-k", "")' +eval 'probe()'
fi
check keys.txt '   abc' 'Y   Xabc' \
    +eval 'define_kbd_macro("probe", "C-x 3 S-TAB M-m X S-TAB Y", "")' +eval 'probe()'
check completion.txt '   abc' '   Xabc' \
    +eval 'define_kbd_macro("probe", "M-x B A C K - T O - I TAB RET X", "")' +eval 'probe()'
check search.txt 'get_-USER\t\nname!' 'get_-USER\t\nnameX!' \
    +eval 'search_forward("get  user name")' +eval 'self_insert_command(88)'
check reverse-search.txt 'a_b a---b' 'a_b Xa---b' \
    +eval 'end_of_buffer()' +eval 'search_backward("a -b")' +eval 'self_insert_command(88)'
check greedy.txt 'a---x' 'a---Xx' \
    +eval 'search_forward("a -")' +eval 'self_insert_command(88)'
check reverse-incremental.txt 'a b a__b' 'a b Xa__b' \
    +eval 'define_kbd_macro("probe", "M-> C-r a SPC b RET X", "")' +eval 'probe()'
check incremental.txt 'a_b a b' 'a_bX a b' \
    +eval 'define_kbd_macro("probe", "C-s a SPC b RET X", "")' +eval 'probe()'
check literal.txt 'a_b a b' 'a_b a bX' \
    +eval 'define_kbd_macro("probe", "C-s a SPC b M-s SPC RET X", "")' +eval 'probe()'
check bounded.txt 'ab a_b' 'ab aX_b' \
    +eval 'forward_char(4)' +eval 'search_backward("a b")' +eval 'self_insert_command(88)'
check spaces.txt 'a__b a b' 'a__b a bX' \
    +eval 'search_forward("[Literal] a b")' +eval 'self_insert_command(88)'
check replace.txt 'ab a_b a b' 'ab a_b X' +eval 'replace_string("a b", "X")'
check keep.txt abc XYabc \
    +eval 'define_kbd_macro("probe", "X C-x k", "")' +eval 'probe()' \
    +eval 'define_kbd_macro("decline", "n Y", "")' +eval 'decline()'
check discard.txt abc abc \
    +eval 'define_kbd_macro("probe", "X C-x k", "")' +eval 'probe()' \
    +eval 'define_kbd_macro("accept", "y", "")' +eval 'accept()'

# Copy 121 lines and cycle to the oldest surviving entry after wraparound.
awk 'BEGIN { for (i = 0; i < 121; i++) print i }' > "$dir/ring.txt"
awk 'BEGIN { for (i = 0; i < 121; i++) print "copy_region()\nnext_line()"
             print "yank()"
             for (i = 1; i < 120; i++) print "yank_pop()" }' > "$dir/ring.qe"
{ cat "$dir/ring.txt"; echo 1; } > "$dir/expected"
"$QE" -q -nw -c utf-8 "$dir/ring.txt" +load "$dir/ring.qe" \
    +eval 'save_buffer()' +eval 'exit_qemacs(1)' </dev/null >/dev/null
diff -u "$dir/expected" "$dir/ring.txt"

check words.txt 'getHTTPResponseCode' 'getResponseCode' \
    +eval 'forward_word(2)' +eval 'backward_kill_word()'
check acronym.txt 'getHTTPResponseCode' 'getHTTPCode' \
    +eval 'end_of_buffer()' +eval 'backward_word(2)' +eval 'kill_word()'
check snake.txt 'abc_foo42Bar' 'abc_Bar' \
    +eval 'forward_word(2)' +eval 'backward_kill_word()'
check whole.txt 'getHTTPResponseCode next' ' next' \
    +eval 'global_subword_mode(0)' +eval 'kill_word()'
check case.txt 'getHTTPResponseCode' 'GEThttpResponseCode' \
    +eval 'upcase_word()' +eval 'downcase_word()'
check caps.txt '_getHTTPResponseCode' '_GetHTTPResponseCode' \
    +eval 'capitalize_word()'
check wholecase.txt 'getHTTPResponseCode' 'Gethttpresponsecode' \
    +eval 'global_subword_mode(0)' +eval 'capitalize_word()'
check mixed.txt 'one二三Foo' 'oneFoo' \
    +eval 'forward_word(2)' +eval 'backward_kill_word()'
check accents.txt 'caféBar' 'Bar' +eval 'kill_word()'
check renamed.txt abc Xabc \
    +eval 'rename_buffer("new name")' +eval 'switch_to_buffer_other_window("second")' \
    +eval 'switch_to_buffer("new name")' +eval 'self_insert_command(88)'
printf 'hello' > "$dir/locked.txt"
check original.txt abc Xabc \
    +eval "find_file_read_only_other_window(\"$dir/locked.txt\")" \
    +eval 'self_insert_command(89)' +eval 'toggle_read_only()' \
    +eval 'self_insert_command(90)' +eval 'save_buffer()' \
    +eval 'other_window()' +eval 'self_insert_command(88)'
printf Zhello | cmp - "$dir/locked.txt"
check revert.txt abc aYbc \
    +eval 'define_kbd_macro("answer", "y", "")' \
    +eval 'self_insert_command(88)' +eval 'revert_buffer()' +eval 'answer()' \
    +eval 'self_insert_command(89)'
check revert-undo.txt 'xyz\n' 'Qxyz\n' \
    +eval 'define_kbd_macro("answer", "y", "")' \
    +eval 'self_insert_command(81)' +eval 'revert_buffer()' +eval 'answer()' \
    +eval 'undo()'
check revert-undo-twice.txt 'xyz\n' 'xyz\n' \
    +eval 'define_kbd_macro("answer", "y", "")' \
    +eval 'self_insert_command(81)' +eval 'revert_buffer()' +eval 'answer()' \
    +eval 'undo()' +eval 'undo()'
check cancel.txt abc Xabc \
    +eval 'define_kbd_macro("cancel", "C-g", "")' \
    +eval 'self_insert_command(88)' +eval 'revert_buffer()' +eval 'cancel()'
# Answer an outstanding revert after its buffer has been killed. The
# replacement window's edits must survive the stale confirmation.
printf keep > "$dir/vanished.txt"
check survivor.txt abc Xabc \
    +eval 'self_insert_command(88)' +eval "find_file(\"$dir/vanished.txt\")" \
    +eval 'revert_buffer()' +eval 'kill_buffer("vanished.txt")' \
    +eval 'switch_to_buffer("survivor.txt")' \
    +eval 'define_kbd_macro("answer", "y", "")' +eval 'answer()'

# Mark the navigated position with X. Edits eight positions apart merge
# on both sides of the newer edit; nine positions apart they stay distinct.
changes() {
    check "$1" 0123456789abcdef "$2" \
        +eval "forward_char($3)" +eval 'self_insert_command(65)' \
        +eval "$4" +eval 'self_insert_command(66)' +eval 'end_of_buffer()' \
        +eval 'goto_last_change()' +eval 'goto_last_change()' \
        +eval 'self_insert_command(88)'
}
changes left8.txt  A01234567BX89abcdef 0 'forward_char(8)'
changes left9.txt  AX012345678B9abcdef 0 'forward_char(9)'
changes right8.txt BX0123456A789abcdef 7 'beginning_of_buffer()'
changes right9.txt B01234567AX89abcdef 8 'beginning_of_buffer()'
check reverse.txt '0123456789' 'A0123456789BX' \
    +eval 'self_insert_command(65)' +eval 'end_of_buffer()' \
    +eval 'self_insert_command(66)' +eval 'undo()' +eval 'redo()' \
    +eval 'beginning_of_buffer()' +eval 'goto_last_change()' \
    +eval 'goto_last_change()' +eval 'goto_last_change_reverse()' \
    +eval 'self_insert_command(88)'

# Push the first edit beyond the 4096-entry snapshot. Load in batches
# below the script size limit. Only the most recent location is visible.
awk 'BEGIN { for (i = 0; i < 512; i++) print "beginning_of_buffer()\nself_insert_command(66)" }' > "$dir/batch"
tail_text=$(awk 'BEGIN { for (i = 1; i < 4096; i++) printf "B" }')
check truncated.txt 0123456789 "BX${tail_text}0123456789A" \
    +eval 'end_of_buffer()' +eval 'self_insert_command(65)' \
    +load "$dir/batch" +load "$dir/batch" +load "$dir/batch" +load "$dir/batch" \
    +load "$dir/batch" +load "$dir/batch" +load "$dir/batch" +load "$dir/batch" \
    +eval 'end_of_buffer()' +eval 'goto_last_change()' +eval 'goto_last_change()' \
    +eval 'self_insert_command(88)'

# 2^32 + 4 would set a valid width if narrowed before validation.
check overflow.txt abc '   abc' \
    +eval 'set_indent_width(3)' +eval 'set_indent_width(4294967300)' \
    +eval 'tabulate()'
check width-string.txt abc '   abc' \
    +eval 'indent_width = 3' +eval 'indent_width = "4294967300"' \
    +eval 'tabulate()'
if test "$1" = qe; then
    # Neither QScript integers nor numeric strings may wrap into a valid
    # offset, style or generic variable. Ordinary offsets still clamp.
    check offsets.txt abc aXbc \
        +eval 'point = 1' +eval 'point = 4294967298' \
        +eval 'mark = 99' +eval 'mark = -4294967295' \
        +eval 'if (mark == 3) self_insert_command(88)'
    check numbers.txt abc 333abc \
        +eval 'macro_counter = 3' +eval 'macro_counter = "4294967298"' \
        +eval 'self_insert_command(macro_counter + 48)' \
        +eval 'macro_counter = -4294967294' +eval 'self_insert_command(macro_counter + 48)' \
        +eval 'macro_counter = "999999999999999999999"' +eval 'self_insert_command(macro_counter + 48)'
    check user.txt abc Xabc \
        +eval 'user_number = 4294967298' +eval 'user_number = "string"' \
        +eval 'if (user_number == "string") self_insert_command(88)'
    check style.txt abc Xabc \
        +eval 'region_style = 3' +eval 'region_style = "4294967298"' \
        +eval 'if (region_style == 3) self_insert_command(88)'
fi
check local.txt abc '  abc' \
    +eval 'set_indent_width(2)' +eval 'default_indent_width = 5' +eval 'tabulate()'
check windows.txt abc '        abc' \
    +eval 'split_window_below()' +eval 'set_indent_width(3)' \
    +eval 'default_indent_width = 5' +eval 'tabulate()' \
    +eval 'other_window()' +eval 'beginning_of_buffer()' +eval 'tabulate()'

if test "$1" = qe && test "$2" = yes; then
    mkdir -p "$dir/browse/sub"
    printf abc > "$dir/browse/sub/inner.txt"
    check browse/file.txt abc abc \
        +eval 'define_kbd_macro("probe", "C-x d C-p a C-n g a X C-x C-s", "")' +eval 'probe()'
    printf Xabc | cmp - "$dir/browse/sub/inner.txt"
    check browse/file.txt abc Xabc \
        +eval 'define_kbd_macro("probe", "C-x d g a X", "")' +eval 'probe()'
    # A full-window listing should see a newly created file after g.
    "$QE" -q -nw -c utf-8 "$dir/browse" +eval 'mark_whole_buffer()' \
        +eval "write_region(\"$dir/browse/fresh.txt\")" \
        +eval 'define_kbd_macro("probe", "g M-< C-s f r e s h RET a X C-x C-s", "")' \
        +eval 'probe()' +eval 'exit_qemacs(1)' </dev/null >/dev/null
    grep -q '^X' "$dir/browse/fresh.txt"
    # Find a whole identifier at its end; inserting before it moves the
    # saved return position. A failed lookup must not push a location.
    check tags.c 'int foo_bar(void) {}\n  foo_bar();\n' \
        'int Xfoo_bar(void) {}\n  foo_barY();\n' \
        +eval 'next_line()' +eval 'forward_char(9)' \
        +eval 'define_kbd_macro("jump", "M-. X", "")' +eval 'jump()' \
        +eval 'find_tag("missing")' \
        +eval 'define_kbd_macro("back", "M-, Y", "")' +eval 'back()'
    # Between words there is no identifier at point. Complete a tag and
    # return to the same position inside the whitespace, even after edits.
    check gap.c 'int foo;\nint bar;\n  foo \t bar;\n' \
        'int foo;\nint Xbar;\n  foo Y\t bar;\n' \
        +eval 'goto_line(3)' +eval 'forward_char(6)' \
        +eval 'define_kbd_macro("probe", "M-. b a TAB RET X M-, Y", "")' +eval 'probe()'
    check cancel-tag.c 'int foo;\n  foo   bar;\n' 'int foo;\n  foo X  bar;\n' \
        +eval 'next_line()' +eval 'forward_char(6)' \
        +eval 'define_kbd_macro("probe", "M-. f C-g", "")' +eval 'probe()' \
        +eval 'self_insert_command(88)'
    check nested.c 'int foo;\nint bar;\n  foo;\n' \
        'int foo;\nint bXar;\n  Yfoo;\n' \
        +eval 'goto_line(3)' +eval 'forward_char(2)' \
        +eval 'define_kbd_macro("probe", "M-. C-n C-f M-. M-, X M-, Y", "")' +eval 'probe()'
    printf 'int other(void) {}\n' > "$dir/other.c"
    check caller.c '  other();\n' '  Yother();\n' \
        +eval "find_file_other_window(\"$dir/other.c\")" +eval 'other_window()' \
        +eval 'forward_char(2)' \
        +eval 'define_kbd_macro("probe", "M-. X C-x C-s M-, Y", "")' +eval 'probe()'
    printf 'int Xother(void) {}\n' | cmp - "$dir/other.c"
    check comments.c '  foo();\nbar();' '  /* foo(); */\nbar();' \
        +eval 'define_kbd_macro("probe", "M-;", "")' +eval 'probe()'
    check inline.c 'a = foo + 1;' 'a = /* foo */ + 1;' \
        +eval 'forward_char(4)' +eval 'set_mark_command()' +eval 'forward_char(3)' \
        +eval 'comment_dwim()'
    check existing.c 'int i; /* test */' '// int i; /* test */' +eval 'comment_dwim()'
    check comments.cpp '  foo();' '  // foo();' +eval 'comment_dwim()'
    check block.py '  one\n    two\n\n  three\n' '  # one\n  #   two\n\n  three\n' \
        +eval 'define_kbd_macro("probe", "C-SPC C-n C-n C-n M-;", "")' +eval 'probe()'
    check align.py '\tfirst\n    second\n \tthird\n' '\t# first\n    # second\n \t# third\n' \
        +eval 'mark_whole_buffer()' +eval 'comment_dwim()'
    check split-tab.py '  one\n\ttwo\n \tthree\n' '  # one\n  #   two\n  #   three\n' \
        +eval 'mark_whole_buffer()' +eval 'comment_dwim()'
    check align.c '\tfirst\n    second\n' '\t/* first */\n  /*   second */\n' \
        +eval 'mark_whole_buffer()' +eval 'comment_dwim()'
    check roundtrip.py '\tfirst\n    second\n' '\tfirst\n    second\n' \
        +eval 'mark_whole_buffer()' +eval 'comment_dwim()' \
        +eval 'mark_whole_buffer()' +eval 'comment_dwim()'
    for ext in org ex jl nim tcl coffee toml properties; do
        check "comment.$ext" '  abc' '  # abc' \
            +eval 'define_kbd_macro("probe", "M-;", "")' +eval 'probe()'
    done
    for ext in json js ts go java rs zig; do
        check "comment.$ext" abc '// abc' +eval 'comment_dwim()'
    done
    check Dockerfile 'FROM base' '# FROM base' +eval 'comment_dwim()'
    check comment.tex abc '% abc' +eval 'comment_dwim()'
    check comment.texi abc '@c abc' +eval 'comment_dwim()'
    check comment.erl abc '% abc' +eval 'comment_dwim()'
    check comment.vim abc '" abc' +eval 'comment_dwim()'
    check comment.f90 abc '! abc' +eval 'comment_dwim()'
    check comment.ml abc '(* abc *)' +eval 'comment_dwim()'
    check uncomment.ml '(* abc *)' abc +eval 'comment_dwim()'
    check uncomment.py '  # one\n  #   two\n\n  # three\n' '  one\n    two\n\n  three\n' \
        +eval 'define_kbd_macro("probe", "M-4 M-;", "")' +eval 'probe()'
    check comment.vue '  <p>文本</p>' '  <!-- <p>文本</p> -->' +eval 'comment_dwim()'
    check toggle.vue '  <p>文本</p>' '  <p>文本</p>' \
        +eval 'define_kbd_macro("probe", "M-; M-;", "")' +eval 'probe()'
    # Save the intermediate state so a no-op save after undo cannot hide
    # a broken replay. Exercise both directions of the toggle and redo.
    comment_undo() {
        check "$1" "$2" "$2" +eval 'mark_whole_buffer()' +eval 'comment_dwim()' \
            +eval 'save_buffer()' +eval 'undo()'
        check "$1" "$2" "$3" +eval 'mark_whole_buffer()' +eval 'comment_dwim()' \
            +eval 'undo()' +eval 'redo()'
        check "$1" "$3" "$3" +eval 'mark_whole_buffer()' +eval 'comment_dwim()' \
            +eval 'save_buffer()' +eval 'undo()'
    }
    comment_undo undo.c 'foo();' '/* foo(); */'
    comment_undo undo.html '<p>x</p>' '<!-- <p>x</p> -->'
    comment_undo undo.ml 'let x = 1' '(* let x = 1 *)'
    comment_undo undo.pas 'abc' '{ abc }'
    comment_undo undo.st 'abc' '" abc "'
    comment_undo undo.a68 'abc' '# abc #'
    comment_undo undo.mdx 'abc' '{/* abc */}'
    comment_undo undo.py '  one\n\ttwo\n' '  # one\n  #   two\n'
    comment_undo fallback.c '/* a */ b\nc\n' '// /* a */ b\n// c\n'
    check suffix.py 'abc tail' 'abc tail' \
        +eval 'set_mark_command()' +eval 'forward_char(3)' +eval 'comment_dwim()' \
        +eval 'save_buffer()' +eval 'undo()'
    check boundary.c abc Xabc \
        +eval 'self_insert_command(88)' +eval 'comment_dwim()' \
        +eval 'comment_dwim()' +eval 'undo()' +eval 'undo()'
    check locked.js 'foo();' 'foo();' \
        +eval 'define_kbd_macro("probe", "C-x C-q M-;", "")' +eval 'probe()'
    check transpose.txt 'getHTTPResponseCode' 'HTTPgetResponseCode' \
        +eval 'forward_word()' +eval 'transpose_words()'
    check Makefile 'all:\n' 'all:\n\t2' \
        +eval 'end_of_buffer()' +eval 'tabulate()' \
        +eval 'self_insert_command(tab_width + 48)'
    check module.cjs abc Xabc \
        +eval 'if (mode_name == "Javascript") self_insert_command(88)'
    for ext in vue jsp gsp asp aspx ascx; do
        check "template.$ext" '<p/>' 'X<p/>' \
            +eval 'if (mode_name == "html-src") self_insert_command(88)'
    done
    for ext in java py; do
        check "four.$ext" abc 4422abc \
            +eval 'self_insert_command(tab_width + 48)' \
            +eval 'self_insert_command(indent_width + 48)' \
            +eval 'set_mode("Text")' \
            +eval 'self_insert_command(tab_width + 48)' \
            +eval 'self_insert_command(indent_width + 48)'
    done
    check modes.txt abc 25abc \
        +eval 'default_indent_width = 5' +eval 'set_mode("Bazel")' \
        +eval 'self_insert_command(indent_width + 48)' +eval 'set_mode("Text")' \
        +eval 'self_insert_command(indent_width + 48)'
    check arrays.c 'int a[] =\n{\n1,\n2,\n};\n' \
        'int a[] =\n  {\n    1,\n    2,\n  };\n' +eval 'indent_buffer()'
    check blocks.cpp 'void f()\n{\nif (x)\n{\nf();\n}\n}\n' \
        'void f()\n{\n  if (x)\n    {\n      f();\n    }\n}\n' +eval 'indent_buffer()'
fi
