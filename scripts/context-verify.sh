# The opt-in verify.sh --contexts check runs real zsh startup, never a CLI that uses these accounts.
verify_contexts() {
  [ $# -ge 2 ] && [ $# -le 3 ] || die 2 "usage: verify.sh --contexts <company-path> <personal-path> [<codex-home>]"
  local company_path=$1 personal_path=$2 snapshots=${3:-${CODEX_HOME:-$HOME/.codex}}/shell_snapshots
  local company_ctx personal_ctx idx other entry name value names f failed=0
  local company_names=() company_dirs=() personal_dirs=' ' shell_names=()
  command -v zsh >/dev/null 2>&1 || die 2 "zsh is required to verify contexts"
  context_config
  company_ctx=$("$SCRIPTS/route.sh" context "$company_path") || return $?
  personal_ctx=$("$SCRIPTS/route.sh" context "$personal_path") || return $?
  idx=$(context_index "$company_ctx") && other=$(context_index "$personal_ctx") || return 2
  [ "${CONTEXT_KINDS[idx]}" = company ] && [ "${CONTEXT_KINDS[other]}" = personal ] ||
    die 2 "verify.sh --contexts needs a company path and a personal path"

  while IFS= read -r entry; do personal_dirs="$personal_dirs${entry%%=*} "; done <<< "${CONTEXT_DIRS[other]}"
  for idx in "${!CONTEXT_NAMES[@]}"; do
    [ "${CONTEXT_KINDS[idx]}" = company ] || continue
    names=$(context_env_names "${CONTEXT_FILES[idx]}") || return $?
    for name in $names; do
      context_variable "$name" || die 2 "reserved context variable: $name"
      company_names+=("$name") shell_names+=("$name")
    done
    while IFS= read -r entry; do
      [ -n "$entry" ] || continue
      company_dirs+=("$entry")
      name=${entry%%=*}
      case "$personal_dirs" in
        *" $name "*) shell_names+=("$entry") ;;
        *) shell_names+=("$name") ;;
      esac
    done <<< "${CONTEXT_DIRS[idx]}"
  done

  verify_startup "company path" "$company_path" - ${shell_names[@]+"${shell_names[@]}"} || failed=1
  verify_startup "personal path" "$personal_path" "$personal_ctx" ${shell_names[@]+"${shell_names[@]}"} || failed=1

  for f in "$snapshots"/* "$snapshots"/.[!.]* "$snapshots"/..?*; do
    [ -f "$f" ] || continue
    [ -r "$f" ] || { echo 'mismatch: unreadable Codex shell snapshot'; failed=1; continue; }
    for name in ${company_names[@]+"${company_names[@]}"}; do
      grep -Eq "(^|[^A-Za-z0-9_])${name}([^A-Za-z0-9_]|$)" "$f" || continue
      printf 'mismatch: Codex shell snapshot names %s\n' "$name"
      failed=1
    done
    for entry in ${company_dirs[@]+"${company_dirs[@]}"}; do
      name=${entry%%=*}; value=${entry#*=}
      grep -Eq "(^|[^A-Za-z0-9_])${name}([^A-Za-z0-9_]|$)" "$f" || continue
      case "$personal_dirs" in
        *" $name "*) grep -Fq -- "$value" "$f" || continue ;;
      esac
      printf 'mismatch: Codex shell snapshot names %s\n' "$name"
      failed=1
    done
  done
  [ "$failed" -ne 0 ] || echo 'context shell and snapshot checks passed'
  return "$failed"
}

verify_startup() {
  local label=$1 directory=$2 expected=$3 out arg name found=0; shift 3
  out=$(cd -P -- "$directory" && run_limited 10 env -u COORD_EMPTY_CONFIG_DIR COORD_ACCOUNT_KIND=personal zsh -c '
    expected=$1; shift
    [[ ${_coord_context_active-} == "$expected" ]] || exit 2
    for entry in "$@"; do
      name=${entry%%=*}
      [[ -v $name ]] || continue
      actual=${(P)name}
      company_dir=${entry#*=}
      if [[ $expected == - || $entry != *=* || -n $actual && ${actual:A} == "${company_dir:A}" ]]; then
        print -r -- "coord-context-present:$name"
      fi
    done
    exit 0
  ' verify-context "$expected" "$@") || {
    printf 'mismatch: personal shell did not activate the expected context in the %s\n' "$label"
    return 1
  }
  # Shell startup files can print arbitrary text. Only emit validated variable names.
  for arg in "$@"; do
    name=${arg%%=*}
    if [[ $'\n'$out$'\n' == *$'\n'"coord-context-present:$name"$'\n'* ]]; then
      printf 'mismatch: personal shell in the %s carries %s\n' "$label" "$name"
      found=1
    fi
  done
  return "$found"
}
