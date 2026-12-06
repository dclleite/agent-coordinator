# Inlined into the generated hook. All matching uses physical paths and component boundaries.
_coord_context_physical() {
  local real=${1:A}
  if [[ $real == /System/Volumes/Data/* && ${real#/System/Volumes/Data} -ef $real ]]; then
    real=${real#/System/Volumes/Data}
  fi
  REPLY=$real
}

_coord_context_route() {
  local directory=${(L)1} prefix i
  REPLY=-
  for ((i=1; i<=${#_coord_context_prefixes}; i++)); do
    prefix=${(L)_coord_context_prefixes[i]}
    if [[ $prefix == '*' || $directory/ == "${prefix%/}"/* ]]; then
      REPLY=${_coord_context_targets[i]}
      return
    fi
  done
}

# Only a linked checkout needs Git. Cache its main checkout for later moves within it.
_coord_context_origin() {
  local directory=$1 pointer metadata git_root
  REPLY=-
  while [[ $directory != / ]]; do
    [[ ! -d $directory/.git ]] || return 0
    if [[ -e $directory/.git || -L $directory/.git ]]; then
      IFS= read -r pointer < "$directory/.git" || return 1
      [[ $pointer == 'gitdir: '* ]] || return 1
      metadata=${pointer#gitdir: }
      [[ $metadata == /* ]] || metadata=$directory/$metadata
      [[ -d $metadata ]] || return 1
      [[ -f $metadata/commondir ]] || return 0
      if [[ -z ${_coord_context_origins[$metadata]-} ]]; then
        git_root=$(unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR; command git -C "$directory" worktree list --porcelain) || return 1
        git_root=${git_root%%$'\n'*}
        [[ $git_root == 'worktree '* ]] || return 1
        _coord_context_physical "${git_root#worktree }"
        _coord_context_origins[$metadata]=$REPLY
      fi
      _coord_context_route "${_coord_context_origins[$metadata]}"
      return
    fi
    directory=${directory:h}
  done
}

_coord_context_select() {
  local directory=$1 selected i prefix
  _coord_context_route "$directory"
  selected=$REPLY
  [[ ${_coord_context_kind[$selected]-} != company ]] || return 0
  _coord_context_origin "$directory" || { REPLY=-; return 0; }
  # A linked worktree follows its main checkout, before any root it was placed under.
  [[ $REPLY == - ]] || return 0
  REPLY=$selected
  for ((i=1; i<=${#_coord_context_roots}; i++)); do
    prefix=${(L)_coord_context_roots[i]}
    if [[ ${(L)directory}/ == "${prefix%/}"/* ]]; then
      REPLY=${_coord_context_root_targets[i]}
      return
    fi
  done
}

# Validate every line and its name against the generated list before evaluating the env file, then check that
# no other name became exported. An edited env file can never add a variable that an older hook cannot clear.
_coord_context_env() {
  local file=$1 names=$2 line contents= ignored='^[[:blank:]]*(#|$)' name
  local MATCH MBEGIN MEND match mbegin mend
  local -a before extra
  [[ -f $file && -r $file ]] || return 1
  while IFS= read -r line || [[ -n $line ]]; do
    [[ $line =~ $ignored ]] && continue
    [[ $line != *$'\r'* && $line != *'\'* && $line != *'`'* ]] || return 1
    [[ $line =~ $_coord_context_line && $'\n'$names$'\n' == *$'\n'"$match[1]"$'\n'* ]] || return 1
    contents+=$line$'\n'
  done < "$file"
  before=(${(k)parameters[(R)*export*]})
  eval "$contents"
  for name in ${(k)parameters[(R)*export*]}; do
    (( ${before[(Ie)$name]} )) || [[ $'\n'$names$'\n' == *$'\n'"$name"$'\n'* ]] || extra+=($name)
  done
  (( ! ${#extra} )) || { unset -- "${extra[@]}"; return 1; }
}

# A launched non-company agent outside any eligible context keeps the launcher's empty CLI folders,
# never the CLI's default folder (which may hold the developer's company session).
_coord_context_empty_dirs() {
  local ctx entry name
  [[ -n ${COORD_EMPTY_CONFIG_DIR-} && -v COORD_ACCOUNT_KIND && $COORD_ACCOUNT_KIND != company ]] || return 0
  for ctx in ${(k)_coord_context_dirs}; do
    for entry in "${(@f)_coord_context_dirs[$ctx]}"; do
      name=${entry%%=*}
      [[ -z $name || ! -d $COORD_EMPTY_CONFIG_DIR/$name ]] || typeset -gx -- "$name=$COORD_EMPTY_CONFIG_DIR/$name"
    done
  done
}

_coord_context_update() {
  emulate -L zsh
  local REPLY selected kind entry
  _coord_context_physical "$PWD"
  _coord_context_select "$REPLY"
  selected=$REPLY
  kind=${_coord_context_kind[$selected]-}
  if [[ $kind == company && ${COORD_ACCOUNT_KIND-} != company ]]; then
    if [[ -v COORD_ACCOUNT_KIND || ! -o interactive ]]; then selected=-; fi
  fi
  [[ $selected != $_coord_context_active ]] || return 0
  if (( ${#_coord_context_managed} )); then unset -- "${_coord_context_managed[@]}"; fi
  _coord_context_active=-
  [[ $selected != - ]] || { _coord_context_empty_dirs; return 0; }
  if [[ ${_coord_context_file[$selected]} != - ]]; then
    if ! _coord_context_env "${_coord_context_file[$selected]}" "${_coord_context_names[$selected]}"; then
      if (( ${#_coord_context_managed} )); then unset -- "${_coord_context_managed[@]}"; fi
      _coord_context_empty_dirs
      return 0
    fi
  fi
  for entry in "${(@f)_coord_context_dirs[$selected]}"; do
    [[ -z $entry ]] || typeset -gx -- "$entry"
  done
  _coord_context_active=$selected
}

_coord_context_chpwd() { _coord_context_update >/dev/null 2>&1; }
autoload -Uz add-zsh-hook
add-zsh-hook chpwd _coord_context_chpwd
_coord_context_chpwd
