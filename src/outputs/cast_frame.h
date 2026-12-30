#ifndef OWNTONE_CAST_FRAME_H
#define OWNTONE_CAST_FRAME_H

#include <stdint.h>
#include <string.h>
#include <arpa/inet.h>
#include <gcrypt.h>

// Open Screen FrameCrypto uses the extended frame ID, not the truncated
// wire ID. Never reuse a counter for new audio under the same key.
static inline int
cast_frame_encrypt(gcry_cipher_hd_t cipher, const uint8_t mask[16], uint32_t frame,
                   uint8_t *out, const uint8_t *in, size_t len)
{
  uint8_t counter[16];
  uint32_t be_frame = htonl(frame);
  size_t i;

  if (frame == UINT32_MAX)
    return -1;

  memcpy(counter, mask, sizeof(counter));
  for (i = 0; i < sizeof(be_frame); i++)
    counter[8 + i] ^= ((uint8_t *)&be_frame)[i];

  if (gcry_cipher_reset(cipher)
      || gcry_cipher_setctr(cipher, counter, sizeof(counter))
      || gcry_cipher_encrypt(cipher, out, len, in, len))
    return -1;

  return 0;
}

#endif
