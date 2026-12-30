#ifndef OWNTONE_CAST_RTCP_H
#define OWNTONE_CAST_RTCP_H

#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <arpa/inet.h>

// Return the next matching CAST feedback payload. The receiver may put
// RR, XR or other reports before it, or send standalone feedback.
static inline uint8_t *
cast_rtcp_next(uint8_t *data, size_t len, size_t *offset, uint32_t audio_ssrc, size_t *fci_len)
{
  uint8_t *block;
  size_t size;
  uint32_t media_ssrc;
  uint8_t padding;

  while (*offset < len && len - *offset >= 4)
    {
      block = data + *offset;
      size = 4 * (1 + ((size_t)block[2] << 8) + block[3]);
      if ((block[0] >> 6) != 2 || size > len - *offset)
        return NULL;
      *offset += size;

      // Only the last block may be padded. Exclude padding from the FCI.
      if (block[0] & 0x20)
        {
          padding = block[size - 1];
          if (*offset != len || !padding || padding > size - 4)
            return NULL;
          size -= padding;
        }

      // PSFB, application-layer feedback (FMT 15), with at least the
      // 12-byte header and the 8-byte CAST feedback header.
      if (block[1] != 206 || (block[0] & 0x1f) != 15 || size < 20)
        continue;

      memcpy(&media_ssrc, block + 8, sizeof(media_ssrc));
      if (ntohl(media_ssrc) != audio_ssrc || memcmp(block + 12, "CAST", 4) != 0)
        continue;

      *fci_len = size - 12;
      return block + 12;
    }

  return NULL;
}

#endif
