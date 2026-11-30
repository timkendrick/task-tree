# Platform-neutral wrappers for tt bootstrap CLI scripts.
# Source this file; do not execute directly.
#
# The CLI runs on macOS (Bash 3.2, BSD tools) and on Linux (Bash 5, GNU or
# uutils tools). Some commands behave differently across these platforms:
#
#   - Flags differ between the tool families, e.g. `mktemp -t` and `sed -i`.
#   - The locale changes what a character range such as [a-z] matches. Under
#     glibc in a UTF-8 locale, [0-9] matches superscript digits and [a-z]
#     matches accented letters. It also changes sort order and case mapping.
#
# Every helper here uses one form that behaves the same on all platforms.
# Text helpers run in the C locale, so they compare and count bytes, and
# ranges and case mapping cover ASCII only. Other modules call these helpers
# instead of the underlying commands, so no caller needs to know the platform.
#
# Public surface:
#   _platform__make_temp_file: create an empty temporary file
#   _platform__make_temp_dir: create an empty temporary directory
#   _platform__edit_file_inplace: apply a sed expression to a file in place
#   _platform__sort_lines: sort lines in byte order
#   _platform__convert_lowercase: lowercase ASCII letters from stdin
#   _platform__convert_uppercase: uppercase ASCII letters from stdin
#   _platform__match_regex: match a string against an ERE, byte-wise
#   _platform__count_bytes: print the length of a string in bytes
#   _platform__sed_bytewise: run sed in the C locale
#   _platform__awk_bytewise: run awk in the C locale

# Usage: __platform__run_bytewise COMMAND [ARGS...]
# Runs COMMAND in the C locale and returns its exit status. COMMAND may be an
# external program or a shell function. The shell assignment applies the
# locale to the shell itself, which evaluates [[ =~ ]] and ${#...}. The
# environment prefix applies it to external programs. The caller's LC_ALL is
# restored afterwards, or unset if it was unset before.
__platform__run_bytewise() {
  local saved_lc_all="${LC_ALL-}" lc_all_was_set="${LC_ALL+set}" status=0
  LC_ALL=C
  LC_ALL=C "$@" || status=$?
  if [[ -n "$lc_all_was_set" ]]; then
    LC_ALL="$saved_lc_all"
  else
    unset LC_ALL
  fi
  return "$status"
}

# Usage: __platform__print_temp_root
# Prints the directory for temporary files, without a trailing slash.
__platform__print_temp_root() {
  local root="${TMPDIR:-/tmp}"
  printf '%s' "${root%/}"
}

# Usage: _platform__make_temp_file PREFIX
# Creates an empty file named PREFIX.XXXXXX in $TMPDIR (default /tmp), with
# the X characters replaced by random characters. Prints its path.
_platform__make_temp_file() {
  local prefix="$1"
  mktemp "$(__platform__print_temp_root)/${prefix}.XXXXXX"
}

# Usage: _platform__make_temp_dir PREFIX
# Creates an empty directory named PREFIX.XXXXXX in $TMPDIR (default /tmp),
# with the X characters replaced by random characters. Prints its path.
_platform__make_temp_dir() {
  local prefix="$1"
  mktemp -d "$(__platform__print_temp_root)/${prefix}.XXXXXX"
}

# Usage: _platform__edit_file_inplace EXPRESSION FILE
# Replaces the content of FILE with the output of `sed EXPRESSION FILE`, run
# in the C locale. The new content goes to a temporary file in the directory
# of FILE, which then replaces FILE with a rename. A failure leaves FILE
# unchanged. FILE keeps its permission bits. Returns 1 on failure.
_platform__edit_file_inplace() {
  local expression="$1" file="$2"
  local temp_file
  temp_file="$(mktemp "${file}.XXXXXX")" || return 1
  if cp -p "$file" "$temp_file" \
    && _platform__sed_bytewise "$expression" "$file" > "$temp_file" \
    && mv -f "$temp_file" "$file"; then
    return 0
  fi
  rm -f "$temp_file"
  return 1
}

# Usage: _platform__sort_lines [SORT_OPTIONS...] [FILE...]
# Runs `sort` with the given arguments, comparing bytes rather than the
# collation order of the current locale.
_platform__sort_lines() {
  __platform__run_bytewise sort "$@"
}

# Usage: _platform__convert_lowercase < TEXT
# Copies stdin to stdout with ASCII letters A-Z lowercased. Other bytes pass
# through unchanged.
_platform__convert_lowercase() {
  __platform__run_bytewise tr '[:upper:]' '[:lower:]'
}

# Usage: _platform__convert_uppercase < TEXT
# Copies stdin to stdout with ASCII letters a-z uppercased. Other bytes pass
# through unchanged.
_platform__convert_uppercase() {
  __platform__run_bytewise tr '[:lower:]' '[:upper:]'
}

# Usage: __platform__test_regex STRING PATTERN
__platform__test_regex() {
  [[ "$1" =~ $2 ]]
}

# Usage: _platform__match_regex STRING PATTERN
# Returns 0 if STRING matches the extended regular expression PATTERN, as
# `[[ STRING =~ PATTERN ]]` does, and sets BASH_REMATCH the same way. The match
# runs in the C locale, so a range such as [a-z] matches ASCII bytes only.
_platform__match_regex() {
  __platform__run_bytewise __platform__test_regex "$1" "$2"
}

# Usage: __platform__print_length STRING
__platform__print_length() {
  printf '%s' "${#1}"
}

# Usage: _platform__count_bytes STRING
# Prints the length of STRING in bytes. A multibyte character counts once per
# byte.
_platform__count_bytes() {
  __platform__run_bytewise __platform__print_length "$1"
}

# Usage: _platform__sed_bytewise [SED_ARGS...]
# Runs `sed` with the given arguments in the C locale.
_platform__sed_bytewise() {
  __platform__run_bytewise sed "$@"
}

# Usage: _platform__awk_bytewise [AWK_ARGS...]
# Runs `awk` with the given arguments in the C locale, so length() and substr()
# count bytes.
_platform__awk_bytewise() {
  __platform__run_bytewise awk "$@"
}
