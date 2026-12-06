// SPDX-License-Identifier: GPL-3.0-only
// Golden baseline of the LDAC path, captured BEFORE the 002 refactor (spec REQ-5, REQ-7).
//
// Nothing here may be "fixed". These bytes and strings are what the code does today,
// including the parts that look odd; the refactor (T2..T4) must keep every one of them
// identical. If this test fails after a production change, that change is a regression.
//
// Two kinds of pin live here, and every check label carries its tag so a reader of T3 can
// tell at a glance what an assertion actually exercises:
//   * [E] executable - the value comes from calling production code, or from a production
//     header macro, so it cannot be a self-comparison: ldac_rtp_config and ldac_rtp_create
//     (src/codec/ldac_rtp.c), avdtp_parse_codec and a2dp_codec_name (src/bluetooth/avdtp.c),
//     and the codec identity / geometry macros in avdtp.h and ldac_rtp.h. ldac_rtp_create is
//     called only on its refusal paths here (an unsupported rate, an MTU under the minimum);
//     a successful create is deliberately not exercised, so it never returns bytes to pin.
//   * [T] transcription - startLDACAtRate:error: is an Objective-C instance method in
//     src/bluetooth/A2DPLink.m and cannot be called from a C test, and T1 must not refactor
//     it to make it reachable. Its SET_CONFIGURATION assembly, error strings, local SEID and
//     the inline ldacIds array are transcribed below with file:line. T3 preserves them.
// A single [meta] check at the end of main() counts the assertions that ran; it is not a
// third kind of pin, just a guard so a silently skipped check trips the run.
//
// Residual values - things that exist NOWHERE except this transcription (no production call
// and no macro reproduces them; T3 must carry them across by hand). The list, with today's
// A2DPLink.m line each mirrors:
//   * the SEID << 2 shift used to place an endpoint id in an ACP byte (:182-183), reproduced
//     by build_ldac_set_configuration and pinned via the golden's first two bytes;
//   * the literal 10 for the MEDIA_CODEC element length (:187);
//   * the 0x00 audio octet (:188);
//   * the ORDER of the six vendor identity bytes (:190-191; the ldacIds literal below);
//   * kLocalSEID = 1 (:10, used at :183);
//   * "the headphones didn't answer endpoint discovery" (:135) - a fixed, nameless string.
//     It is transcription only and is NOT asserted: comparing it to itself cannot fail (the
//     previous version did exactly that), the discovery-fail branch is unreachable from C, and
//     the branch predicate runs inside Obj-C. It stays in the message list below.
//   * the error / prefix / lastOutcome strings declared in the "Transcribed messages" block
//     below (:104-117), each a verbatim copy of an A2DPLink.m literal. The six that name the
//     codec are ALSO pinned for name position in check_error_strings() via their %s templates;
//     the ones with no codec name and no argument are transcription only.
//
// Full list of messages on the LDAC start path, verbatim, with the line that returns each
// and the condition that selects it (all A2DPLink.m, unless noted). This covers every
// linkError: the path produces; ClassicSession also sets *error on its own failures
// (A2DPLink.m:209 alloc/init, :211 openChannelTo) with strings from another file, and those
// are NOT pinned here.
//   :135  "the headphones didn't answer endpoint discovery"   DISCOVER not accepted (:134)
//   :156  "the headphones' LDAC endpoint is in use by another device"  a matching SEP had
//                                                             in_use set (:148-151)
//   :157  "these headphones don't support LDAC"               no usable LDAC SEP found
//   :167  "LDAC has no %d Hz mode"                    ldac_rtp_config == false
//                                                             (ldac_rtp.c:20-39 knows
//                                                             44100/48000/88200/96000)
//   :172  "these headphones don't support LDAC at %.1f kHz"   !(caps.info[0] & wanted[0])
//   :176  "these headphones don't support stereo LDAC"        !(caps.info[1] & wanted[1])
//   :196  "LDAC SET_CONFIGURATION: " stringByAppendingString:self.lastOutcome
//   :203  "AVDTP OPEN: " stringByAppendingString:self.lastOutcome
//   :215  "the headphones' packet size (%u bytes) is too small for LDAC"
//                                                             outMTU < LDAC_RTP_MIN_MTU
//   :221  "AVDTP START: " stringByAppendingString:self.lastOutcome
// lastOutcome (:123-126) renders "no response", "rejected, error 0x%02x", "general reject"
// or "accepted".
//
// Observed while pinning, deliberately NOT changed (spec 002 lists them as out of scope):
//   * avdtp.h:47-48 name the pair A2DP_VENDOR_SONY = 0x0000012d and A2DP_CODEC_LDAC = 0x00aa,
//     which reads swapped next to BlueZ's naming. The wire result is nevertheless correct
//     and self-consistent here: A2DPLink.m:190-191 writes vendor_id then vendor_codec_id
//     little-endian (2d 01 00 00 aa 00) and avdtp.c:254-255 parses a sink's element in that
//     same order, so a2dp_codec_name (avdtp.c:276) matches LDAC both ways. Pinned as is.
//   * A2DPLink.m:180 reserves cfg[32] and writes 16 bytes. A codec whose information element
//     is 40 bytes would need 54, i.e. the overflow spec 002 describes; plan D-5 sizes cfg
//     from max_config_len. Not touched by T1.
//   * The comment at A2DPLink.m:121 gives "rejected (error 0x31)" as its example, but the
//     code that emits it is at :124 ("rejected, error 0x%02x"). The golden pins the code,
//     not the stale comment.

#include <stdio.h>
#include <string.h>

#include "avdtp.h"
#include "ldac_rtp.h"
// The same header constants ldac_rtp.c:23-37 writes into the codec information element,
// so the rate and channel bytes asserted below are named, not remembered. The Makefile
// lists this header as a prerequisite because the test pins values taken from it.
#include "ldacBT.h"
// Shared wire capture: the LDAC GET_ALL_CAPABILITIES accept frame and its information-byte
// offsets, identical to what tests/test_avdtp.c splits.
#include "avdtp_fixtures.h"

// Total assertions main() must execute, counting the self-check itself. Bumped/trimmed
// whenever a check is added or removed; see the [meta] guard at the end of main().
// 78 = the six check_* functions plus this self-count. Breakdown, so a future edit knows
// what it is changing: check_config_element 16, check_set_configuration 14,
// check_negotiation_predicates 21, check_geometry 7, check_local_capabilities 4,
// check_error_strings 15, [meta] 1.
#define kExpectedAssertions 78

static int checks;
static int failures;

// --- Transcribed messages of startLDACAtRate:error:, one template per branch ---------
// Single source for both the predicate checks below (each prints the message its branch
// owns when it flips) and the render checks in check_error_strings(). These carry the
// literal "LDAC" because that is what A2DPLink.m writes today.
static const char *const kErrNoMode = "LDAC has no %d Hz mode"; // A2DPLink.m:167
static const char *const kErrNoRate = "these headphones don't support LDAC at %.1f kHz"; // A2DPLink.m:172
static const char *const kErrNoStereo = "these headphones don't support stereo LDAC"; // A2DPLink.m:176
static const char *const kErrMtu = "the headphones' packet size (%u bytes) is too small for LDAC"; // :215
static const char *const kErrBusy = "the headphones' LDAC endpoint is in use by another device"; // :156
static const char *const kErrAbsent = "these headphones don't support LDAC"; // :157
static const char *const kPrefixSetConfig = "LDAC SET_CONFIGURATION: "; // A2DPLink.m:196
static const char *const kPrefixOpen = "AVDTP OPEN: "; // A2DPLink.m:203
static const char *const kPrefixStart = "AVDTP START: "; // A2DPLink.m:221
// lastOutcome templates, A2DPLink.m:123-126.
static const char *const kOutcomeNoResponse = "no response";
static const char *const kOutcomeReject = "rejected, error 0x%02x";
static const char *const kOutcomeGeneralReject = "general reject";
static const char *const kOutcomeAccept = "accepted";

// --- Codec-name templates (plan D-6) ---------------------------------------------------
// Every A2DPLink.m message above that names the codec, rewritten with the codec name
// replaced by %s and everything else identical. This is the shape T3 introduces: the name
// will come from codec->name, so what matters is WHERE the name sits, not the literal.
// check_error_strings() renders each with "LDAC" and asserts it reproduces the message
// exactly - which is the machine-readable form of "T3 must not move the word".
static const char *const kErrNoModeFmt = "%s has no %d Hz mode"; // A2DPLink.m:167
static const char *const kErrNoRateFmt = "these headphones don't support %s at %.1f kHz"; // A2DPLink.m:172
static const char *const kErrNoStereoFmt = "these headphones don't support stereo %s"; // A2DPLink.m:176
static const char *const kErrMtuFmt = "the headphones' packet size (%u bytes) is too small for %s"; // :215
static const char *const kErrBusyFmt = "the headphones' %s endpoint is in use by another device"; // :156
static const char *const kErrAbsentFmt = "these headphones don't support %s"; // :157

static void expect_long(const char *what, long got, long want) {
    checks++;
    if (got != want) {
        printf("FAIL: %s: got %ld, want %ld\n", what, got, want);
        failures++;
    }
}

static void expect_true(const char *what, int got) { expect_long(what, got != 0, 1); }

// A predicate that routes to a specific user-visible message. want is the value the real
// code produces today: 1 for "the sink supports it, no error", 0 for the synthetic sinks
// that must fall into the error branch.
static void expect_branch(const char *what, int predicate, int want, const char *message_of_the_branch) {
    checks++;
    if (predicate != want) {
        printf("FAIL: %s: predicate is %d, pinned %d\n  the branch this predicate selects says: \"%s\"\n", what,
               predicate, want, message_of_the_branch);
        failures++;
    }
}

static void print_hex(const uint8_t *b, size_t n) {
    for (size_t i = 0; i < n; i++) printf("%s%02x", i ? " " : "", b[i]);
}

static void expect_bytes(const char *what, const uint8_t *got, size_t n, const uint8_t *want, size_t m) {
    checks++;
    if (n != m || memcmp(got, want, n) != 0) {
        printf("FAIL: %s\n  got : ", what);
        print_hex(got, n);
        printf("\n  want: ");
        print_hex(want, m);
        printf("  (%zu bytes, want %zu)\n", n, m);
        failures++;
    }
}

static void expect_str(const char *what, const char *got, const char *want) {
    checks++;
    if (strcmp(got, want) != 0) {
        printf("FAIL: %s\n  got : \"%s\"\n  want: \"%s\"\n", what, got, want);
        failures++;
    }
}

// ---------------------------------------------------------------------------
// Codec information element (2 bytes), derived by calling the real function.
// ---------------------------------------------------------------------------

static void check_config_element(void) {
    static const int kRates[] = {44100, 48000, 88200, 96000};
    uint8_t acc = 0;
    for (size_t i = 0; i < sizeof kRates / sizeof kRates[0]; i++) {
        uint8_t w[2] = {0xab, 0xab};
        checks++;
        if (!ldac_rtp_config(kRates[i], w)) {
            printf("FAIL: [E] ldac_rtp_config(%d) returned false; A2DPLink.m:167 would now fire: \"%s\"\n", kRates[i],
                   kErrNoMode);
            failures++;
            continue;
        }
        acc |= w[0];
        expect_long("[E] rate byte has exactly one bit set", (long)((w[0] & (w[0] - 1)) == 0), 1);
        expect_long("[E] channel byte is stereo", w[1], LDACBT_CHANNEL_MODE_STEREO);
    }
    // A sink advertising all four rates says 0x3c - the value in the captured capability
    // element below and in A2DPLink.m:23's localCapabilities. Built here by OR-ing the
    // four supported rate bits, so neither literal comes from memory.
    expect_long("[E] union of the four LDAC rate bits", acc, 0x3c);

    // Rates with no LDAC mode: the false return is what selects A2DPLink.m:167. Both
    // 32000 and 192000 fall through to the default branch at ldac_rtp.c:34.
    uint8_t junk[2] = {0x5a, 0xa5};
    expect_branch("[E] 32000 Hz has no LDAC mode", ldac_rtp_config(32000, junk), 0, kErrNoMode);
    expect_branch("[E] 192000 Hz has no LDAC mode", ldac_rtp_config(192000, junk), 0, kErrNoMode);
    expect_branch("[E] 0 Hz has no LDAC mode", ldac_rtp_config(0, junk), 0, kErrNoMode);
}

// ---------------------------------------------------------------------------
// SET_CONFIGURATION payload, reproducing A2DPLink.m:180-194 byte for byte.
// ---------------------------------------------------------------------------

// Mirrors the byte assembly in startLDACAtRate:error: (A2DPLink.m:180-194). It is NOT a
// call into production - the method is Obj-C and unreachable from this C harness - so every
// result it feeds is tagged [T]. Returns the length, or 0 for either of two causes: the rate
// has no LDAC mode (production bails at A2DPLink.m:166-168), or cap is too small (test-only).
//
// DIVERGENCE, stated plainly: this builder ADDS a capacity guard (`if (cap < ...) return 0;`
// below) that production does NOT have. A2DPLink.m:180 reserves cfg[32] and then writes its
// 16 bytes with no length check at all. The guard exists here only so the caller's cfg[32]
// cannot be overrun by this test; it must not be read as "the code checks capacity", because
// it does not - that missing check is the overflow plan D-5 sizes away in T3.
//
// local_seid is a parameter because kLocalSEID (A2DPLink.m:10) is a static inside an
// Objective-C file and is not reachable from C; the value the product sends is 1, which
// the second golden below pins.
static size_t build_ldac_set_configuration(uint8_t remote_seid, uint8_t local_seid, int sample_rate, uint8_t *cfg,
                                           size_t cap) {
    uint8_t wanted[2];
    if (!ldac_rtp_config(sample_rate, wanted)) return 0;
    if (cap < 2 + 2 + 2 + 2 + 6 + sizeof wanted) return 0;  // guard production does not have

    size_t n = 0;
    cfg[n++] = (uint8_t)(remote_seid << 2); // A2DPLink.m:182
    cfg[n++] = (uint8_t)(local_seid << 2);  // A2DPLink.m:183
    cfg[n++] = AVDTP_CAT_MEDIA_TRANSPORT;   // A2DPLink.m:184, avdtp.h:36
    cfg[n++] = 0;                           // A2DPLink.m:185: media transport has no body
    cfg[n++] = AVDTP_CAT_MEDIA_CODEC;       // A2DPLink.m:186, avdtp.h:37
    cfg[n++] = 10;                          // A2DPLink.m:187: literal today; == 2 + 6 + 2,
                                            // which plan D-5 computes from max_config_len
    cfg[n++] = 0x00;                        // A2DPLink.m:188: media codec 0 = audio
    cfg[n++] = A2DP_CODEC_VENDOR;           // A2DPLink.m:189, avdtp.h:44
    // A2DPLink.m:190 keeps the next six bytes in an inline array (ldacIds, transcribed at
    // kLdacIds below). Written here from the macros instead, in the little-endian order
    // avdtp.c:254-255 reads them back: vendor_id (4 bytes) then vendor_codec_id (2 bytes).
    uint32_t vendor = A2DP_VENDOR_SONY; // avdtp.h:47
    uint16_t codec = A2DP_CODEC_LDAC;   // avdtp.h:48
    cfg[n++] = (uint8_t)vendor;
    cfg[n++] = (uint8_t)(vendor >> 8);
    cfg[n++] = (uint8_t)(vendor >> 16);
    cfg[n++] = (uint8_t)(vendor >> 24);
    cfg[n++] = (uint8_t)codec;
    cfg[n++] = (uint8_t)(codec >> 8);
    memcpy(cfg + n, wanted, sizeof wanted); // A2DPLink.m:193
    n += sizeof wanted;
    return n;
}

// REQ-5's 16 bytes: remote SEID 1, local SEID 2, 48 kHz, stereo. Only the first two bytes
// depend on the SEIDs; bytes 2..15 are the payload proper.
static const uint8_t kGoldenReq5[16] = {
    0x04, 0x08, 0x01, 0x00, 0x07, 0x0a, 0x00, 0xff, 0x2d, 0x01, 0x00, 0x00, 0xaa, 0x00, 0x10, 0x01,
};

// The same assembly with the local SEID the product actually uses: kLocalSEID = 1
// (A2DPLink.m:10), so byte 1 is 0x04. This is the sequence on the wire today, and the one
// T3 must reproduce unchanged.
static const uint8_t kGoldenProduction[16] = {
    0x04, 0x04, 0x01, 0x00, 0x07, 0x0a, 0x00, 0xff, 0x2d, 0x01, 0x00, 0x00, 0xaa, 0x00, 0x10, 0x01,
};

// A2DPLink.m:190, verbatim (shared literal from avdtp_fixtures.h); compared against the
// macro-derived bytes built above, which is the check that actually ties the two.
static const uint8_t kLdacIds[6] = {AVDTP_LDAC_ID_BYTES};

static void check_set_configuration(void) {
    uint8_t cfg[32]; // A2DPLink.m:180

    size_t n = build_ldac_set_configuration(1, 2, 48000, cfg, sizeof cfg);
    expect_long("[T] SET_CONFIGURATION length (REQ-5: 16 bytes)", (long)n, 16);
    expect_bytes("[T] SET_CONFIGURATION LDAC 48 kHz stereo, remote SEID 1 / local SEID 2", cfg, n, kGoldenReq5,
                 sizeof kGoldenReq5);

    n = build_ldac_set_configuration(1, 1, 48000, cfg, sizeof cfg);
    expect_long("[T] SET_CONFIGURATION length with kLocalSEID", (long)n, 16);
    expect_bytes("[T] SET_CONFIGURATION with kLocalSEID = 1 - the real wire bytes", cfg, n, kGoldenProduction,
                 sizeof kGoldenProduction);

    // The MEDIA_CODEC category length must stay derivable rather than magic: 2 (audio +
    // codec type) + 6 (vendor header) + 2 (codec information). T3 computes it (plan D-5).
    expect_long("[T] media codec category length == 2 + 6 + info_len", cfg[5], 2 + 6 + 2);
    expect_long("[T] payload == 2 SEID + 2 MEDIA_TRANSPORT + 2 MEDIA_CODEC(cat+len) + cfg[5] body", (long)n,
                2 + 2 + 2 + (long)cfg[5]);

    // An unsupported rate produces no payload at all: the method bails at A2DPLink.m:166-168.
    expect_branch("[T] 32000 Hz sends no SET_CONFIGURATION",
                  build_ldac_set_configuration(1, 1, 32000, cfg, sizeof cfg) == 0, 1, kErrNoMode);

    // The golden's six identity bytes must equal the transcribed ldacIds literal. The macros
    // (A2DP_VENDOR_SONY / A2DP_CODEC_LDAC, written little-endian above and pinned to the
    // golden at the expect_bytes for the whole payload) are what tie those bytes to avdtp.h;
    // this specific assertion compares the golden slice to the A2DPLink.m:190 literal.
    expect_bytes("[T] golden identity bytes == transcribed ldacIds (A2DPLink.m:190)", kGoldenReq5 + 8, 6, kLdacIds, 6);

    // Round trip through the real parser: a sink reading our payload sees LDAC, which is
    // the predicate a2dp_codec_match_ids takes over in T3 (avdtp.c:276 makes the same
    // comparison today, behind the name).
    a2dp_codec_caps back;
    n = build_ldac_set_configuration(1, 1, 48000, cfg, sizeof cfg);
    checks++;
    if (!avdtp_parse_codec(cfg + 2, n - 2, &back)) {
        printf("FAIL: [E] avdtp_parse_codec rejected our own SET_CONFIGURATION payload\n  the user would now see:"
               " \"%s\"\n",
               kPrefixSetConfig);
        failures++;
    }
    expect_long("[E] parsed codec_type", back.codec_type, A2DP_CODEC_VENDOR);
    expect_long("[E] parsed vendor_id", back.vendor_id, A2DP_VENDOR_SONY);
    expect_long("[E] parsed vendor_codec_id", back.vendor_codec_id, A2DP_CODEC_LDAC);
    expect_bytes("[E] parsed codec information", back.info, back.info_len, kGoldenProduction + 14, 2);
    expect_str("[E] a2dp_codec_name of our own payload (avdtp.c:276)", a2dp_codec_name(&back), "LDAC");
}

// ---------------------------------------------------------------------------
// The sink side of the negotiation, from a real captured capability element.
// ---------------------------------------------------------------------------

// GET_ALL_CAPABILITIES accept (LDAC) captured from a WH-1000XM6 - now sourced from the
// shared tests/avdtp_fixtures.h, byte-identical to what tests/test_avdtp.c splits. Layout
// (see the fixture for the full breakdown): [0..1] header, [2..3] MEDIA_TRANSPORT (len 0),
// [4..5] MEDIA_CODEC (len 10), [6] audio, [7] codec type, [8..13] vendor ids, [14..15]
// codec information = 0x3c rates, 0x07 channel modes, [16..19] vendor, [20..21] delay.
static const uint8_t kSinkCapsLdac[] = {AVDTP_SINK_CAPS_LDAC_BYTES};
#define SINK_INFO_RATES AVDTP_SINK_INFO_RATES // message index of codec information byte 0
#define SINK_INFO_MODES AVDTP_SINK_INFO_MODES // message index of codec information byte 1

static void check_negotiation_predicates(void) {
    a2dp_codec_caps caps;
    checks++;
    if (!avdtp_parse_codec(kSinkCapsLdac + 2, sizeof kSinkCapsLdac - 2, &caps)) {
        printf("FAIL: [E] could not parse the captured LDAC capability element; the user would now"
               " see: \"%s\"\n",
               kErrAbsent);
        failures++;
        return;
    }
    expect_str("[E] captured sink is LDAC", a2dp_codec_name(&caps), "LDAC");
    expect_long("[E] captured sink info_len", (long)caps.info_len, 2);
    expect_long("[E] captured sink vendor_id", caps.vendor_id, A2DP_VENDOR_SONY);
    expect_long("[E] captured sink vendor_codec_id", caps.vendor_codec_id, A2DP_CODEC_LDAC);
    // The SINK_INFO_* indices must be where avdtp_parse_codec actually puts the codec
    // information; without these the byte pokes below would edit the wrong offset and the
    // branch checks would silently test nothing.
    expect_long("[E] SINK_INFO_RATES is the parsed information byte 0", caps.info[0], kSinkCapsLdac[SINK_INFO_RATES]);
    expect_long("[E] SINK_INFO_MODES is the parsed information byte 1", caps.info[1], kSinkCapsLdac[SINK_INFO_MODES]);

    uint8_t wanted[2] = {0, 0};
    checks++;
    if (!ldac_rtp_config(48000, wanted)) {
        printf("FAIL: [E] ldac_rtp_config(48000) returned false; the sink-mask checks below would run"
               " on {0,0} and A2DPLink.m:167 would now fire: \"%s\"\n",
               kErrNoMode);
        failures++;
    }
    // A2DPLink.m:170 and :175. On the real sink both masks pass for 48 kHz stereo.
    expect_branch("[T] 48 kHz is in the sink's rate mask", (caps.info[0] & wanted[0]) != 0, 1, kErrNoRate);
    expect_branch("[T] stereo is in the sink's channel mask", (caps.info[1] & wanted[1]) != 0, 1, kErrNoStereo);
    expect_branch("[T] 96 kHz is in the real sink's rate mask too",
                  (caps.info[0] & LDACBT_SAMPLING_FREQ_096000) != 0, 1, kErrNoRate);

    // Sinks that would take the other branches: one byte changed in the captured element,
    // then re-parsed, so the predicate runs on real parser output. These two variants are
    // synthetic - the XM6 itself cannot reach those paths.
    uint8_t noRate[sizeof kSinkCapsLdac];
    memcpy(noRate, kSinkCapsLdac, sizeof noRate);
    noRate[SINK_INFO_RATES] = 0x30; /* 0x10|0x20 = 48 kHz + 44.1 kHz only
                                       (ldacBT.h:506-514: 044100=0x20, 048000=0x10,
                                       088200=0x08, 096000=0x04, 176400=0x02), so this poke
                                       drops 96 kHz (0x04) AND 88.2 kHz (0x08). The branch
                                       below exercises 96 kHz and 48 kHz; nothing here
                                       depends on 88.2 kHz. */
    uint8_t noStereo[sizeof kSinkCapsLdac];
    memcpy(noStereo, kSinkCapsLdac, sizeof noStereo);
    noStereo[SINK_INFO_MODES] = 0x06; // drops the stereo bit (0x01)

    a2dp_codec_caps sinkNoRate, sinkNoStereo;
    checks++;
    if (!avdtp_parse_codec(noRate + 2, sizeof noRate - 2, &sinkNoRate) ||
        !avdtp_parse_codec(noStereo + 2, sizeof noStereo - 2, &sinkNoStereo)) {
        printf("FAIL: [E] a synthetic sink capability variant stopped parsing as LDAC\n");
        failures++;
    }
    expect_str("[E] dropping a rate bit does not stop it being LDAC", a2dp_codec_name(&sinkNoRate), "LDAC");
    // Each variant changed exactly the one information byte it claimed to.
    expect_long("[E] noRate variant: rate byte is the poked one", sinkNoRate.info[0], noRate[SINK_INFO_RATES]);
    expect_long("[E] noRate variant: channel modes untouched", sinkNoRate.info[1], caps.info[1]);
    expect_long("[E] noStereo variant: channel byte is the poked one", sinkNoStereo.info[1],
                noStereo[SINK_INFO_MODES]);
    expect_long("[E] noStereo variant: rate mask untouched", sinkNoStereo.info[0], caps.info[0]);
    expect_branch("[T] 96 kHz against a sink without that rate -> A2DPLink.m:172 fires",
                  (sinkNoRate.info[0] & LDACBT_SAMPLING_FREQ_096000) != 0, 0, kErrNoRate);
    expect_branch("[T] 48 kHz is still fine there, so :172 is not what the XM6 hits",
                  (sinkNoRate.info[0] & wanted[0]) != 0, 1, kErrNoRate);
    expect_branch("[T] stereo against a sink without the stereo bit -> A2DPLink.m:176 fires",
                  (sinkNoStereo.info[1] & wanted[1]) != 0, 0, kErrNoStereo);
    expect_branch("[T] its rate mask is untouched, so :172 does not fire first",
                  (sinkNoStereo.info[0] & wanted[0]) != 0, 1, kErrNoRate);
}

// ---------------------------------------------------------------------------
// Geometry the link and the engine size themselves by (ldac_rtp.h), and the MTU gate.
// ---------------------------------------------------------------------------

static void check_geometry(void) {
    // ldac_rtp.h:21-28. REQ-2 restates these numbers for the vtable; pinning them here
    // means a change to a header T2 declares untouchable trips this golden.
    expect_long("[E] LDAC_RTP_FRAMES (ldac_rtp.h:21)", LDAC_RTP_FRAMES, 128);
    expect_long("[E] LDAC_RTP_MIN_MTU (ldac_rtp.h:24)", LDAC_RTP_MIN_MTU, 679);
    expect_long("[E] LDAC_RTP_MAX_PACKET == 12 + 1 + LDAC_RTP_MIN_MTU (ldac_rtp.h:28)", LDAC_RTP_MAX_PACKET,
                12 + 1 + 679);

    // A2DPLink.m:213 refuses the link when _media.outMTU < LDAC_RTP_MIN_MTU; :215 renders
    // the MTU with %u. No link runs here - this transcribes that comparison and shows where
    // it lands against the header macro. Both sides are compile-time constants given
    // LDAC_RTP_MIN_MTU above, so a failure here means someone moved the macro, not a link.
    expect_branch("[T] A2DPLink.m:213 expression: 678 < LDAC_RTP_MIN_MTU is true (link would refuse)", 678 < LDAC_RTP_MIN_MTU, 1,
                  kErrMtu);
    expect_branch("[T] A2DPLink.m:213 expression: 679 < LDAC_RTP_MIN_MTU is false (link would accept)", 679 < LDAC_RTP_MIN_MTU, 0,
                  kErrMtu);
    // ldac_rtp.c:43 refuses the same way, before creating any libldac handle, so these
    // stay hermetic. A successful create is deliberately not exercised here.
    expect_true("[E] MTU 678 is refused by the encoder too (ldac_rtp_create, ldac_rtp.c:43)",
                ldac_rtp_create(48000, 0, 678) == NULL);
    expect_true("[E] an unsupported rate is refused by the encoder (ldac_rtp_create, ldac_rtp.c:43)",
                ldac_rtp_create(32000, 0, 1001) == NULL);
}

// ---------------------------------------------------------------------------
// Our own capability element (A2DPLink.m:21-26): the other place the six identity bytes
// are typed. T3 does not rewrite this array, but it shares ldacIds' bytes, so drift in
// the vendor header would surface here too.
// ---------------------------------------------------------------------------

static void check_local_capabilities(void) {
    // Transcribed from A2DPLink.m:22-23.
    static const uint8_t kLocalCaps[14] = {AVDTP_CAT_MEDIA_TRANSPORT, 0, AVDTP_CAT_MEDIA_CODEC, 10, 0x00,
                                           A2DP_CODEC_VENDOR, kLdacIds[0], kLdacIds[1], kLdacIds[2],
                                           kLdacIds[3], kLdacIds[4], kLdacIds[5], 0x3c, 0x01};
    uint8_t wanted[2] = {0, 0};
    checks++;
    if (!ldac_rtp_config(48000, wanted)) {
        printf("FAIL: [E] ldac_rtp_config(48000) returned false; the local-mask check below would run"
               " on {0,0} and A2DPLink.m:167 would now fire: \"%s\"\n",
               kErrNoMode);
        failures++;
    }

    // Derived from the production macros, exactly the way build_ldac_set_configuration does,
    // so the comparison against the transcribed kLocalCaps is not the test agreeing with
    // itself about a typed literal.
    uint8_t built[14];
    size_t n = 0;
    built[n++] = AVDTP_CAT_MEDIA_TRANSPORT;
    built[n++] = 0;
    built[n++] = AVDTP_CAT_MEDIA_CODEC;
    built[n++] = 10;
    built[n++] = 0x00;
    built[n++] = A2DP_CODEC_VENDOR;
    uint32_t vendor = A2DP_VENDOR_SONY;
    uint16_t codec = A2DP_CODEC_LDAC;
    built[n++] = (uint8_t)vendor;
    built[n++] = (uint8_t)(vendor >> 8);
    built[n++] = (uint8_t)(vendor >> 16);
    built[n++] = (uint8_t)(vendor >> 24);
    built[n++] = (uint8_t)codec;
    built[n++] = (uint8_t)(codec >> 8);
    // All four LDAC modes, OR-ed from the header constants; stereo only.
    built[n++] = (uint8_t)(LDACBT_SAMPLING_FREQ_044100 | LDACBT_SAMPLING_FREQ_048000 | LDACBT_SAMPLING_FREQ_088200 |
                           LDACBT_SAMPLING_FREQ_096000);
    built[n++] = LDACBT_CHANNEL_MODE_STEREO;

    expect_long("[T] localCapabilities length (A2DPLink.m:25)", (long)n, 14);
    expect_bytes("[T] localCapabilities == macro-derived identity + all-rate mask", built, n, kLocalCaps,
                 sizeof kLocalCaps);
    expect_true("[E] the macro-derived all-rate mask includes the 48 kHz bit ldac_rtp_config returns",
                (built[12] & wanted[0]) != 0);
}

// ---------------------------------------------------------------------------
// Rendering of the transcribed messages: pins the template AND the text a user sees, so
// T3's codec->name substitution has an exact target. The source of truth for the templates
// is A2DPLink.m itself (transcribed above), not a call into it.
// ---------------------------------------------------------------------------

static void check_error_strings(void) {
    char buf[160];
    char outcome[64];

    // Codec-name position pins (plan D-6). Render each k…Fmt template with "LDAC" in the
    // name slot and assert it reproduces the string A2DPLink.m produces today, byte for byte.
    // The no-argument messages pin WHERE the name sits; the messages that also carry a number
    // pin the name position and the numeric format together. snprintf into a buffer is not a
    // compile-time constant, so - unlike comparing two literals - these can actually fail.
    snprintf(buf, sizeof buf, kErrAbsentFmt, "LDAC");
    expect_str("[T] :157 name sits at the end", buf, kErrAbsent);
    snprintf(buf, sizeof buf, kErrBusyFmt, "LDAC");
    expect_str("[T] :156 name sits before ' endpoint'", buf, kErrBusy);
    snprintf(buf, sizeof buf, kErrNoStereoFmt, "LDAC");
    expect_str("[T] :176 name sits at the end", buf, kErrNoStereo);

    // :167 - %d of the requested rate, name before " has no".
    snprintf(buf, sizeof buf, kErrNoModeFmt, "LDAC", 32000);
    expect_str("[T] :167 rendered", buf, "LDAC has no 32000 Hz mode");
    snprintf(buf, sizeof buf, kErrNoModeFmt, "LDAC", 192000);
    expect_str("[T] :167 rendered, 192 kHz", buf, "LDAC has no 192000 Hz mode");

    // :172 - %.1f kHz, so 44100 reads "44.1" and 48000 reads "48.0".
    snprintf(buf, sizeof buf, kErrNoRateFmt, "LDAC", 192000 / 1000.0);
    expect_str("[T] :172 rendered", buf, "these headphones don't support LDAC at 192.0 kHz");
    snprintf(buf, sizeof buf, kErrNoRateFmt, "LDAC", 44100 / 1000.0);
    expect_str("[T] :172 rendered, 44.1 kHz", buf, "these headphones don't support LDAC at 44.1 kHz");
    snprintf(buf, sizeof buf, kErrNoRateFmt, "LDAC", 48000 / 1000.0);
    expect_str("[T] :172 rendered, 48 kHz", buf, "these headphones don't support LDAC at 48.0 kHz");

    // :215 takes the channel's outMTU as %u before the codec name.
    snprintf(buf, sizeof buf, kErrMtuFmt, (unsigned)678, "LDAC");
    expect_str("[T] :215 rendered", buf, "the headphones' packet size (678 bytes) is too small for LDAC");
    snprintf(buf, sizeof buf, kErrMtuFmt, 0u, "LDAC");
    expect_str("[T] :215 rendered, MTU 0", buf, "the headphones' packet size (0 bytes) is too small for LDAC");

    // lastOutcome (:123-126) then the prefixes (:196/:203/:221).
    snprintf(outcome, sizeof outcome, kOutcomeReject, 0x31);
    expect_str("[T] :124 rendered", outcome, "rejected, error 0x31");
    snprintf(buf, sizeof buf, "%s%s", kPrefixSetConfig, outcome);
    expect_str("[T] :196 composed", buf, "LDAC SET_CONFIGURATION: rejected, error 0x31");
    snprintf(buf, sizeof buf, "%s%s", kPrefixOpen, kOutcomeNoResponse);
    expect_str("[T] :203 composed", buf, "AVDTP OPEN: no response");
    snprintf(buf, sizeof buf, "%s%s", kPrefixStart, kOutcomeGeneralReject);
    expect_str("[T] :221 composed", buf, "AVDTP START: general reject");
    // The accepted outcome (:126) only reaches the user through a prefix, so compose it that
    // way. This replaces the old self-comparison (strcmp of "accepted" against "accepted")
    // with a check that can fail on the composition path.
    snprintf(buf, sizeof buf, "%s%s", kPrefixOpen, kOutcomeAccept);
    expect_str("[T] :203 composed, accepted", buf, "AVDTP OPEN: accepted");
}

int main(void) {
    check_config_element();
    check_set_configuration();
    check_negotiation_predicates();
    check_geometry();
    check_local_capabilities();
    check_error_strings();

    // Self-counting guard. `checks` is bumped once by every expect_* above, so it reflects
    // the assertions that actually ran, INCLUDING on the early-exit paths (the `return` when
    // the captured element stops parsing and the `continue` when ldac_rtp_config fails).
    // kExpectedAssertions is the total this run must reach; adding, removing or skipping a
    // check means changing that number too. Without it, a regression that returned early (or
    // a new unconditional skip) would run fewer assertions and the binary would still exit 0.
    // The number counts this assertion as well, so it equals the total printed below.
    int executed = checks + 1;  // +1: the expect_long just below counts itself
    expect_long("[meta] assertions executed == kExpectedAssertions (edit it when a check changes)", executed,
                kExpectedAssertions);

    printf("%s: %d golden assertions, %d failures\n", failures ? "FAIL" : "OK", checks, failures);
    return failures != 0;
}
