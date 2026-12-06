#!/bin/bash
# backup.sh [--plain]   writes a dated archive of the data root (and of the folder's own .private when the data root
#   lives elsewhere) to the destination in config/backup.conf of the data root
# Its keys (destination, recipient, exclude) are described in playbooks/setup.md.
set -u -o pipefail
. "$(dirname "$0")/lib.sh"
plain=0
for a in "$@"; do case "$a" in --plain) plain=1 ;; *) die 2 "usage: backup.sh [--plain]" ;; esac; done
CONF=$DATA/config/backup.conf
how="set one with: printf 'destination=<absolute folder>\nrecipient=<gpg key id or age1… recipient>\n' > $CONF"
[ -f "$CONF" ] || die 1 "no backup destination: $CONF does not exist; $how"
conf() { sed -n "s/^$1=//p" "$CONF"; }
dest=$(conf destination | tail -1); recipient=$(conf recipient | tail -1)
[ -n "$dest" ] || die 1 "no backup destination in $CONF; $how"
case "$dest" in "~"/*) dest=$HOME/${dest#"~/"} ;; esac
case "$dest" in /*) ;; *) die 1 "destination must be an absolute local folder: $dest" ;; esac
[ -d "$dest" ] || die 1 "destination folder does not exist: $dest"
[ -d "$DATA" ] || die 1 "no data folder: $DATA"
d=$(physical "$dest")
members=()
for r in "${DATA_ROOTS[@]}"; do
  [ -d "$r" ] || continue
  data=$(physical "$r")
  case "$d/" in "$data"/*) die 1 "destination is inside the data folder, which would archive itself: $dest" ;; esac
  # Both go in as top-level folders: one name for two of them would mix their files on restore.
  case " ${names:-} " in *" $(basename "$data") "*) die 1 "the data roots share the name $(basename "$data"): rename one" ;; esac
  names="${names:-} $(basename "$data")"
  members+=(-C "$(dirname "$data")" "$(basename "$data")")
done

if [ -n "$recipient" ]; then
  case "$recipient" in
  age1*) tool=$(command -v age) || die 1 "recipient is an age key but age is not installed"
    enc() { "$tool" -r "$recipient" -o "$1"; }; ext=.age ;;
  *) tool=$(command -v gpg) || die 1 "recipient set but gpg is not installed"
    enc() { "$tool" --batch --yes --trust-model always --encrypt --recipient "$recipient" --output "$1"; }; ext=.gpg ;;
  esac
else
  [ "$plain" = 1 ] || die 1 "no recipient in $CONF: the archive would be written plain (task records, handoffs, private terms); refusing. Add recipient=<key> or pass --plain"
  enc() { cat > "$1"; }; ext=""
fi

excludes=(--exclude node_modules)
while IFS= read -r p; do [ -n "$p" ] && excludes+=(--exclude "$p"); done < <(conf exclude)
name=coordinator-private-$(date +%Y%m%d-%H%M%S).tar.gz$ext
out=$d/$name; tmp=$d/.$name.part
umask 077
trap 'rm -f "$tmp"' EXIT
tar "${excludes[@]}" -czf - "${members[@]}" | enc "$tmp" || die 1 "archive not written"
mv "$tmp" "$out" || die 1 "cannot write $out"
echo "written: $out ($(du -h "$out" | cut -f1 | tr -d ' ')$([ -n "$ext" ] && echo ", encrypted to $recipient" || echo ", plain"))"
