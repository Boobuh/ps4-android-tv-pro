// SPDX-License-Identifier: GPL-2.0
/*
 * atv_wifi_netns — let the PS4's Marvell 88W8897 radio move into Android's
 * network namespace, without rebuilding the frozen K1 kernel.
 *
 * mwifiex registers its wiphy without WIPHY_FLAG_NETNS_OK, so
 * `iw phy#N set netns <android>` fails with EOPNOTSUPP and Android never gets
 * wlan0. cfg80211_switch_netns() checks only that flag (it clears and restores
 * NETIF_F_NETNS_LOCAL itself), so setting it on the live wiphy is enough.
 *
 * Loaded after boot from the HDD overlay (system/lib/modules/atv). It touches
 * only wiphys of interfaces in the initial (host) network namespace and does
 * nothing else; unloading leaves the flag set (harmless).
 */
#include <linux/module.h>
#include <linux/netdevice.h>
#include <linux/rtnetlink.h>
#include <net/cfg80211.h>
#include <net/net_namespace.h>

static int __init atv_wifi_netns_init(void)
{
	struct net_device *dev;
	int n = 0;

	rtnl_lock();
	for_each_netdev(&init_net, dev) {
		struct wiphy *w;

		if (!dev->ieee80211_ptr || !dev->ieee80211_ptr->wiphy)
			continue;
		w = dev->ieee80211_ptr->wiphy;
		if (!(w->flags & WIPHY_FLAG_NETNS_OK)) {
			w->flags |= WIPHY_FLAG_NETNS_OK;
			pr_info("atv_wifi_netns: %s (%s) may now move to another netns\n",
				dev->name, wiphy_name(w));
		}
		n++;
	}
	rtnl_unlock();
	if (!n) {
		pr_warn("atv_wifi_netns: no Wi-Fi interface in the host namespace\n");
		return -ENODEV;
	}
	return 0;
}

static void __exit atv_wifi_netns_exit(void)
{
}

module_init(atv_wifi_netns_init);
module_exit(atv_wifi_netns_exit);
MODULE_DESCRIPTION("PS4 Android TV: allow moving the Wi-Fi radio into Android");
MODULE_LICENSE("GPL");
