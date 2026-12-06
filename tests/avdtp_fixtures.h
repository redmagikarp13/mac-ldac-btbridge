// SPDX-License-Identifier: GPL-3.0-only
// Shared AVDTP wire fixtures for the two C harnesses (tests/test_avdtp.c and
// tests/test_codec_golden.c). These are real GET_ALL_CAPABILITIES accept frames captured
// from a WH-1000XM6; keeping one copy here means a corrected capture cannot drift apart
// between the split/fuzz harness and the LDAC golden. Data only - no logic lives here.

#ifndef AVDTP_FIXTURES_H
#define AVDTP_FIXTURES_H

// LDAC vendor identity octets as they appear little-endian inside a capability element:
// vendor_id 0x0000012d then vendor_codec_id 0x00aa (btbridge/src/bluetooth/avdtp.h:47-48).
// Spliceable into a C array initializer. This is one of the values the golden pins.
#define AVDTP_LDAC_ID_BYTES 0x2d, 0x01, 0x00, 0x00, 0xaa, 0x00

// GET_ALL_CAPABILITIES accept (LDAC), 22 bytes on the wire.
// Layout: [0..1] header, [2..3] MEDIA_TRANSPORT (length 0), [4..5] MEDIA_CODEC (length 10),
// [6] audio (0x00), [7] codec type (0xff vendor), [8..13] LDAC ids, [14..15] codec
// information (0x3c rates = 44.1/48/88.2/96 kHz, 0x07 channel modes = mono+dual+stereo),
// [16..19] service category 0x04 with length 2 and payload 02 00, [20..21] category 0x08
// with length 0. The names come from THIS repo's parser (src/bluetooth/avdtp.h:36-38 calls
// 0x01 MEDIA_TRANSPORT, 0x07 MEDIA_CODEC and 0x08 DELAY_REPORTING); what the AVDTP standard
// calls 0x04 was not verified on air, so no meaning beyond those constants should be read
// into [16..19]. Splices AVDTP_LDAC_ID_BYTES at [8..13].
#define AVDTP_SINK_CAPS_LDAC_BYTES                                                            \
    0x32, 0x0c, 0x01, 0x00, 0x07, 0x0a, 0x00, 0xff, AVDTP_LDAC_ID_BYTES, 0x3c, 0x07, 0x04,    \
    0x02, 0x02, 0x00, 0x08, 0x00

// Byte length of AVDTP_SINK_CAPS_LDAC_BYTES, spelled out so a count error is visible.
#define AVDTP_SINK_CAPS_LDAC_LEN 22

// Message index of each LDAC codec-information byte inside AVDTP_SINK_CAPS_LDAC_BYTES.
#define AVDTP_SINK_INFO_RATES 14
#define AVDTP_SINK_INFO_MODES 15

#endif  // AVDTP_FIXTURES_H
