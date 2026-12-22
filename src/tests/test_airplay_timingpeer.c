/*
 * Tests for airplay_timingpeer_address_make(), i.e. how the PTP timing peer
 * address of an AirPlay 2 speaker is handed to libairptp.
 *
 * Regression: with an ipv6 session, every peer address got a "%ifname" scope
 * suffix. getaddrinfo() rejects a scope on non-link-local addresses, so
 * libairptp refused the speaker's routable address ("Can't add peer, address
 * is invalid") and fell back to its link-local address. PTP was then sent from
 * our own link-local address, which Shairport Sync's NQPTP ignores, so the
 * speaker never got a clock and stayed silent.
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 */

#ifdef HAVE_CONFIG_H
# include <config.h>
#endif

#include <stdio.h>
#include <stdbool.h>
#include <string.h>
#include <sys/types.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <net/if.h>

#include "outputs/airplay_timingpeer.h"
#include "libairptp/src/utils.h"

static int failures;
static int checks;

#define CHECK(cond, ...) do { \
    checks++; \
    if (!(cond)) { \
      failures++; \
      fprintf(stderr, "FAIL %s:%d: ", __FILE__, __LINE__); \
      fprintf(stderr, __VA_ARGS__); \
      fprintf(stderr, "\n"); \
    } \
  } while (0)

// Expect a result string, or NULL for "skipped"
static void
expect(const char *addr, int family, const char *ifname, bool link_local_pass, const char *expected)
{
  char out[128];
  int ret;

  ret = airplay_timingpeer_address_make(out, sizeof(out), addr, family, ifname, link_local_pass);
  if (!expected)
    CHECK(ret < 0, "'%s' (pass %d) should be skipped, got '%s'", addr, link_local_pass, out);
  else
    CHECK(ret == 0 && strcmp(out, expected) == 0, "'%s' (pass %d): expected '%s', got ret %d '%s'", addr, link_local_pass, expected, ret, (ret == 0) ? out : "");
}

static void
test_address_make(void)
{
  char small[8];

  // ipv4: as is, only in the first pass, never for an ipv6 session
  expect("192.0.2.12", AF_INET, NULL, false, "192.0.2.12");
  expect("192.0.2.12", AF_INET, NULL, true, NULL);
  expect("192.0.2.12", AF_INET6, "eth0", false, NULL);
  expect("2001:db8:7::12", AF_INET, NULL, false, NULL);

  // Routable ipv6 (ULA and global): no scope suffix, first pass only
  expect("2001:db8:7::12", AF_INET6, "eth0", false, "2001:db8:7::12");
  expect("2001:db8::12", AF_INET6, "eth0", false, "2001:db8::12");
  expect("fd00::12", AF_INET6, "eth0", false, "fd00::12");
  expect("2001:db8:7::12", AF_INET6, "eth0", true, NULL);

  // Link-local ipv6: scope suffix, second pass only, needs an interface
  expect("fe80::200:5eff:fe00:5312", AF_INET6, "eth0", false, NULL);
  expect("fe80::200:5eff:fe00:5312", AF_INET6, "eth0", true, "fe80::200:5eff:fe00:5312%eth0");
  expect("fe80::200:5eff:fe00:5312", AF_INET6, NULL, true, NULL);
  expect("fe80::200:5eff:fe00:5312", AF_INET6, "", true, NULL);

  // Garbage, unknown family, truncation
  expect("not-an-address", AF_INET6, "eth0", false, NULL);
  expect("not-an-address", AF_INET, NULL, false, NULL);
  expect("2001:db8:7::12", AF_UNSPEC, "eth0", false, NULL);
  CHECK(airplay_timingpeer_address_make(small, sizeof(small), "2001:db8:7::12", AF_INET6, "eth0", false) < 0 && small[0] == '\0',
	"truncated result must be rejected");
  CHECK(airplay_timingpeer_address_make(NULL, 0, "2001:db8:7::12", AF_INET6, "eth0", false) < 0, "NULL buffer must be rejected");
}

// Same two-pass walk as handle_timingpeerinfo() in airplay.c, with the real
// libairptp parser standing in for ptpd_slave_add()
static int
select_peer(char *out, size_t out_len, const char **addresses, int family, const char *ifname)
{
  union utils_net_sockaddr naddr;
  bool link_local_pass;
  int i;

  for (link_local_pass = false; ; link_local_pass = true)
    {
      for (i = 0; addresses[i]; i++)
	{
	  if (airplay_timingpeer_address_make(out, out_len, addresses[i], family, ifname, link_local_pass) < 0)
	    continue;
	  if (utils_net_sockaddr_get(&naddr, out, 0) == 0)
	    return 0;
	}

      if (link_local_pass)
	break;
    }

  return -1;
}

static void
test_select_with_libairptp(void)
{
  // Worst case: the link-local address is listed before the routable one
  const char *shairport[] = { "192.0.2.12", "fe80::200:5eff:fe00:5312", "2001:db8:7::12", NULL };
  const char *only_ll[] = { "192.0.2.12", "fe80::200:5eff:fe00:5312", NULL };
  struct if_nameindex *ifs;
  const char *ifname;
  char out[128];
  int ret;

  // A real interface is needed for getaddrinfo() to accept a link-local scope
  ifs = if_nameindex();
  ifname = (ifs && ifs[0].if_name) ? ifs[0].if_name : "lo";

  // ipv6 session: the routable address must win, unscoped, even though the
  // link-local address comes first in the list
  ret = select_peer(out, sizeof(out), shairport, AF_INET6, ifname);
  CHECK(ret == 0 && strcmp(out, "2001:db8:7::12") == 0, "ipv6 session: expected '2001:db8:7::12', got ret %d '%s'", ret, out);

  // ipv4 session
  ret = select_peer(out, sizeof(out), shairport, AF_INET, NULL);
  CHECK(ret == 0 && strcmp(out, "192.0.2.12") == 0, "ipv4 session: expected '192.0.2.12', got ret %d '%s'", ret, out);

  // Speaker with only a link-local ipv6 address: still usable as last resort
  ret = select_peer(out, sizeof(out), only_ll, AF_INET6, ifname);
  CHECK(ret == 0 && strncmp(out, "fe80::200:5eff:fe00:5312%", strlen("fe80::200:5eff:fe00:5312%")) == 0, "link-local only: expected scoped fe80 address, got ret %d '%s'", ret, out);

  if (ifs)
    if_freenameindex(ifs);
}

int
main(void)
{
  test_address_make();
  test_select_with_libairptp();

  printf("%d checks, %d failures\n", checks, failures);
  return failures ? 1 : 0;
}
