#!/bin/bash
. "$(dirname "$0")/lib.sh"; mktask; S="$ROOT/scripts"
unset T3CODE_THREAD_ID

fails 1 "no environment on record" $S/thread-link.sh thr-1
fails 1 "env with nothing on record" $S/thread-link.sh env
printf 'T3_ENVIRONMENT=env-1\n' > "$COORD_DATA/config/t3.conf"
fails 1 "no thread and no coordinator thread" $S/thread-link.sh
echo "main-thr" > "$COORD_DATA/coordinator-thread"
eq "default: the coordinator's main thread" "t3-thread://v2/env-1/main-thr" "$($S/thread-link.sh)"
eq "env prints the id" "env-1" "$($S/thread-link.sh env)"
# A delegated child's id holds ':' and an already-encoded '%3A'; the chat link keeps it raw, as the runtime prints it.
id='thread:delegated-task:command%3Amcp%3Aab-1%3Adelegate-task%3Acd-2'
eq "chat link keeps the id raw" "t3-thread://v2/env-1/$id" "$($S/thread-link.sh "$id")"
eq "app link encodes each segment" "t3code://threads/env-1/thread%3Adelegated-task%3Acommand%253Amcp%253Aab-1%253Adelegate-task%253Acd-2" "$($S/thread-link.sh --app "$id")"
eq "app link of a launched thread" "t3code://threads/env-1/mcp%3Alaunch%3Aabc.d~e_f" "$($S/thread-link.sh --app 'mcp:launch:abc.d~e_f')"
fails 1 "a headless agent has no thread" $S/thread-link.sh pid:123
fails 2 "two threads" $S/thread-link.sh a b
fails 2 "env takes no --app" $S/thread-link.sh --app env
# The panel server builds the same app link in Python: both must agree byte for byte.
py=$(python3 -I -c 'import sys,urllib.parse as u; print("t3code://threads/%s/%s" % (u.quote(sys.argv[1], safe=""), u.quote(sys.argv[2], safe="")))' env-1 "$id é")
eq "bash and python encode alike" "$py" "$($S/thread-link.sh --app "$id é")"
