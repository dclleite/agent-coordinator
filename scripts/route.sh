#!/bin/bash
# route.sh provider|scope|context <path> | check <provider> <path> | check-task <provider> <task-dir>
#          | pick|candidates <task-dir> [<repo>] | t3-workers <task-dir> <repo> delegated|top-level
#          | accepts <scope> | worktree-home
set -u
. "$(dirname "$0")/lib.sh"
ROUTING=$DATA/config/routing.tsv
PROVIDERS=$DATA/config/providers.tsv
CATALOG=$DATA/config/runtime.tsv
SCOPES=$DATA/config/scopes.tsv
BOUNDARY_CONFIG=$DATA/config/boundary.conf
[ -f "$ROUTING" ] || die 2 "no routing table: copy config/routing.example.tsv to $ROUTING and set your paths"

BOUNDARY=strict
if [ -f "$BOUNDARY_CONFIG" ]; then
  setting=$(awk '!/^[[:space:]]*#/ && /ACCOUNT_BOUNDARY/' "$BOUNDARY_CONFIG") || die 2 "cannot read $BOUNDARY_CONFIG"
  case "$setting" in
    ''|ACCOUNT_BOUNDARY=strict) ;;
    ACCOUNT_BOUNDARY=light) BOUNDARY=light ;;
    *) die 2 "$BOUNDARY_CONFIG: set ACCOUNT_BOUNDARY once, to strict or light" ;;
  esac
fi

# Physical form of a path that may not exist yet: resolve the nearest existing parent.
resolve() {
  local p=${1%/} rest=""
  [ -n "$p" ] || p=/
  while [ ! -d "$p" ]; do
    rest="/$(basename "$p")$rest"; p=$(dirname "$p")
  done
  case "$rest/" in */../*|*/./*) return 1 ;; esac
  p=$(physical "$p")
  # Walked up to the root, which physical prints as "/": joined as is, the path would start with "//".
  [ -z "$rest" ] || p=${p%/}
  echo "$p$rest"
}

# The routing rows, each path in the physical form an input path gets. A row that cannot be trusted
# stops every call: falling through to the "*" default would route a company folder as personal.
load_routes() {
  local line n=0 tabs p real
  ROUTES=""
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    case "$line" in ''|'#'*) continue ;; esac
    [[ "$line" != *$'\r' ]] || die 2 "$ROUTING line $n: ends with CR (Windows line ends): save with LF"
    tabs=${line//[!$'\t']/}
    split_row "$line"
    if [ "${#tabs}" -ne 2 ] || [ -z "$F1" ] || [ -z "$F2" ] || [ -z "$F3" ] || [[ "$line" == *$'\r'* ]]; then
      die 2 "$ROUTING line $n: not three tab-separated fields (path, provider, scope)"
    fi
    if [ "$F1" != "*" ]; then
      p=$F1
      case "$p" in "~") p=${HOME:-} ;; "~/"*) p=${HOME:-}/${p#"~/"} ;; esac
      case "$p" in /*) real=$(physical "$p") ;; *) real="" ;; esac
      [ -n "$real" ] || die 2 "$ROUTING line $n: the folder '$F1' does not exist"
      F1=$real
    fi
    ROUTES=$ROUTES$F1$'\t'$F2$'\t'$F3$'\n'
  done < "$ROUTING"
}
load_routes
routes() { printf '%s' "$ROUTES"; }

# Prints "provider<TAB>scope" for the longest matching prefix.
lookup() {
  # Compared in lower case: the volume is case-insensitive, so /x/Company is /x/company.
  routes | P=$1 awk -F'\t' 'BEGIN { p=tolower(ENVIRON["P"]) }
    $1=="*" { dp=$2; ds=$3; next }
    { pre=tolower($1) }
    p==pre || index(p, pre"/")==1 || pre=="/" { if (length($1) > best) { best=length($1); bp=$2; bs=$3 } }
    END { if (best) print bp"\t"bs; else print dp"\t"ds }'
}

# Comma list of the kinds a scope accepts; empty accepts nothing.
accepts_of() {
  local row="" routed
  [ -f "$SCOPES" ] && row=$(S=$1 awk -F'\t' '$1==ENVIRON["S"] { print "=" $2; exit }' "$SCOPES")
  if [ -n "$row" ]; then printf '%s\n' "${row#=}" | tr -d ' '; return; fi
  # No row: only the kind of the provider routed to the scope, and only when that kind is stated,
  # so an unconfigured company scope never inherits the personal default.
  routed=$(routes | S=$1 awk -F'\t' '$3==ENVIRON["S"] { print $2; exit }')
  [ -n "$routed" ] || return 0
  stated_kind "$routed"
}

has_kind() { case ",$2," in *",$1,"*) return 0 ;; esac; return 1; }

intersect() {
  local k out=""
  for k in company personal local; do
    if has_kind "$k" "$1" && has_kind "$k" "$2"; then out=${out:+$out,}$k; fi
  done
  echo "$out"
}

# The coordinator's folder: the main checkout of ROOT and of LOCAL_DATA, and every worktree of it that lies under
# that checkout or holds a .private, so a script run from a worktree still guards the rest.
# A worktree elsewhere with no .private holds only tracked, public files: the routing table decides there.
folder_bases() {
  local d common main wt free=0
  printf '%s\n' "$LOCAL_DATA"
  if command -v git >/dev/null 2>&1; then
    for d in "$ROOT" "$LOCAL_DATA"; do
      common=$(cd "$d" 2>/dev/null && common=$(git rev-parse --git-common-dir 2>/dev/null) && cd "$common" && pwd -P) || continue
      [ "$(basename "$common")" = .git ] || continue
      main=$(dirname "$common")
      echo "$main"
      while IFS= read -r wt; do
        if outside_worktree "$main" "$wt"; then
          [ "$(lower "$(physical "$wt")")" != "$(lower "$(physical "$ROOT")")" ] || free=1
          continue
        fi
        echo "$wt"
      done < <(git -C "$main" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p')
    done
  fi
  [ "$free" = 1 ] || echo "$ROOT"
}

lower() { printf '%s' "$1" | tr 'A-Z' 'a-z'; }

# outside_worktree <main-checkout> <worktree>: a worktree outside the main checkout and every data root, with no .private.
outside_worktree() {
  local w m r d
  w=$(lower "$(physical "$2")"); m=$(lower "$(physical "$1")")
  [ -n "$w" ] && [ -n "$m" ] && [ "$w" != "$m" ] || return 1
  case "$w/" in "$m"/*) return 1 ;; esac
  for r in "${DATA_ROOTS[@]}"; do
    d=$(lower "$(physical "$r")")
    [ -z "$d" ] || case "$w/" in "$d"/*) return 1 ;; esac
  done
  [ ! -e "$2/.private" ] && [ ! -L "$2/.private" ]
}

# under <path> <base>...: the path (lower-case physical form) lies in one of the bases.
under() {
  local low=$1 base; shift
  for base in "$@"; do
    [ -n "$base" ] || continue
    base=$(resolve "$base") || continue
    base=$(lower "${base%/}")
    case "$low/" in "$base"/*) return 0 ;; esac
  done
  return 1
}

in_folder() { local b=(); while IFS= read -r l; do b+=("$l"); done < <(folder_bases); under "$(lower "$1")" "${b[@]}"; }
inside() { in_folder "$1" || under "$(lower "$1")" "${DATA_ROOTS[@]}"; }

# Scopes that hold at least one task folder in data root <root>.
busy_scopes() {
  local d
  for d in "$1"/tasks/*/; do
    [ -d "$d" ] || continue
    set -- "$d"*/task.md
    [ -e "$1" ] && basename "$d"
  done
  return 0
}

# The data roots whose records an agent at <path> has within reach: the one it is in, and every root
# that lies in the coordinator's folder when the path does too. A data root elsewhere does not reach the folder.
roots_reaching() {
  local r here=no
  in_folder "$1" && here=yes
  for r in "${DATA_ROOTS[@]}"; do
    if under "$(lower "$1")" "$r" || { [ "$here" = yes ] && in_folder "$(resolve "$r")"; }; then echo "$r"; fi
  done
}

# narrow_below <path> <accepted>: the accepted kinds, narrowed by the scopes with records in each data root that lies
# under <path>; an agent at an ancestor of a data root (a home folder, a repository holding it) can read it.
narrow_below() {
  local low r d s acc=$2
  low=$(lower "${1%/}")
  for r in "${DATA_ROOTS[@]}"; do
    d=$(resolve "$r") || continue
    case "$(lower "$d")/" in "$low"/*) for s in $(busy_scopes "$r"); do acc=$(intersect "$acc" "$(accepts_of "$s")"); done ;; esac
  done
  echo "$acc"
}

refuse_kind() { # <provider> <accepted> <where>
  local kind; kind=$(kind_of "$1")
  has_kind "$kind" "$2" || die 1 "refused: $1 ($kind account) must not run for $3 (accepts: ${2:-nothing})"
}

# Non-company accounts must also pass the scopes of routed paths and task records below their path,
# and, anywhere in a data root outside a scope's task folders (messages, config), every scope it holds tasks of.
check_contained_scopes() {
  local provider=$1 path=$2 low base scope root records rootp rel
  [ "$(kind_of "$provider")" != company ] || return 0
  low=$(lower "${path%/}")
  while IFS=$'\t' read -r base _ scope; do
    [ "$base" != '*' ] || continue
    case "$(lower "${base%/}")/" in
      "$low"/*) refuse_kind "$provider" "$(accepts_of "$scope")" "$path, which contains a routed $scope folder" ;;
    esac
  done <<< "${ROUTES%$'\n'}"
  for root in "${DATA_ROOTS[@]}"; do
    rootp=$(lower "$(resolve "$root")"); rel=-
    case "$low/" in "$rootp"/*) rel=${low#"$rootp"} ;; esac
    while IFS= read -r scope; do
      records=$(physical "$root/tasks/$scope")
      if under "$rootp" "$path" ||
        under "$(lower "$records")" "$path" || under "$low" "$records"; then
        refuse_kind "$provider" "$(accepts_of "$scope")" "$path, which reaches records of the $scope scope"
      fi
      case "$rel" in -|/tasks/?*) ;; *)
        refuse_kind "$provider" "$(accepts_of "$scope")" "$path, inside a data root holding $scope records" ;;
      esac
    done < <(busy_scopes "$root")
  done
}

# Print the main checkout of a linked worktree, wherever the worktree was placed.
worktree_origin() {
  local dir=$1 git_dirs main
  while [ ! -d "$dir" ]; do dir=$(dirname "$dir"); done
  if ! git_dirs=$(git -C "$dir" rev-parse --git-dir --git-common-dir 2>/dev/null); then
    # A missing Git command or stale worktree metadata cannot make the source eligible.
    while :; do
      [ ! -d "${dir%/}/.git" ] || break
      if [ -e "${dir%/}/.git" ] || [ -L "${dir%/}/.git" ]; then
        die 1 "refused: cannot verify the Git checkout for '$1'"
      fi
      [ "$dir" != / ] || break
      dir=$(dirname "$dir")
    done
    return 0
  fi
  [ "${git_dirs%%$'\n'*}" != "${git_dirs#*$'\n'}" ] || return 0
  main=$(git -C "$dir" worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')
  [ -n "$main" ] && main=$(resolve "$main") || die 1 "refused: cannot resolve the main checkout for '$1'"
  printf '%s\n' "$main"
}

check_worktree_origin() {
  local main row scope
  main=$(worktree_origin "$2") || exit $?
  [ -n "$main" ] || return 0
  row=$(lookup "$main"); scope=${row##*	}
  refuse_kind "$1" "$(accepts_of "$scope")" "$main ($scope scope), the main checkout of $2"
}

# explicit_route <path>: true when a rule other than "*" covers the path.
explicit_route() {
  routes | P=$1 awk -F'\t' 'BEGIN { p=tolower(ENVIRON["P"]) } $1=="*" { next } { pre=tolower($1) }
    p==pre || index(p, pre"/")==1 || pre=="/" { found=1 } END { exit !found }'
}

context_of_path() {
  local row context idx main origin roots base company
  row=$(lookup "$1"); context=$(context_for_scope "${row##*$'\t'}")
  if explicit_route "$1" && idx=$(context_index "$context") && [ "${CONTEXT_KINDS[idx]}" = company ]; then
    printf '%s\n' "$context"; return
  fi
  # A linked worktree follows its main checkout, even one with no context, before any root it was placed under.
  main=$(worktree_origin "$1") || exit $?
  if [ -n "$main" ]; then
    row=$(lookup "$main"); origin=$(context_for_scope "${row##*$'\t'}")
    [ -n "$origin" ] || die 1 "no context for the routed scope of '$main', the main checkout of '$1'"
    printf '%s\n' "$origin"; return
  fi
  roots=$(company_context_roots) || exit $?
  while IFS=$'\t' read -r base company; do
    if under "$(lower "$1")" "$base"; then printf '%s\n' "$company"; return; fi
  done <<< "$roots"
  [ -n "$context" ] || die 1 "no context for the routed scope of '$1'"
  printf '%s\n' "$context"
}

# Prefixes for the hook, in route lookup order, followed by the configured company roots.
context_routes() {
  local rows roots base scope ctx
  roots=$(company_context_roots) || exit $?
  rows=$(routes | LC_ALL=C awk -F'\t' '$1=="*" { fallback=$3; next }
    { print length($1) "\t" NR "\t" $1 "\t" $3 } END { if (fallback!="") print "0\t0\t*\t" fallback }' |
    LC_ALL=C sort -t $'\t' -k1,1nr -k2,2n | cut -f3-)
  while IFS=$'\t' read -r base scope; do
    [ -n "$base" ] || continue
    ctx=$(context_for_scope "$scope")
    printf 'route\t%s\t%s\n' "$base" "${ctx:--}"
  done <<< "$rows"
  while IFS=$'\t' read -r base ctx; do
    [ -z "$base" ] || printf 'root\t%s\t%s\n' "$base" "$ctx"
  done <<< "$roots"
  return 0
}

check_context_scopes() {
  local scope ctx idx
  while IFS= read -r scope; do
    [ "$(accepts_of "$scope")" = company ] || continue
    ctx=$(context_for_scope "$scope")
    if ! idx=$(context_index "$ctx") || [ "${CONTEXT_KINDS[idx]}" != company ]; then
      die 2 "$CONTEXTS: scope $scope requires a company context"
    fi
  done < <(routes | cut -f3 | sort -u)
}

check_path() {
  local real row scope acc s r n
  real=$(resolve "$2") || die 1 "refused: cannot resolve '$2'"
  row=$(lookup "$real"); scope=${row##*	}
  acc=$(accepts_of "$scope")
  if [ "$BOUNDARY" = light ]; then
    refuse_kind "$1" "$acc" "$real ($scope scope)"
  elif inside "$real"; then
    while IFS= read -r r; do
      for s in $(busy_scopes "$r"); do acc=$(intersect "$acc" "$(accepts_of "$s")"); done
    done < <(roots_reaching "$real")
    refuse_kind "$1" "$acc" "the coordinator's folder $real while records of its scopes exist"
  else
    n=$(narrow_below "$real" "$acc")
    if [ "$n" = "$acc" ]; then refuse_kind "$1" "$acc" "$real ($scope scope)"
    else refuse_kind "$1" "$n" "$real ($scope scope), which holds a data root with records of other scopes"; fi
  fi
  check_contained_scopes "$1" "$real"
  check_worktree_origin "$1" "$real"
}

task_scope() {
  local s
  task_dir "$1"
  s=$(field "$1/task.md" scope)
  [ -n "$s" ] || die 2 "task.md has no scope: $1"
  echo "$s"
}

task_repo() {
  local p=$1 real
  case "$p" in
    "~"|"~/"*)
      [ -n "${HOME:-}" ] || die 1 "refused: cannot resolve '~', a repository of the task"
      p=$HOME${p#\~} ;;
  esac
  real=$(physical "$p")
  [ -n "$real" ] || die 1 "refused: '$1' is not an existing repository folder"
  printf '%s\n' "$real"
}

# The paths named in the task's repositories: field, a comma-separated list; words that are not paths are names.
task_repos() {
  local list piece w words
  list=$(field "$1/task.md" repositories)
  while IFS= read -r piece; do
    piece=$(printf '%s' "$piece" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
    case "$piece" in /*|"~"|"~/"*) task_repo "$piece"; continue ;; esac
    read -r -a words <<< "$piece"
    for w in ${words[@]+"${words[@]}"}; do
      w=$(printf '%s' "$w" | sed "s/^[(<\[\"']*//; s/[]):;,.>\"']*\$//")
      case "$w" in /*|"~"|"~/"*) task_repo "$w" ;; esac
    done
  done < <(printf '%s\n' "$list" | tr ',' '\n')
}

check_task() {
  local s repos real row sc acc
  s=$(task_scope "$2") || exit $?
  refuse_kind "$1" "$(accepts_of "$s")" "a $s task"
  repos=$(task_repos "$2") || exit $?
  while IFS= read -r real; do
    [ -n "$real" ] || continue
    row=$(lookup "$real"); sc=${row##*	}
    acc=$(accepts_of "$sc")
    # The coordinator's folder is judged where the agent runs (check_path), so an outside worktree of it stays open.
    if [ "$BOUNDARY" = strict ] && ! in_folder "$real"; then acc=$(narrow_below "$real" "$acc"); fi
    refuse_kind "$1" "$acc" "$real ($sc scope), a repository of the task"
    check_contained_scopes "$1" "$real"
    check_worktree_origin "$1" "$real"
  done <<< "$repos"
}

passes() { (check_path "$1" "$2") 2>/dev/null && (check_task "$1" "$3") 2>/dev/null; }

# The default provider among the candidates: the repository's routed one, else the scope's, else the first that passes.
pick() {
  local dir=$1 repo=${2:-} at=${2:-$ROOT} s p real
  s=$(task_scope "$dir") || exit $?
  if [ -n "$repo" ] && real=$(resolve "$repo"); then
    p=$(lookup "$real"); p=${p%%	*}
    if [ -n "$p" ] && passes "$p" "$repo" "$dir"; then echo "$p"; return; fi
  fi
  p=$(routes | S=$s MODE=$BOUNDARY awk -F'\t' '$3==ENVIRON["S"] {
    if (first=="") first=$2
    if (ENVIRON["MODE"]=="light" && $1=="*") first=$2
  } END { print first }')
  if [ -n "$p" ] && passes "$p" "$at" "$dir"; then echo "$p"; return; fi
  if [ -f "$PROVIDERS" ]; then
    for p in $(awk -F'\t' '$1!="" && $1!~/^#/ { print $1 }' "$PROVIDERS"); do
      if passes "$p" "$at" "$dir"; then echo "$p"; return; fi
    done
  fi
  die 1 "no provider may run a $s task from $at: set account kinds in $PROVIDERS and $SCOPES"
}

# usable <provider>: something can start it (a runtime instance the catalog does not mark disabled, or a launch
# template) and model.sh has a default model for it.
usable() {
  local inst tpl
  inst=$(P=$1 awk -F'\t' '$1==ENVIRON["P"] { print $3; exit }' "$PROVIDERS")
  tpl=$(P=$1 awk -F'\t' '$1==ENVIRON["P"] { print $6; exit }' "$PROVIDERS")
  if [ -n "$inst" ] && [ "$inst" != - ] && [ -f "$CATALOG" ] &&
    I=$inst awk -F'\t' '$1==ENVIRON["I"] && $3=="disabled" { f=1 } END { exit !f }' "$CATALOG"; then return 1; fi
  { [ -n "$inst" ] && [ "$inst" != - ]; } || { [ -n "$tpl" ] && [ "$tpl" != - ]; } || return 1
  "$SCRIPTS/model.sh" "$1" default >/dev/null 2>&1
}

# Every provider that may run this task's agent at <repo> (the coordinator's folder when none), pick's first.
candidates() {
  local dir=$1 at=${2:-$ROOT} first="" p
  task_scope "$dir" >/dev/null || exit $?
  [ -f "$PROVIDERS" ] || die 1 "no providers table: $PROVIDERS"
  first=$(pick "$dir" ${2:+"$2"} 2>/dev/null) || first=""
  {
    [ -z "$first" ] || echo "$first"
    awk -F'\t' '$1!="" && $1!~/^#/ { print $1 }' "$PROVIDERS"
  } | awk '!seen[$0]++' | while IFS= read -r p; do
    if passes "$p" "$at" "$dir" && usable "$p"; then echo "$p"; fi
  done
}

# T3 workers need an instance, even if a terminal launch template exists. Top-level
# brief delivery has been exercised with Claude. Codex needs native delegation.
t3_workers() {
  local list catalog=/dev/null
  list=$(candidates "$1" "$2") || return $?
  [ ! -f "$CATALOG" ] || catalog=$CATALOG
  printf '%s\n' "$list" | awk -F '\t' -v mode="$3" '
    FILENAME==ARGV[1] { instance[$1]=$3; driver[$1]=$7; next }
    FILENAME==ARGV[2] { catalog[$1]=$2; next }
    instance[$1]!="" && instance[$1]!="-" {
      if (mode=="delegated") { print $1; next }
      if ($1=="codex" || instance[$1]=="codex" || driver[$1]=="codex" || catalog[instance[$1]]=="codex") next
      if (catalog[instance[$1]] ~ /^(claude|claudeAgent)$/ ||
          (catalog[instance[$1]]=="" && (driver[$1]=="claude" || instance[$1]=="claudeAgent"))) print $1
    }' "$PROVIDERS" "$catalog" -
}

# The folder where worktrees of the coordinator's own repository go, from worktrees.conf; never the coordinator's folder.
worktree_home() {
  local f=$DATA/config/worktrees.conf v real
  [ -f "$f" ] && v=$(awk -F= '$1=="COORD_WORKTREES" { v = substr($0, index($0, "=") + 1) } END { print v }' "$f") || v=""
  [ -n "$v" ] || die 2 "no COORD_WORKTREES in $f: copy config/worktrees.example.conf there and set the folder"
  case "$v" in "~") v=${HOME:-} ;; "~/"*) v=${HOME:-}/${v#"~/"} ;; /*) ;; *) die 2 "$f: COORD_WORKTREES must be an absolute path" ;; esac
  real=$(resolve "$v") || die 2 "$f: cannot resolve '$v'"
  ! inside "$real" || die 1 "refused: $real is inside the coordinator's folder; a worktree there is guarded as the coordinator's"
  echo "$real"
}

cmd=${1:-}
usage="usage: route.sh provider|scope|context <path> | check <provider> <path> | check-task <provider> <task-dir> | pick|candidates <task-dir> [<repo>] | t3-workers <task-dir> <repo> delegated|top-level | accepts <scope> | worktree-home"
case "$cmd" in
  context|context-routes)
    . "$SCRIPTS/context-config.sh"
    context_config
    check_context_scopes
    if [ "$cmd" = context-routes ]; then
      [ $# -eq 1 ] || die 2 "usage: route.sh context-routes"
      context_routes
    else
      [ $# -eq 2 ] && [ -n "$2" ] || die 2 "usage: route.sh context <path>"
      real=$(resolve "$2") || die 1 "cannot resolve '$2'"
      context_of_path "$real"
    fi ;;
  provider|scope)
    [ $# -eq 2 ] && [ -n "$2" ] || die 2 "usage: route.sh $cmd <path>"
    real=$(resolve "$2") || die 1 "cannot resolve '$2': '..' through a folder that does not exist"
    row=$(lookup "$real")
    if [ "$cmd" = provider ]; then echo "${row%%	*}"; else echo "${row##*	}"; fi ;;
  check)
    [ $# -eq 3 ] && [ -n "$2" ] && [ -n "$3" ] || die 2 "usage: route.sh check <provider> <path>"
    check_path "$2" "$3" ;;
  check-task)
    [ $# -eq 3 ] && [ -n "$2" ] && [ -n "$3" ] || die 2 "usage: route.sh check-task <provider> <task-dir>"
    check_task "$2" "$3" ;;
  pick)
    [ $# -ge 2 ] && [ $# -le 3 ] && [ -n "$2" ] || die 2 "usage: route.sh pick <task-dir> [<repo>]"
    pick "$2" "${3:-}" ;;
  candidates)
    [ $# -ge 2 ] && [ $# -le 3 ] && [ -n "$2" ] || die 2 "usage: route.sh candidates <task-dir> [<repo>]"
    out=$(candidates "$2" "${3:-}") || exit $?
    [ -n "$out" ] || die 1 "no provider may run this $(task_scope "$2") task there: set account kinds in $PROVIDERS and $SCOPES"
    printf '%s\n' "$out" ;;
  t3-workers)
    [ $# -eq 4 ] && [ -n "$3" ] || die 2 "$usage"
    case "$4" in delegated|top-level) ;; *) die 2 "$usage" ;; esac
    out=$(t3_workers "$2" "$3" "$4") || exit $?
    [ -n "$out" ] || die 1 "blocked: no account-eligible T3 worker with supported $4 brief delivery for $3"
    printf '%s\n' "$out" ;;
  accepts)
    [ $# -eq 2 ] && [ -n "$2" ] || die 2 "usage: route.sh accepts <scope>"
    accepts_of "$2" ;;
  worktree-home)
    [ $# -eq 1 ] || die 2 "usage: route.sh worktree-home"
    worktree_home ;;
  *) die 2 "$usage" ;;
esac
