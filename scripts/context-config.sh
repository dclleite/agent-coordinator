# Sourced after lib.sh. Context tables contain paths and names only.
CONTEXTS=$DATA/config/contexts.tsv
# One env-file line: export NAME=value, the value plain, quoted, or $NAME/${NAME} only. Lines holding a backslash,
# a backtick or a CR are refused before this. The hook decodes the value as data; it never evaluates the line.
_v='[$][A-Za-z_][A-Za-z_0-9]*|[$][{][A-Za-z_][A-Za-z_0-9]*[}]'
CONTEXT_ENV_LINE="^[[:blank:]]*export[[:blank:]]+([A-Z_][A-Z_0-9]*)=('[^']*'|\"([^\"\$]|$_v)*\"|[A-Za-z0-9_./:@%+,=-]|$_v)*[[:blank:]]*\$"
unset _v
# Names zsh sets, reads or types itself (zshparam), as glob patterns: an assignment there is evaluated or lost.
# REPLY, MATCH, MBEGIN and MEND are locals of the hook.
CONTEXT_RESERVED='ARGC ARGV0 BASH_ENV BAUD CDPATH COLUMNS CORRECT_IGNORE* CPUTYPE DIRSTACKSIZE EGID ENV EPOCH* ERRNO
  EUID FCEDIT FIGNORE FPATH FUNCNEST GID HISTCHARS HISTCMD HISTFILE HISTORY_IGNORE HISTSIZE HOME HOST IFS
  KEYBOARD_HACK KEYTIMEOUT LANG LC_* LINENO LINES LISTMAX LOGCHECK LOGNAME MACHTYPE MAIL MAILCHECK MAILPATH MANPATH
  MODULE_PATH NULLCMD OLDPWD OPTARG OPTIND OSTYPE PATH POSTEDIT PPID PROMPT* PS[1-4] PSVAR PWD RANDOM READNULLCMD
  REPORTMEMORY REPORTTIME RPROMPT* RPS[12] SAVEHIST SECONDS SHLVL SIGNALS SPROMPT SRANDOM STTY TERM TERMINFO*
  TIMEFMT TMOUT TMPPREFIX TMPSUFFIX TRY_BLOCK_* TTY TTYIDLE UID USERNAME VENDOR WATCH WATCHFMT WORDCHARS ZBEEP
  ZDOTDIR ZLE_* ZSH_* _ REPLY MATCH MBEGIN MEND COORD_ACCOUNT_KIND COORD_EMPTY_CONFIG_DIR'

context_path() {
  case "$1" in
    /*) printf '%s\n' "$1" ;;
    '~/'*) printf '%s/%s\n' "${HOME:?HOME is unset}" "${1#\~/}" ;;
    *) return 1 ;;
  esac
}

context_config() {
  local line n=0 field path name scope seen_names=' ' seen_scopes=' ' rest i
  local cols scopes
  CONTEXT_NAMES=() CONTEXT_KINDS=() CONTEXT_FILES=() CONTEXT_DIRS=() CONTEXT_SCOPES=()
  [ -r "$CONTEXTS" ] || die 2 "copy config/contexts.example.tsv to $CONTEXTS and map your scopes"
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    case "$line" in ''|'#'*) continue ;; esac
    context_error="$CONTEXTS line $n"
    case "$line" in *$'\r'*|*$'\t\t'*|$'\t'*|*$'\t') die 2 "$context_error: invalid tab-separated row" ;; esac
    IFS=$'\t' read -r -a cols <<< "$line"
    [ "${#cols[@]}" -ge 4 ] || die 2 "$context_error: expected context, kind, env file and scopes"
    [[ "${cols[0]}" =~ ^[a-zA-Z0-9_-]+$ && "${cols[0]}" != - && "$seen_names" != *" ${cols[0]} "* ]] ||
      die 2 "$context_error: invalid or duplicate context name"
    seen_names="$seen_names${cols[0]} "
    case "${cols[1]}" in company|personal|local) ;; *) die 2 "$context_error: invalid account kind" ;; esac
    path=${cols[2]}
    if [ "$path" != - ]; then path=$(context_path "$path") || die 2 "$context_error: env file must be an absolute path or begin with ~/"; fi
    CONTEXT_NAMES+=("${cols[0]}") CONTEXT_KINDS+=("${cols[1]}") CONTEXT_FILES+=("$path")

    [[ "${cols[3]}" =~ ^[a-zA-Z0-9_-]+(,[a-zA-Z0-9_-]+)*$ ]] || die 2 "$context_error: expected comma-separated scopes"
    IFS=, read -r -a scopes <<< "${cols[3]}"
    for scope in "${scopes[@]}"; do
      [[ "$seen_scopes" != *" $scope "* ]] || die 2 "$context_error: scope $scope already has a context"
      CONTEXT_SCOPES+=("$scope"$'\t'"${cols[0]}")
      seen_scopes="$seen_scopes$scope "
    done

    rest=; local seen_dirs=' '
    for ((i=4; i<${#cols[@]}; i++)); do
      field=${cols[i]}
      name=${field%%=*}
      [[ "$field" == *=* && "$seen_dirs" != *" $name "* ]] && context_variable "$name" ||
        die 2 "$context_error: expected a unique NAME=path for each config directory"
      path=$(context_path "${field#*=}") || die 2 "$context_error: config directory must be an absolute path or begin with ~/"
      rest=${rest:+$rest$'\n'}"$name=$path"
      seen_dirs="$seen_dirs$name "
    done
    CONTEXT_DIRS+=("$rest")
  done < "$CONTEXTS"
  [ "${#CONTEXT_NAMES[@]}" -gt 0 ] || die 2 "$CONTEXTS: no contexts configured"
}

context_variable() {
  local pattern reserved
  [[ "$1" =~ ^[A-Z_][A-Z_0-9]*$ ]] || return 1
  read -r -d '' -a reserved <<< "$CONTEXT_RESERVED"
  for pattern in "${reserved[@]}"; do
    # shellcheck disable=SC2053
    [[ $1 != $pattern ]] || return 1
  done
}

# company-roots.txt: folders whose plain contents use the company context. Not worktree-roots.txt, which only
# says where cleanup may remove worktrees.
company_context_roots() {
  local file=$DATA/config/company-roots.txt line path company= i
  [ -e "$file" ] || return 0
  [ -r "$file" ] || die 2 "cannot read $file"
  while IFS= read -r line || [ -n "$line" ]; do
    line=${line%$'\r'}
    case "$line" in ''|'#'*) continue ;; esac
    if [ -z "$company" ]; then
      for i in "${!CONTEXT_NAMES[@]}"; do
        [ "${CONTEXT_KINDS[i]}" = company ] || continue
        [ -z "$company" ] || die 2 "$file: listed roots need one company context"
        company=${CONTEXT_NAMES[i]}
      done
      [ -n "$company" ] || die 2 "$file: listed roots need one company context"
    fi
    path=$(context_path "$line") || die 2 "$file: expected an absolute path or one beginning with ~/"
    # Worktree homes may precede the first worktree created there.
    path=$(resolve "$path") || die 2 "$file: cannot resolve a worktree root"
    printf '%s\t%s\n' "$path" "$company"
  done < "$file"
}

context_for_scope() {
  local row
  for row in "${CONTEXT_SCOPES[@]}"; do
    if [ "${row%%$'\t'*}" = "$1" ]; then printf '%s\n' "${row#*$'\t'}"; return; fi
  done
}

context_index() {
  local i
  for i in "${!CONTEXT_NAMES[@]}"; do
    if [ "${CONTEXT_NAMES[$i]}" = "$1" ]; then printf '%s\n' "$i"; return; fi
  done
  return 1
}

# Only the generator and verifier read env files, extracting identifiers without printing assignments.
context_env_names() {
  [ "$1" != - ] || return 0
  [ -f "$1" ] && [ -r "$1" ] || die 2 "cannot read a context env file; use - for a context without one"
  RE=$CONTEXT_ENV_LINE LC_ALL=C awk '
    /^[[:blank:]]*(#|$)/ { next }
    $0 ~ ENVIRON["RE"] && !/[\r\\`]/ {
      sub(/^[[:blank:]]*export[[:blank:]]+/, ""); sub(/=.*/, ""); print; next
    }
    { print "context env file line " NR ": expected one export NAME=value, with no command, second name or CR" > "/dev/stderr"; bad=1 }
    END { exit bad }
  ' "$1"
}
