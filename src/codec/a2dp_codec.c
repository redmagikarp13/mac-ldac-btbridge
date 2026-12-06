// SPDX-License-Identifier: GPL-3.0-only
// The part of the codec contract that is not codec-specific: the identity matcher every vtable
// shares. It lives here, in a translation unit that includes no adapter and links no encoder,
// so the link can call it before any adapter is in the picture (plan D-9c). LDAC's own adapter
// is src/codec/a2dp_codec_ldac.c.

#include "a2dp_codec.h"

#include "avdtp.h"

// Identity only (plan D-6): the display name and avdtp.c's a2dp_codec_name() stay out of the
// decision, so a rename in the diagnostic helper cannot change which endpoint is picked.
// `vt` is whichever vtable is being asked, which is what lets an adapter write
// .matches = a2dp_codec_match_ids instead of binding its own address in a shim (D-9a).
bool a2dp_codec_match_ids(const a2dp_codec_vtable *vt, const a2dp_codec_caps *c) {
    if (!vt || !c) return false;
    if (c->codec_type != vt->codec_type) return false;
    // SBC and AAC are identified by the media codec type alone; avdtp.c:253 only fills the
    // vendor fields for a vendor codec, so comparing them there would be meaningless.
    if (vt->codec_type != A2DP_CODEC_VENDOR) return true; // avdtp.h:44
    return c->vendor_id == vt->vendor_id && c->vendor_codec_id == vt->vendor_codec_id;
}
