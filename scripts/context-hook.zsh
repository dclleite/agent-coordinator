# Inlined into the generated hook. All matching uses physical paths and component boundaries.
_coord_context_physical() {
  local real=${1:A}
  if [[ $real == /System/Volumes/Data/* && ${real#/System/Volumes/Data} -ef $real ]]; then
    real=${real#/System/Volumes/Data}
  fi
  REPLY=$real
}

# Status 0 when a rule other than "*" matched.
_coord_context_route() {
  local directory=${(L)1} prefix i
  REPLY=-
  for ((i=1; i<=${#_coord_context_prefixes}; i++)); do
    prefix=${(L)_coord_context_prefixes[i]}
    if [[ $prefix == '*' || $directory/ == "${prefix%/}"/* ]]; then
      REPLY=${_coord_context_targets[i]}
      [[ $prefix != '*' ]]
      return
    fi
  done
  return 1
}

# Only a linked checkout needs Git. Cache its main checkout for later moves within it.
# Status 0 with the main checkout's context (maybe -), 2 when not a linked checkout, 1 when it cannot be read.
_coord_context_origin() {
  local directory=$1 pointer metadata git_root
  REPLY=-
  while [[ $directory != / ]]; do
    [[ ! -d $directory/.git ]] || return 2
    if [[ -e $directory/.git || -L $directory/.git ]]; then
      IFS= read -r pointer < "$directory/.git" || return 1
      [[ $pointer == 'gitdir: '* ]] || return 1
      metadata=${pointer#gitdir: }
      [[ $metadata == /* ]] || metadata=$directory/$metadata
      [[ -d $metadata ]] || return 1
      [[ -f $metadata/commondir ]] || return 2
      if [[ -z ${_coord_context_origins[$metadata]-} ]]; then
        git_root=$(unset GIT_DIR GIT_WORK_TREE GIT_COMMON_DIR; command git -C "$directory" worktree list --porcelain) || return 1
        git_root=${git_root%%$'\n'*}
        [[ $git_root == 'worktree '* ]] || return 1
        _coord_context_physical "${git_root#worktree }"
        _coord_context_origins[$metadata]=$REPLY
      fi
      _coord_context_route "${_coord_context_origins[$metadata]}"
      return 0
    fi
    directory=${directory:h}
  done
  return 2
}

_coord_context_select() {
  local directory=$1 selected explicit=0 i prefix rc
  _coord_context_route "$directory" && explicit=1
  selected=$REPLY
  (( ! explicit )) || [[ ${_coord_context_kind[$selected]-} != company ]] || return 0
  # A linked worktree follows its main checkout, even one with no context, before any root it was placed under.
  _coord_context_origin "$directory"; rc=$?
  (( rc != 1 )) || { REPLY=-; return 0; }
  (( rc != 0 )) || return 0
  REPLY=$selected
  for ((i=1; i<=${#_coord_context_roots}; i++)); do
    prefix=${(L)_coord_context_roots[i]}
    if [[ ${(L)directory}/ == "${prefix%/}"/* ]]; then
      REPLY=${_coord_context_root_targets[i]}
      return
    fi
  done
}

# Values are data: quotes are removed and only $NAME or ${NAME} is read, from an earlier line of the same file
# (as sourcing it would) or else a plain scalar (or HOME); nothing else is expanded. Every line is checked
# before any name is set.
_coord_context_refs() {
  local text=$1 out= ref
  while [[ $text == *'$'* ]]; do
    out+=${text%%'$'*}; text=${text#*'$'}
    if [[ $text == '{'* ]]; then
      text=${text#'{'}; [[ $text == *'}'* ]] || return 1
      ref=${text%%'}'*}; text=${text#*'}'}
    else
      ref=${text%%[^A-Za-z0-9_]*}; text=${text:${#ref}}
    fi
    [[ -n $ref && $ref != [0-9]* && $ref != *[^A-Za-z0-9_]* ]] || return 1
    if [[ -n ${staged[$ref]+x} ]]; then out+=${staged[$ref]}; continue; fi
    [[ $ref == HOME || ${parameters[$ref]-} == (|scalar|scalar-export) ]] || return 1
    out+=${(P)ref}
  done
  REPLY=$out$text
}

_coord_context_value() {
  local rest=$1 out= part q sq="'" dq='"'
  while [[ -n $rest ]]; do
    q=${rest[1]}
    if [[ $q == $sq || $q == $dq ]]; then
      rest=${rest[2,-1]}; [[ $rest == *$q* ]] || return 1
      part=${rest%%$q*}; rest=${rest#*$q}
      if [[ $q == $sq ]]; then REPLY=$part; else _coord_context_refs "$part" || return 1; fi
    else
      part=${rest%%[$sq$dq]*}; rest=${rest:${#part}}
      [[ $part != *[^-A-Za-z0-9_./:@%+,=\$\{\}]* ]] && _coord_context_refs "$part" || return 1
    fi
    out+=$REPLY
  done
  REPLY=$out
}

# Then compare every other name and exported value: what the hook did not mean to set must come out unchanged,
# whether the file is accepted or refused.
_coord_context_env() {
  local file=$1 names=$2 line ignored='^[[:blank:]]*(#|$)' name value pattern n i
  local volatile=' SECONDS RANDOM SRANDOM EPOCHSECONDS EPOCHREALTIME LINENO TTYIDLE HISTCMD ERRNO _ '
  local MATCH MBEGIN MEND match mbegin mend
  local -a set_names set_values known extra
  local -A exported staged
  [[ -f $file && -r $file ]] || return 1
  known=(${(k)parameters})
  for n in ${(k)parameters[(R)*export*]}; do exported[$n]=${(P)n}; done
  while IFS= read -r line || [[ -n $line ]]; do
    [[ $line =~ $ignored ]] && continue
    [[ $line != *$'\r'* && $line != *'\'* && $line != *'`'* ]] || return 1
    [[ $line =~ $_coord_context_line && $'\n'$names$'\n' == *$'\n'"$match[1]"$'\n'* ]] || return 1
    name=$match[1] value=${line#*=}
    while [[ $value == *[[:blank:]] ]]; do value=${value%?}; done
    for pattern in ${=_coord_context_reserved}; do [[ $name != ${~pattern} ]] || return 1; done
    [[ ${parameters[$name]-} == (|scalar|scalar-export) ]] || return 1
    _coord_context_value "$value" || return 1
    set_names+=("$name") set_values+=("$REPLY") staged[$name]=$REPLY
  done < "$file"
  for ((i=1; i<=${#set_names}; i++)); do typeset -gx -- "$set_names[i]=$set_values[i]"; done
  for n in ${(k)parameters}; do
    (( ! ${set_names[(Ie)$n]} )) || continue
    [[ ${parameters[$n]} != *local* ]] || continue
    if (( ! ${known[(Ie)$n]} )); then extra+=($n)
    elif [[ -n ${exported[$n]+x} && $volatile != *" $n "* && ${(P)n} != ${exported[$n]} ]]; then
      typeset -gx -- "$n=${exported[$n]}"; extra+=(-)
    fi
  done
  (( ! ${#extra} )) || { unset -- ${extra:#-}; return 1; }
}

# A launched non-company agent keeps the launcher's empty CLI folders for every selector its context does not
# set, never the CLI's default folder (which may hold the developer's company session).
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

# Unsetting a read-only name ends a non-interactive zsh: such a name is left, and refused as a context name.
_coord_context_clear() {
  local n
  for n in $_coord_context_managed; do [[ ${parameters[$n]-} == *readonly* ]] || unset -- $n; done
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
  _coord_context_clear
  _coord_context_active=-
  # Every selector starts empty; the context below sets its own, so one it omits never falls back to the CLI default.
  _coord_context_empty_dirs
  [[ $selected != - ]] || return 0
  if [[ ${_coord_context_file[$selected]} != - ]]; then
    if ! _coord_context_env "${_coord_context_file[$selected]}" "${_coord_context_names[$selected]}"; then
      _coord_context_clear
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
