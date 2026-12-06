. "$(dirname "$0")/lib.sh"; mktask; M="$ROOT/scripts/model.sh"
C=$COORD_DATA/config/runtime.tsv
printf '# instance\tdriver\tstate\teffort\tmodels\nclaudeAgent\tclaudeAgent\tenabled\teffort\tclaude-opus-4-1,claude-opus-5-5,claude-fable-5-2\ncodex\tcodex\tenabled\treasoningEffort\tgpt-6.1-sol,gpt-6.2-sol,gpt-6-sol,gpt-6.2-astra\n' > "$C"
eq "claude default" "claude-opus-5-5	medium" "$($M claude default)"
eq "codex planning" "gpt-6-astra	low" "$($M codex planning 2>/dev/null)"
# The developer's tier still answers, with one warning on stderr; the agent's own tiers warn nothing.
eq "planning warns that it needs the developer's word" "warning: tier planning needs the developer's explicit word for this launch, in this conversation" "$($M claude planning 2>&1 >/dev/null)"
eq "default warns nothing" "" "$($M claude default 2>&1 >/dev/null)"
eq "escalated warns nothing" "" "$($M codex escalated 2>&1 >/dev/null)"
fails 2 "unknown tier" $M claude huge
fails 2 "unknown provider" $M nobody default
fails 2 "usage" $M claude
printf 'claude\tdefault\tlocal-pick\thigh\n' > "$COORD_DATA/config/models.tsv"
eq "local override wins" "local-pick	high" "$($M claude default)"
eq "tracked table for the rest" "claude-opus-5-5	high" "$($M claude escalated)"
# A provider nobody tuned: escalated one step up from default, planning falls back to escalated.
printf 'fresh\tdefault\tfresh-1\tmedium\tuntuned\n' >> "$COORD_DATA/config/models.tsv"
eq "untuned default" "fresh-1	medium" "$($M fresh default 2>/dev/null)"
ok "untuned row warns" sh -c "'$M' fresh default 2>&1 >/dev/null | grep -q untuned"
eq "escalated derived" "fresh-1	high" "$($M fresh escalated 2>/dev/null)"
eq "planning derived" "fresh-1	high" "$($M fresh planning 2>/dev/null)"
eq "derived planning: untuned and developer's-word warnings" 2 "$($M fresh planning 2>&1 >/dev/null | grep -c warning)"
printf 'fresh2\tdefault\tf2\t-\nfresh2\tescalated\tf2-big\tmax\n' >> "$COORD_DATA/config/models.tsv"
eq "planning falls back to escalated" "f2-big	max" "$($M fresh2 planning 2>/dev/null)"
eq "no warning for a tuned row" "" "$($M claude escalated 2>&1 >/dev/null)"
fails 2 "untuned provider, unknown tier" $M fresh huge

# latest:<glob> follows the runtime's catalog; the pinned id stands in, with a warning, when it cannot.
rm "$COORD_DATA/config/models.tsv"
eq "latest: highest Sol in the catalog" "gpt-6.2-sol	medium" "$($M codex default)"
eq "latest: escalated follows the same family" "gpt-6.2-sol	high" "$($M codex escalated)"
eq "latest: highest Opus, not Fable" "claude-opus-5-5	medium" "$($M claude default)"
printf 'codex\tcodex\tenabled\treasoningEffort\tgpt-6.2-sol,gpt-6.10-sol,gpt-6.9-sol\n' >> "$C"
eq "latest: versions compare as numbers" "gpt-6.10-sol	medium" "$($M codex default)"
mv "$C" "$C.off"
eq "no catalog: the pinned id" "gpt-6.2-sol	medium" "$($M codex default 2>/dev/null)"
ok "no catalog: a warning names it" sh -c "'$M' codex default 2>&1 >/dev/null | grep -q 'no runtime catalog.*using the pinned gpt-6.2-sol'"
printf 'codex\tcodex\tenabled\treasoningEffort\tother-1\n' > "$C"
eq "no match: the pinned id" "gpt-6.2-sol	medium" "$($M codex default 2>/dev/null)"
ok "no match: a warning says so" sh -c "'$M' codex default 2>&1 >/dev/null | grep -q 'no model in runtime.tsv matches it'"
printf 'odd\tdefault\tlatest:odd-*\tlow\n' > "$COORD_DATA/config/models.tsv"
fails 2 "no match and nothing pinned" $M odd default
rm "$COORD_DATA/config/models.tsv"; mv "$C.off" "$C"

# Two accounts of one program: each instance resolves through its driver, against its own models.
printf 'codex\tpersonal\tcodex\treasoningEffort\t-\t-\tcodex\ncodex-2\tunknown\tcodex-2\treasoningEffort\t-\t-\tcodex\n' > "$COORD_DATA/config/providers.tsv"
printf 'codex-2\tcodex\tenabled\treasoningEffort\tgpt-6.2-sol,gpt-6.3-sol\n' >> "$C"
eq "first instance: its own catalog" "gpt-6.10-sol	medium" "$($M codex default)"
eq "second instance: the driver's row, its own catalog" "gpt-6.3-sol	medium" "$($M codex-2 default)"
eq "second instance: escalated through the driver" "gpt-6.3-sol	high" "$($M codex-2 escalated)"
eq "second instance: planning through the driver" "gpt-6-astra	low" "$($M codex-2 planning 2>/dev/null)"
printf 'codex-2\tdefault\tpinned-2\tlow\n' > "$COORD_DATA/config/models.tsv"
eq "an instance's own row wins over its driver's" "pinned-2	low" "$($M codex-2 default)"
fails 2 "an instance with no driver and no rows" $M codex-3 default
