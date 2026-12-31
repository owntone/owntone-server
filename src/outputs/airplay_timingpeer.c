/*
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 59 Temple Place, Suite 330, Boston, MA  02111-1307  USA
 */

#ifdef HAVE_CONFIG_H
# include <config.h>
#endif

#include <stdio.h>
#include <stdbool.h>
#include <stddef.h>
#include <sys/types.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>

#include "airplay_timingpeer.h"

int
airplay_timingpeer_address_make(char *out, size_t out_len, const char *addr, int family, const char *ifname, bool link_local_pass)
{
  struct in_addr in4;
  struct in6_addr in6;
  bool is_link_local;
  int ret;

  if (!out || out_len == 0 || !addr)
    return -1;

  out[0] = '\0';

  if (family == AF_INET)
    {
      if (link_local_pass || inet_pton(AF_INET, addr, &in4) != 1)
	return -1;

      ret = snprintf(out, out_len, "%s", addr);
    }
  else if (family == AF_INET6)
    {
      if (inet_pton(AF_INET6, addr, &in6) != 1)
	return -1;

      is_link_local = IN6_IS_ADDR_LINKLOCAL(&in6);
      if (is_link_local != link_local_pass)
	return -1;

      // libairptp needs the scope to send to a link-local address, but
      // getaddrinfo() rejects a scope on any other address
      if (is_link_local)
	{
	  if (!ifname || ifname[0] == '\0')
	    return -1;

	  ret = snprintf(out, out_len, "%s%%%s", addr, ifname);
	}
      else
	ret = snprintf(out, out_len, "%s", addr);
    }
  else
    return -1;

  if (ret < 0 || (size_t)ret >= out_len)
    {
      out[0] = '\0';
      return -1;
    }

  return 0;
}
