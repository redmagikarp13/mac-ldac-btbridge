#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
# REQ-7's string guard, run by `make test` (spec 002 T3).
#
# tests/test_codec_golden.c transcribes every user-visible message of the LDAC start path, and
# check_error_strings() renders each template to prove the text a user sees. But a transcription
# is a promise, not a check: nothing compared those literals with A2DPLink.m, so rewording a
# message in the source left `make test` green. This script does the comparison and fails the
# run, naming the text that drifted.
#
# Two normalizations, both needed because T3 took the codec name out of the literals and put
# codec->name in its place:
#   * `%s` becomes `%@`, the object specifier the Obj-C source uses now (the kErr*Fmt pins);
#   * a literal LDAC becomes `%@` too, so the pre-template pins (kErr*, kPrefixSetConfig) match
#     the same line they described before.
# Each pattern is then searched whole and delimited by the Obj-C string quotes, `@"<pattern>"`.
# Anchoring BOTH ends is what separates kErrAbsent ("these headphones don't support LDAC") from
# kErrNoRate ("these headphones don't support LDAC at %.1f kHz"): the first is an exact prefix of
# the second, so a loose `grep -F` of the middle of the string would satisfy both with one hit and
# the gate would pass with either one reworded. The strictness also constrains the source: a
# message the golden pins as a prefix (kPrefixSetConfig) stays a prefix in the code - it appends
# lastOutcome rather than folding it into one format string - because widening the literal would
# move the closing quote off the pinned text.
#
# Four checks, in the order they were added:
#   1. occurrence (T1's guard, made strict by the T3 review): every pinned text must appear
#      EXACTLY ONCE. "Once" is not decoration. The review measured a state where the kErrAbsent
#      template existed twice in A2DPLink.m - the endpoint scan and the A2DP_REFUSE_CAPS_TOO_SHORT
#      branch - and `grep -Fq` was satisfied by either, so deleting the live one stayed green.
#      Zero hits is drift, more than one is ambiguity; both are named separately below.
#   2. pairing (T3 review, item 2): existence and count say a message exists, not WHICH branch
#      renders it. Swapping the two strings of the A2DP_REFUSE_NO_MODE and A2DP_REFUSE_SINK_RATE
#      cases kept every count at one and the golden green, because no assertion anywhere ties a
#      refusal reason to its text. So each message the `why` switch owns must be reachable from its
#      case label - either as the literal inside that branch, or as a call to the one helper that
#      builds it (whose body this check then requires to contain that literal). The branch is taken by
#      an awk range from the label to the next case/default/break, not a line count, so rewrapping
#      the source cannot break the pairing or weaken it.
#   3. the call site (T3 review, item 5, closing plan D-8's residual): the golden pins what
#      avdtp_build_set_configuration WRITES, and the old guard here only required the function's
#      NAME to appear in A2DPLink.m. Transposing codec->vendor_id and codec->vendor_codec_id in
#      the argument list rewrote the wire and stayed green - no test binary links A2DPLink.m, so
#      nothing else reads that call. The pinned argument text below is what makes it a target.
#   4. the reverse direction (T3 fix round, I-1). Checks 1-3 read this file's names and look them up
#      in the source, so they prove "every pinned message is in A2DPLink.m" and never "every message
#      in A2DPLink.m is pinned": an anonymous literal added to a new branch passed the whole gate.
#      The measured hole was four such sentences. Check 1 now pins 24 constants, the 14 error and
#      prefix sentences of the start path (six of them declared twice, once as the pre-T3 literal and
#      once as its %s template) plus the four lastOutcome templates; and this check pins the NUMBER of
#      linkError( occurrences in the file - 17 today, the definition at A2DPLink.m:16 plus 16 call
#      sites - so an eighteenth occurrence has to edit this script before it can pass.
#      Honest limits: it counts sites, not sentences (one site can render two texts through a
#      ternary, which A2DPLink.m:205 does), and a message built without linkError( - an [NSError
#      errorWithDomain:] written inline, or ClassicSession's own strings - is invisible to it.
#
# Usage: scripts/check-golden-strings.sh [golden-file] [source-file]   (from the repo root)

set -eu

golden=${1:-tests/test_codec_golden.c}
link=${2:-src/bluetooth/A2DPLink.m}

# How many message constants the golden declares: 8 kErr* + 3 kPrefix* + 4 kOutcome* in the
# "Transcribed messages" block plus the 9 kErr*Fmt templates. A gate that reads nothing would
# pass vacuously, so the count is pinned: renaming, dropping or reformatting a constant changes
# this number and must be a deliberate edit. kErrNoDiscover is the seventh kErr*, added by the T3
# review because "the headphones didn't answer endpoint discovery" was an anonymous literal in the
# method and therefore invisible to this file (an anonymous literal has no name to look up). The
# eighth, kErrNoCodec, and the three templates after it (kErrNoFitFmt, kErrUnreasonedFmt,
# kErrTooLongFmt) came from the fix round for the same reason: four sentences had been living in
# A2DPLink.m with no name here, so nothing read them, and the source comment on the default: branch
# claimed otherwise.
want=24

# The reverse of `want` (check 4): occurrences of linkError( in the source, one definition plus every
# site that hands the user a message. Measured with grep -o, which counts occurrences rather than
# lines. 17 = the definition at A2DPLink.m:16 plus 16 sites, and those 16 render the 14 sentences the
# golden pins: two sentences are said by two sites each (:47 at :277 and :322, :54 at :239 and :295)
# and two share one site, the ternary at :205 that picks between :205's own text and codecAbsentMessage.
# A new anonymous message adds a site, so it fails here before it can pass check 1.
want_link_errors=17

# How many of the pinned messages are rendered from inside a `case` of the `why` switch, and
# therefore have a reason to pair with. Six: every a2dp_refusal value the switch handles has a row -
# NO_MODE, SINK_RATE, SINK_CHANNELS, CAPS_TOO_SHORT, BUFFER_SMALL and the NONE that shares the
# default: arm. The rest have no case to pair with: kErrBusy and kErrNoDiscover come from the endpoint
# scan, kErrNoCodec from the entry guard before it, kErrMtu from the MTU guard (there is no
# A2DP_REFUSE_MTU - a small MTU is not a select_config refusal), kErrTooLongFmt from the
# declared-length check after the switch, the kPrefix* from the AVDTP request paths and the kOutcome*
# from lastOutcome. This list is hand-written rather than derived from the golden's names on purpose:
# the constants are named after their MESSAGE (kErrNoRate) and the enum members after their
# PREDICATE (A2DP_REFUSE_SINK_RATE), so no naming rule maps one onto the other. Three of the six build
# their text in a helper rather than inline (CAPS_TOO_SHORT, BUFFER_SMALL and NONE), which is what the
# marker column and the body step below are for.
want_pairs=6

for f in "$golden" "$link"; do
	[ -r "$f" ] || { echo "FAIL: drift gate cannot read $f"; exit 1; }
done

checked=0
failed=0
while IFS= read -r literal; do
	[ -n "$literal" ] || continue
	pattern=$(printf '%s' "$literal" | sed -e 's/%s/%@/g' -e 's/LDAC/%@/g')
	hits=$(grep -Fo -- "@\"$pattern\"" "$link" | wc -l | tr -d '[:space:]')
	if [ "$hits" -eq 1 ]; then
		checked=$((checked + 1))
	elif [ "$hits" -eq 0 ]; then
		echo "FAIL: golden string drift: \"$literal\""
		echo "        $link no longer contains: @\"$pattern\""
		failed=1
	else
		echo "FAIL: golden string ambiguity: \"$literal\""
		echo "        $link contains @\"$pattern\" $hits times, and this gate pins exactly one"
		echo "        copies defeat the pin: deleting any one of them would still leave a match"
		echo "        build the message once and call it from both branches (codecAbsentMessage),"
		echo "        or - if these are two different messages - pin both in $golden"
		failed=1
	fi
done <<LIST
$(awk -F'"' '/^static const char \*const k(Err|Prefix|Outcome)[A-Za-z]* = /{print $2}' "$golden")
LIST

if [ "$checked" -ne "$want" ]; then
	echo "FAIL: drift gate checked $checked messages, expected $want"
	echo "        the k(Err|Prefix|Outcome)* constants of $golden were renamed, merged or dropped"
	failed=1
fi

# --- check 2: which branch renders it --------------------------------------------------------
# Each message the `why` switch owns must be reachable from its case label. The branch is taken by an
# awk RANGE - the label line up to the next case/default/break or a brace - rather than a line count.
# The T3 review's "within 2 lines" already needed all three for A2DP_REFUSE_SINK_CHANNELS, which
# splits `*error =` from its string, so the next rewrap would have broken a pairing that was intact:
# a window fails on formatting, a range fails on structure. Conservative direction on purpose: a
# branch body that opens a nested brace ends the range early and reports a broken pairing.
# Third table column: a branch that builds its sentence in a helper rather than inline names the call
# here. Check 2 then requires that call inside the range, and its body step requires the pinned
# sentence inside that helper's body - so delegating costs nothing in strictness, it only adds one
# named hop. The marker is written as `linkError(helper(`, not the bare name, so a comment that
# mentions the helper (A2DPLink.m:271 does) cannot satisfy the pairing by itself.
paired=0
while IFS='|' read -r reason constant marker; do
	[ -n "$reason" ] || continue
	literal=$(awk -F'"' -v n="$constant" 'index($0, "static const char *const " n " = ") == 1 {print $2; exit}' \
		"$golden")
	if [ -z "$literal" ]; then
		echo "FAIL: the pairing table names $constant, which $golden no longer declares"
		failed=1
		continue
	fi
	pattern=$(printf '%s' "$literal" | sed -e 's/%s/%@/g' -e 's/LDAC/%@/g')
	label="case A2DP_REFUSE_$reason:"
	anchors=$(grep -Fc -- "$label" "$link" || true)
	branch=$(awk -v l="^[[:space:]]*$label" '
		$0 ~ l && !inside { inside = 1; next }
		inside && /^[[:space:]]*(case |default:|break;|[{}])/ { exit }
		inside { print }
	' "$link")
	if [ -z "$marker" ]; then
		if printf '%s\n' "$branch" | grep -Fq -- "@\"$pattern\""; then
			paired=$((paired + 1))
			continue
		fi
		why_not="the branch body does not contain @\"$pattern\""
	elif printf '%s\n' "$branch" | grep -Fq -- "$marker"; then
		fn=${marker#linkError(}
		fn=${fn%(}
		body=$(awk -v f="static NSString *$fn(" '
			index($0, f) == 1 && !inside { inside = 1; next }
			inside && /^}/ { exit }
			inside { print }
		' "$link")
		if printf '%s\n' "$body" | grep -Fq -- "@\"$pattern\""; then
			paired=$((paired + 1))
			continue
		fi
		why_not="$marker is called, but $fn no longer builds @\"$pattern\""
	else
		why_not="the branch body does not call $marker"
	fi
	if [ "$anchors" -eq 0 ]; then
		echo "FAIL: golden reason pairing lost: $link has no \"$label\" to pair with \"$literal\""
		echo "        the switch over a2dp_refusal was rewritten; restate the table in this script"
	else
		echo "FAIL: golden reason pairing broken: \"$literal\""
		echo "        A2DP_REFUSE_$reason no longer renders it: $why_not"
		echo "        what that case contains now:"
		printf '%s\n' "$branch" | sed -e 's/^/          /'
	fi
	failed=1
done <<PAIRS
NO_MODE|kErrNoModeFmt|
SINK_RATE|kErrNoRateFmt|
SINK_CHANNELS|kErrNoStereoFmt|
CAPS_TOO_SHORT|kErrAbsentFmt|linkError(codecAbsentMessage(
BUFFER_SMALL|kErrNoFitFmt|linkError(codecBufferFullMessage(
NONE|kErrUnreasonedFmt|linkError(codecUnreasonedMessage(
PAIRS

if [ "$paired" -ne "$want_pairs" ]; then
	echo "FAIL: drift gate paired $paired refusal reasons, expected $want_pairs"
	echo "        a case label was renamed away, or its message moved out of the branch"
	failed=1
fi

# --- check 3b: every branch that used to say a sentence still reaches the one that says it -------
# Check 1 counts the construction site, so on its own it would not notice a branch that stopped
# calling it (the failure the review measured, before the dedup made one copy of the literal
# legitimate). Check 2 covers three of the four delegating branches by pairing; these counts cover the
# rest, which have no case label to pair with: the endpoint scan and the two guards in
# startWithCodec:. Each helper is one definition plus its call sites, counted with grep -o so two calls
# on one line count twice. A branch that stops calling drops its helper to 2 and fails here.
while IFS=' ' read -r helper want_calls; do
	[ -n "$helper" ] || continue
	got_calls=$(grep -o -- "$helper(" "$link" | wc -l | tr -d '[:space:]')
	if [ "$got_calls" -ne "$want_calls" ]; then
		echo "FAIL: $helper is defined and called $got_calls times, expected $want_calls"
		echo "        one definition plus the sites listed in $golden's message block comment"
		echo "        if a site stopped calling it, its branch no longer says that sentence"
		failed=1
	fi
done <<HELPERS
codecAbsentMessage 3
codecBufferFullMessage 3
codecUnreasonedMessage 3
codecDisplayName 3
HELPERS

# --- check 3: the call site, not just the function name ---------------------------------------
# Plan D-8's other direction: the extracted builder only pins REQ-5 if the link is the thing that
# calls it, with the vtable's own identity fields. If someone hand-assembles the payload again in
# Obj-C, the golden would keep passing while production drifted; if someone transposes the two
# ids in the argument list, the golden still passes because it calls the builder directly and
# never sees this call. Whitespace is squeezed on both sides so the pin is the ARGUMENTS, not the
# indentation of the line they happen to sit on.
if ! grep -Fq -- 'avdtp_build_set_configuration(' "$link"; then
	echo "FAIL: $link does not call avdtp_build_set_configuration"
	echo "        the golden would be pinning a function production no longer uses"
	failed=1
else
	call=$(awk '/avdtp_build_set_configuration\(/{found = 1} found {printf "%s ", $0} found && /\);[[:space:]]*$/{exit}' \
		"$link" | sed -e 's/^.*avdtp_build_set_configuration(/avdtp_build_set_configuration(/' | tr -s '[:space:]' ' ')
	# M-2 of the fix round: this used to pin the whole statement, `size_t n = ` included, while the
	# paragraph above describes a pin of the ARGUMENTS. Renaming the caller's local variable cannot
	# move a byte of the wire, so the extraction now starts at the function name and stops at `);`.
	want_call='avdtp_build_set_configuration(seid, kLocalSEID, codec->codec_type, codec->vendor_id, codec->vendor_codec_id, info, info_len, cfg, sizeof cfg);'
	if ! printf '%s\n' "$call" | grep -Fq -- "$want_call"; then
		echo "FAIL: call site drift: the avdtp_build_set_configuration call in $link is not the pinned one"
		echo "        expected: $want_call"
		echo "        found   :$call"
		echo "        the golden pins what the builder writes from its arguments, not what this file"
		echo "        hands it; an argument swap changes the wire and no C test can see it"
		failed=1
	fi
fi

# --- check 4: the reverse direction, source -> pin -----------------------------------------------
# Checks 1-3 read names out of the golden and look them up in the source, so together they prove
# "every pinned message is in A2DPLink.m" and never "every message in A2DPLink.m is pinned". The T3
# fix round (I-1) measured the hole: four user-visible sentences had no constant here, and the source
# comment on the default: branch claimed the gate pinned them. Pinning them closes that instance; this
# count closes the class, by making an eighteenth occurrence (a seventeenth call site) fail the gate
# until someone edits want_link_errors above and says out loud what the new message is.
# What it does NOT see, stated because a guard that overstates itself gets trusted wrongly:
#   * it counts sites, not sentences. A2DPLink.m:205 renders two different texts from one site, with a
#     ternary, and the count is satisfied either way; and two sites can say one sentence, which is how
#     codecBufferFullMessage and codecUnreasonedMessage look today (check 3b pins those counts).
#   * a message handed to the caller without linkError( - an inline [NSError errorWithDomain:], or
#     ClassicSession.m's own strings - is invisible. This is the guard for one file's one function.
sites=$(grep -o -- 'linkError(' "$link" | wc -l | tr -d '[:space:]')
if [ "$sites" -ne "$want_link_errors" ]; then
	echo "FAIL: $link has $sites linkError( occurrences, this gate pins $want_link_errors"
	if [ "$sites" -gt "$want_link_errors" ]; then
		echo "        a message was added without a constant in $golden, which is the drift this"
		echo "        check exists to catch: pin the sentence there, then raise want_link_errors"
	else
		echo "        a message was removed or routed around linkError(); the golden still pins"
		echo "        $want_link_errors sites, so say which one went away and lower it"
	fi
	failed=1
fi

[ "$failed" -eq 0 ] || exit 1
echo "OK: $checked golden messages still present in $link, which builds them through avdtp.c"
echo "OK: $paired of them paired with their a2dp_refusal case, $sites linkError( occurrences accounted"
