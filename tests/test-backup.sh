. "$(dirname "$0")/lib.sh"; mktask; S="$ROOT/scripts"
T=$($S/task-new.sh personal - a "Task A"); mkdir -p "$T/node_modules/x"; echo junk > "$T/node_modules/x/f"
DEST=$_TMPROOT/dest; mkdir -p "$DEST"; CONF=$FIX/.private/config/backup.conf
fails 1 "no destination file" $S/backup.sh
ok "says how to set one" grep -q "set one with" <<< "$($S/backup.sh 2>&1)"
echo "destination=relative/dir" > "$CONF"
fails 1 "a relative destination is refused" $S/backup.sh
echo "destination=$FIX/.private/tasks" > "$CONF"
fails 1 "a destination inside the data folder is refused" $S/backup.sh
echo "destination=$_TMPROOT/missing" > "$CONF"
fails 1 "a missing destination is refused" $S/backup.sh
echo "destination=$DEST" > "$CONF"
fails 1 "plain refused without --plain" $S/backup.sh
ok "the refusal says it would be plain" grep -q "written plain" <<< "$($S/backup.sh 2>&1)"
eq "nothing written" 0 "$(ls -A "$DEST" | wc -l | tr -d ' ')"
fails 2 "an unknown flag" $S/backup.sh --nope
ok "plain with --plain" $S/backup.sh --plain
a=$(ls "$DEST"/coordinator-private-*.tar.gz | head -1)
ok "a dated archive" test -s "$a"
list=$(tar -tzf "$a")
ok "lists the task record" grep -q "^\.private/tasks/personal/.*/task\.md$" <<< "$list"
ok "lists the config" grep -q "^\.private/config/routing\.tsv$" <<< "$list"
ok "leaves node_modules out" sh -c "! grep -q node_modules <<< '$list'"
echo "exclude=*.mp4" >> "$CONF"; echo v > "$T/demo.mp4"; rm -f "$DEST"/*
$S/backup.sh --plain >/dev/null; a=$(ls "$DEST"/coordinator-private-*.tar.gz | head -1)
ok "a configured exclude is left out" sh -c "! tar -tzf '$a' | grep -q 'demo.mp4'"
ok "no partial file left" sh -c "! ls -A '$DEST' | grep -q part"
rm -f "$DEST"/*
if command -v gpg >/dev/null 2>&1; then
  GNUPGHOME=$_TMPROOT/gnupg; export GNUPGHOME; mkdir -m 700 "$GNUPGHOME"
  gpg --batch --passphrase '' --quick-gen-key backup-test@example.invalid default default never >/dev/null 2>&1
  printf 'destination=%s\nrecipient=backup-test@example.invalid\n' "$DEST" > "$CONF"
  ok "encrypted when a recipient is set" $S/backup.sh
  e=$(ls "$DEST"/coordinator-private-*.tar.gz.gpg 2>/dev/null | head -1)
  ok "the archive ends in .gpg" test -s "$e"
  ok "it is not a plain gzip" sh -c "! gzip -t '$e'"
  ok "it decrypts to the records" sh -c "gpg --batch --decrypt '$e' 2>/dev/null | tar -tzf - | grep -q 'task\.md$'"
  printf 'destination=%s\nrecipient=nobody@example.invalid\n' "$DEST" > "$CONF"; rm -f "$DEST"/*
  fails 1 "an unknown recipient writes nothing" $S/backup.sh
  eq "no file left behind" 0 "$(ls -A "$DEST" | wc -l | tr -d ' ')"
  gpgconf --kill gpg-agent >/dev/null 2>&1
else echo "skipped: gpg not installed, encryption not tested"; fi
printf 'destination=%s\nrecipient=age1qqqq\n' "$DEST" > "$CONF"
if ! command -v age >/dev/null 2>&1; then
  fails 1 "an age recipient without age is refused" $S/backup.sh
else echo "skipped: age installed, the missing-tool refusal not tested"; fi
