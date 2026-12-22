#pragma once
#include <stdint.h>

typedef struct stb_vorbis MRVorbis;
MRVorbis *mr_vorbis_open(const char *path, int *channels, unsigned *sampleRate, int64_t *frames);
int mr_vorbis_read(MRVorbis *file, int channels, int16_t *output, int capacity);
void mr_vorbis_close(MRVorbis *file);
