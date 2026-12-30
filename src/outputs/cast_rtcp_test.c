#include "cast_rtcp.h"
#include <stdio.h>

#define CHECK(expr) do { if (!(expr)) { fprintf(stderr, "Failed at line %d\n", __LINE__); return 1; } } while (0)

int
main(void)
{
  // Captured receiver layout: RR (8), XR (20), PSFB (28).
  uint8_t packet[] = {
    0x80,0xc9,0,1, 0,6,0x8f,0x52,
    0x80,0xcf,0,4, 0,6,0x8f,0x52, 4,0,0,2, 0,0,0,0, 0,0,0,0,
    0x8f,0xce,0,6, 0,6,0x8f,0x52, 0,6,0x8f,0x51,
    'C','A','S','T', 211,0,1,0x90, 'C','S','T','2', 43,2,0,0
  };
  uint8_t compound[60];
  uint8_t *fci;
  size_t pos = 0;
  size_t n;
  size_t i;
  const uint32_t audio = 0x68f51;

  fci = cast_rtcp_next(packet, sizeof(packet), &pos, audio, &n);
  CHECK(fci == packet + 40 && n == 16 && fci[4] == 211);
  CHECK(!cast_rtcp_next(packet, sizeof(packet), &pos, audio, &n));
  for (i = 0; i < sizeof(packet); i++)
    {
      pos = 0;
      CHECK(!cast_rtcp_next(packet, i, &pos, audio, &n));
    }

  pos = 0;
  CHECK(cast_rtcp_next(packet + 8, 48, &pos, audio, &n) == packet + 40);
  pos = 0;
  CHECK(cast_rtcp_next(packet + 28, 28, &pos, audio, &n) == packet + 40);
  memcpy(compound, packet + 28, 28);
  memcpy(compound + 28, packet + 28, 28);
  compound[11] = 0x42; // Different media SSRC.
  pos = 0;
  CHECK(cast_rtcp_next(compound, 56, &pos, audio, &n) == compound + 40);
  compound[11] = 0x51;
  pos = 0;
  CHECK(cast_rtcp_next(compound, 56, &pos, audio, &n) == compound + 12 && n == 16);
  CHECK(cast_rtcp_next(compound, 56, &pos, audio, &n) == compound + 40 && n == 16);

  compound[0] |= 0x20;
  compound[3] = 7;
  memset(compound + 28, 0, 4);
  compound[31] = 4;
  pos = 0;
  CHECK(cast_rtcp_next(compound, 32, &pos, audio, &n) == compound + 12 && n == 16);
  pos = 0;
  compound[31] = 33;
  CHECK(!cast_rtcp_next(compound, 32, &pos, audio, &n));
  pos = 0;
  packet[2] = packet[3] = 0xff;
  CHECK(!cast_rtcp_next(packet, sizeof(packet), &pos, audio, &n));
  return 0;
}
