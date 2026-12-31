#ifndef __AIRPLAY_TIMINGPEER_H__
#define __AIRPLAY_TIMINGPEER_H__

#include <stdbool.h>
#include <stddef.h>

/* Builds the address string to hand to libairptp (ptpd_slave_add) for one of
 * the addresses a receiver lists in "timingPeerInfo" -> "Addresses".
 *
 * The receiver's list may contain ipv4, global/ULA ipv6 and link-local ipv6
 * addresses. Callers should walk the list twice: first with
 * link_local_pass = false, then with link_local_pass = true, so that a
 * routable address is always preferred over a link-local one. Link-local
 * addresses are a last resort, because PTP messages to them are sent from our
 * own link-local address, which the receiver did not get in SETPEERS and may
 * therefore ignore (e.g. NQPTP in Shairport Sync).
 *
 * Only link-local ipv6 addresses get a "%ifname" scope suffix. getaddrinfo()
 * (both glibc and musl) rejects a scope suffix on any other ipv6 address, which
 * made libairptp refuse routable ipv6 timing peers.
 *
 * @out      Buffer for the result
 * @out_len  Size of @out
 * @addr     Address from the receiver's timingPeerInfo, without scope
 * @family   AF_INET or AF_INET6, the family of the current session
 * @ifname   Interface of our local ipv6 address, required for link-local
 * @link_local_pass  See above
 * @return   0 if @out holds an address to try, -1 if @addr must be skipped in
 *           this pass (other family, invalid, wrong pass, no ifname, too long)
 */
int
airplay_timingpeer_address_make(char *out, size_t out_len, const char *addr, int family, const char *ifname, bool link_local_pass);

#endif  /* !__AIRPLAY_TIMINGPEER_H__ */
