#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=../../harness/harness.sh
. "$(cd "${BASH_SOURCE[0]%/*}" && pwd)/../../harness/harness.sh"
# shellcheck source=common.sh
. "$(cd "${BASH_SOURCE[0]%/*}" && pwd)/common.sh"

# ---------------------------------------------------------------------------
# Unit tests for the platform-neutral wrappers in lib/platform.sh
#
# The locale tests select a UTF-8 locale, in which the system tools and regex
# library treat multibyte characters as single characters. On glibc, ranges
# such as [0-9] and [a-z] then match non-ASCII characters. The helpers must
# behave byte-wise regardless.
# ---------------------------------------------------------------------------

E_ACUTE=$'\xc3\xa9'
CAPITAL_E_ACUTE=$'\xc3\x89'
SUPERSCRIPT_TWO=$'\xc2\xb2'

__platform_test__use_utf8_locale() {
  export LANG=en_US.UTF-8
  unset LC_ALL
}

# ---------------------------------------------------------------------------
# _platform__make_temp_file / _platform__make_temp_dir
# ---------------------------------------------------------------------------

test__platform__make_temp_file__creates_named_empty_file_in_tmpdir() {
  local root path
  root="$(mktemp -d)"
  path="$(TMPDIR="$root/" _platform__make_temp_file TT_EDITMSG)"
  assert_matches "named PREFIX.XXXXXX in TMPDIR, no double slash" \
    "$path" "^${root}/TT_EDITMSG\.[A-Za-z0-9]{6}$"
  assert_file_exists "file created" "$path"
  assert_output_empty "file is empty" "$(cat "$path")"
  rm -rf "$root"
}

test__platform__make_temp_file__defaults_to_tmp() {
  local path
  path="$(unset TMPDIR; _platform__make_temp_file tt-platform-test)"
  assert_matches "created under /tmp" "$path" '^/tmp/tt-platform-test\.'
  rm -f "$path"
}

test__platform__make_temp_dir__creates_named_empty_dir_in_tmpdir() {
  local root path
  root="$(mktemp -d)"
  path="$(TMPDIR="$root" _platform__make_temp_dir tt-preserve)"
  assert_matches "named PREFIX.XXXXXX in TMPDIR" \
    "$path" "^${root}/tt-preserve\.[A-Za-z0-9]{6}$"
  if [[ -d "$path" ]]; then
    _log_pass "directory created"; _record_pass
  else
    _log_fail "directory created: $path is not a directory"
    _record_fail "directory created: $path is not a directory"
  fi
  assert_output_empty "directory is empty" "$(ls -A "$path")"
  rm -rf "$root"
}

# ---------------------------------------------------------------------------
# _platform__edit_file_inplace
# ---------------------------------------------------------------------------

test__platform__edit_file_inplace__applies_expression() {
  local dir
  dir="$(mktemp -d)"
  printf 'a:1\nb:\n' > "$dir/history"
  _platform__edit_file_inplace '$ s|^b:$|b:2|' "$dir/history"
  assert_eq "last line rewritten" "$(cat "$dir/history")" $'a:1\nb:2'
  _platform__edit_file_inplace '$ d' "$dir/history"
  assert_eq "last line deleted" "$(cat "$dir/history")" 'a:1'
  assert_eq "no temporary file left behind" "$(ls -A "$dir")" 'history'
  rm -rf "$dir"
}

test__platform__edit_file_inplace__keeps_permission_bits() {
  local dir
  dir="$(mktemp -d)"
  printf 'line\n' > "$dir/script"
  chmod 755 "$dir/script"
  _platform__edit_file_inplace 's/line/edited/' "$dir/script"
  assert_eq "content edited" "$(cat "$dir/script")" 'edited'
  if [[ -x "$dir/script" ]]; then
    _log_pass "executable bit kept"; _record_pass
  else
    _log_fail "executable bit kept: file is no longer executable"
    _record_fail "executable bit kept: file is no longer executable"
  fi
  rm -rf "$dir"
}

test__platform__edit_file_inplace__failure_leaves_file_unchanged() {
  local dir exit_code=0
  dir="$(mktemp -d)"
  printf 'keep\n' > "$dir/history"
  _platform__edit_file_inplace 's/unterminated' "$dir/history" 2>/dev/null || exit_code=$?
  assert_failure "invalid expression fails" "$exit_code"
  assert_eq "file unchanged" "$(cat "$dir/history")" 'keep'
  assert_eq "no temporary file left behind" "$(ls -A "$dir")" 'history'
  rm -rf "$dir"
}

# ---------------------------------------------------------------------------
# _platform__sort_lines
# ---------------------------------------------------------------------------

test__platform__sort_lines__sorts_in_byte_order() {
  __platform_test__use_utf8_locale
  assert_eq "punctuation, uppercase, underscore, lowercase" \
    "$(printf '%s\n' a A b B _x .y | _platform__sort_lines | paste -sd ' ' -)" \
    '.y A B _x a b'
  assert_eq "options are passed through" \
    "$(printf '%s\n' b a b | _platform__sort_lines -u | paste -sd ' ' -)" 'a b'
}

test__platform__sort_lines__propagates_failure() {
  local exit_code=0
  _platform__sort_lines --no-such-option < /dev/null 2>/dev/null || exit_code=$?
  assert_failure "sort failure propagated" "$exit_code"
}

# ---------------------------------------------------------------------------
# _platform__convert_lowercase / _platform__convert_uppercase
# ---------------------------------------------------------------------------

test__platform__convert_lowercase__ascii_only() {
  __platform_test__use_utf8_locale
  assert_eq "ASCII lowercased, non-ASCII unchanged" \
    "$(printf 'ABC %s' "$CAPITAL_E_ACUTE" | _platform__convert_lowercase)" \
    "abc $CAPITAL_E_ACUTE"
}

test__platform__convert_uppercase__ascii_only() {
  __platform_test__use_utf8_locale
  assert_eq "ASCII uppercased, non-ASCII unchanged" \
    "$(printf 'in-progress %s' "$E_ACUTE" | _platform__convert_uppercase)" \
    "IN-PROGRESS $E_ACUTE"
}

# ---------------------------------------------------------------------------
# _platform__match_regex
# ---------------------------------------------------------------------------

test__platform__match_regex__ranges_match_ascii_only() {
  __platform_test__use_utf8_locale
  local exit_code
  exit_code=0; _platform__match_regex '7' '^[0-9]$' || exit_code=$?
  assert_success "ASCII digit matches [0-9]" "$exit_code"
  exit_code=0; _platform__match_regex "$SUPERSCRIPT_TWO" '^[0-9]$' || exit_code=$?
  assert_failure "superscript two does not match [0-9]" "$exit_code"
  exit_code=0; _platform__match_regex "$E_ACUTE" '[a-z]' || exit_code=$?
  assert_failure "accented letter does not match [a-z]" "$exit_code"
  exit_code=0; _platform__match_regex "$CAPITAL_E_ACUTE" '[A-Z]' || exit_code=$?
  assert_failure "accented capital does not match [A-Z]" "$exit_code"
}

test__platform__match_regex__sets_bash_rematch() {
  local exit_code=0
  _platform__match_regex 'task-1f2e3d4c' '^([a-z]+)-([0-9a-f]{8})$' || exit_code=$?
  assert_success "pattern matches" "$exit_code"
  assert_eq "first group captured" "${BASH_REMATCH[1]-}" 'task'
  assert_eq "second group captured" "${BASH_REMATCH[2]-}" '1f2e3d4c'
}

test__platform__match_regex__restores_caller_locale() {
  __platform_test__use_utf8_locale
  _platform__match_regex 'a' 'a'
  assert_eq "unset LC_ALL stays unset" "${LC_ALL-unset}" 'unset'
  assert_eq "shell counts characters again" "${#E_ACUTE}" '1'
  LC_ALL=en_US.UTF-8
  _platform__match_regex 'a' 'a'
  assert_eq "set LC_ALL is restored" "$LC_ALL" 'en_US.UTF-8'
  assert_eq "shell still counts characters" "${#E_ACUTE}" '1'
}

# ---------------------------------------------------------------------------
# _platform__count_bytes
# ---------------------------------------------------------------------------

test__platform__count_bytes__counts_bytes_not_characters() {
  __platform_test__use_utf8_locale
  assert_eq "ASCII" "$(_platform__count_bytes 'abc')" '3'
  assert_eq "two-byte character" "$(_platform__count_bytes "$E_ACUTE")" '2'
  assert_eq "empty string" "$(_platform__count_bytes '')" '0'
}

# ---------------------------------------------------------------------------
# _platform__sed_bytewise / _platform__awk_bytewise
# ---------------------------------------------------------------------------

test__platform__sed_bytewise__bracket_expressions_match_bytes() {
  __platform_test__use_utf8_locale
  assert_eq "each byte of a multibyte character is replaced" \
    "$(printf 'a%sb' "$E_ACUTE" | _platform__sed_bytewise 's/[^a-z]/-/g')" 'a--b'
}

test__platform__awk_bytewise__length_counts_bytes() {
  __platform_test__use_utf8_locale
  assert_eq "length() counts bytes" \
    "$(printf '%s\n' "$E_ACUTE" | _platform__awk_bytewise '{ print length($0) }')" '2'
}

run_tests "tt lib/platform (unit)"
