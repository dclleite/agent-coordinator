#!/bin/bash
# model.sh <provider> <tier>  ->  model<TAB>effort
# A provider with no row of its own uses its driver's rows (providers.tsv column 7), so a second account of one
# program needs no rows. A model "latest:<glob>" is the highest version in the runtime's catalog (runtime.tsv)
# that the glob matches; without a catalog or a match, the row's pinned id (column 6) is used, with a warning.
set -u
. "$(dirname "$0")/lib.sh"
[ $# -eq 2 ] || die 2 "usage: model.sh <provider> <tier>"
PROVIDERS=$DATA/config/providers.tsv
CATALOG=$DATA/config/runtime.tsv

# provider_col <n>: column n of the provider's row in providers.tsv, empty when unset.
provider_col() {
  [ -f "$PROVIDERS" ] || return 0
  P=$1 awk -F'\t' -v n="$2" '$1==ENVIRON["P"] { if ($n != "-") print $n; exit }' "$PROVIDERS"
}

# The row for one key and tier: the local override first, then the tracked table.
row_of() {
  local f
  for f in "$DATA/config/models.tsv" "$ROOT/config/models.tsv"; do
    [ -f "$f" ] || continue
    P=$1 T=$2 awk -F'\t' '$1==ENVIRON["P"] && $2==ENVIRON["T"] { print $3"\t"$4"\t"$5"\t"$6; found=1; exit }
      END { exit !found }' "$f" && return 0
  done
  return 1
}

DRIVER=$(provider_col "$1" 7)
row() {
  row_of "$1" "$2" && return 0
  [ -n "$DRIVER" ] && [ "$DRIVER" != "$1" ] && row_of "$DRIVER" "$2"
}

step_up() {
  case "$1" in low) echo medium ;; medium) echo high ;; high) echo xhigh ;; xhigh) echo max ;; *) echo "$1" ;; esac
}

# catalog_models: the model ids the runtime offers this provider: its instance's row, else every row of its driver.
catalog_models() {
  [ -f "$CATALOG" ] || return 0
  I=$(provider_col "$1" 3) D=${DRIVER:-$1} awk -F'\t' '
    function drv(d) { sub(/Agent$/, "", d); return tolower(d) }
    /^#/ || $0=="" { next }
    $1==ENVIRON["I"] { own=own "," $5 }
    drv($2)==ENVIRON["D"] { any=any "," $5 }
    END { s = own != "" ? own : any; n = split(s, m, ","); for (i=1; i<=n; i++) if (m[i] != "" && m[i] != "-") print m[i] }' "$CATALOG"
}

# latest <glob>: the matching id whose numbers, compared one by one, are highest.
latest() {
  G=$1 awk '
    function key(s,   k, n) { k = ""; while (match(s, /[0-9]+/)) { n = substr(s, RSTART, RLENGTH); k = k sprintf(".%012d", n); s = substr(s, RSTART + RLENGTH) } return k }
    BEGIN { g = ENVIRON["G"]; gsub(/[][\\.^$+(){}|]/, "\\\\&", g); gsub(/\*/, ".*", g); gsub(/\?/, ".", g); re = "^" g "$" }
    $0 ~ re { k = key($0); if (best == "" || k > bk) { best = $0; bk = k } }
    END { if (best != "") print best }'
}

nomodel="no model for provider '$1' tier '$2' in config/models.tsv"
untuned=""
if ! r=$(row "$1" "$2"); then
  # A provider nobody tuned: escalated is default one effort step up, planning falls back to escalated.
  case "$2" in escalated|planning) ;; *) die 2 "$nomodel" ;; esac
  if [ "$2" = planning ] && r=$(row "$1" escalated); then untuned="planning falls back to escalated"
  elif r=$(row "$1" default); then
    r="$(printf '%s' "$r" | cut -f1)	$(step_up "$(printf '%s' "$r" | cut -f2)")	-	$(printf '%s' "$r" | cut -f4)"
    untuned="derived from default"
  else die 2 "$nomodel"; fi
fi
[ "$(printf '%s' "$r" | cut -f3)" = untuned ] && untuned=${untuned:-marked untuned}
[ -z "$untuned" ] || echo "warning: $1 $2 is untuned ($untuned)" >&2
case "$2" in default|escalated) ;; *) echo "warning: tier $2 needs the developer's explicit word for this launch, in this conversation" >&2 ;; esac
model=$(printf '%s' "$r" | cut -f1)
case "$model" in
  latest:*)
    pinned=$(printf '%s' "$r" | cut -f4)
    found=$(catalog_models "$1" | latest "${model#latest:}")
    if [ -z "$found" ]; then
      [ -n "$pinned" ] && [ "$pinned" != - ] || die 2 "$1 $2: no catalog model matches $model and the row pins none (column 6)"
      if [ -f "$CATALOG" ]; then why="no model in runtime.tsv matches it"; else why="no runtime catalog (runtime.tsv)"; fi
      echo "warning: $1 $2: $model unresolved, $why; using the pinned $pinned" >&2
      found=$pinned
    fi
    model=$found ;;
esac
printf '%s\t%s\n' "$model" "$(printf '%s' "$r" | cut -f2)"
