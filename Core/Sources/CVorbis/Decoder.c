// stb_vorbis.c, vendored as a private header. MIT notice in LICENSE.
// Local change: allow Ogg's unknown-granule sentinel on continued packets.
// https://github.com/nothings/stb/blob/21866938dc8288aec83f31bb02e655a0d3847cd7/stb_vorbis.c
#include "CVorbis.h"
#include <unistd.h>
#define STB_VORBIS_NO_PUSHDATA_API
#define STB_VORBIS_NO_COMMENTS
#define NDEBUG 1
#include "stb_vorbis.h"

MRVorbis *mr_vorbis_open(const char *path, int *channels, unsigned *sampleRate, int64_t *frames) {
    stb_vorbis *file = stb_vorbis_open_filename(path, NULL, NULL);
    if (!file) return NULL;
    stb_vorbis_info info = stb_vorbis_get_info(file);
    *channels = info.channels;
    *sampleRate = info.sample_rate;
    *frames = stb_vorbis_stream_length_in_samples64(file);
    // stb returns the last readable granule even if the download stopped mid-page.
    // Require a complete single stream ending with an EOS page, without moving the decoder.
    unsigned char flags = 0;
    if (*frames <= 0 || file->p_last.page_end != file->stream_len ||
        pread(fileno(file->f), &flags, 1, file->p_last.page_start + 5) != 1 || !(flags & 4)) {
        stb_vorbis_close(file);
        return NULL;
    }
    return file;
}

int mr_vorbis_read(MRVorbis *file, int channels, int16_t *output, int capacity) {
    return stb_vorbis_get_samples_short_interleaved(file, channels, output, capacity);
}

void mr_vorbis_close(MRVorbis *file) {
    stb_vorbis_close(file);
}
