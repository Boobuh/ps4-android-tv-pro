// SPDX-License-Identifier: GPL-2.0
/*
 * atv_wifi_stainfo — make Android show the PS4's Wi-Fi signal, without
 * rebuilding the frozen K1 kernel.
 *
 * Android 13 wificond rejects a whole signal poll ("Failed to get
 * NL80211_STA_INFO_TX_FAILED" -> RSSI -127, empty bars) when the driver's
 * station info lacks TX_FAILED. mwifiex (5.4) fills TX_FAILED only in AP mode,
 * never for a client connection, although signal and bitrates are correct.
 *
 * This module gives each wiphy a copy of its driver's cfg80211_ops whose
 * get_station/dump_station call the driver first, then add TX_FAILED (from the
 * interface's tx_errors) only when the driver left it out. Nothing else changes.
 * A netdevice notifier covers interfaces that exist at load time and those that
 * appear later (a card reset creates a new wiphy). Universal: any driver that
 * already reports TX_FAILED is passed through untouched.
 *
 * Permanent (no module_exit): a wrapper may run at any time, so it never unloads.
 * Loaded after boot from the HDD overlay by atv-wifi-handoff.sh.
 */
#include <linux/module.h>
#include <linux/netdevice.h>
#include <linux/rtnetlink.h>
#include <linux/slab.h>
#include <net/cfg80211.h>
#include "core.h"	/* net/wireless: struct cfg80211_registered_device */

#define ATV_MAX_OPS 4

/* Append-only under rtnl; entries are never freed (the module is permanent). */
static struct {
	const struct cfg80211_ops *orig;
	struct cfg80211_ops *patched;
} atv_ops[ATV_MAX_OPS];
static int atv_nops;

static const struct cfg80211_ops *atv_orig(struct wiphy *wiphy)
{
	const struct cfg80211_ops *cur = READ_ONCE(wiphy_to_rdev(wiphy)->ops);
	int i, n = READ_ONCE(atv_nops);

	for (i = 0; i < n; i++)
		if (atv_ops[i].patched == cur)
			return atv_ops[i].orig;
	return cur;
}

static void atv_add_tx_failed(struct net_device *dev, struct station_info *s)
{
	struct rtnl_link_stats64 st;

	if (s->filled & BIT_ULL(NL80211_STA_INFO_TX_FAILED))
		return;
	dev_get_stats(dev, &st);
	s->tx_failed = (u32)st.tx_errors;
	s->filled |= BIT_ULL(NL80211_STA_INFO_TX_FAILED);
}

static int atv_get_station(struct wiphy *wiphy, struct net_device *dev,
			   const u8 *mac, struct station_info *s)
{
	int r = atv_orig(wiphy)->get_station(wiphy, dev, mac, s);

	if (!r)
		atv_add_tx_failed(dev, s);
	return r;
}

static int atv_dump_station(struct wiphy *wiphy, struct net_device *dev,
			    int idx, u8 *mac, struct station_info *s)
{
	int r = atv_orig(wiphy)->dump_station(wiphy, dev, idx, mac, s);

	if (!r)
		atv_add_tx_failed(dev, s);
	return r;
}

/* Called under rtnl (netdevice notifier). */
static void atv_patch(struct net_device *dev)
{
	struct cfg80211_registered_device *rdev;
	const struct cfg80211_ops *cur;
	struct cfg80211_ops *p;
	int i;

	if (!dev->ieee80211_ptr || !dev->ieee80211_ptr->wiphy)
		return;
	rdev = wiphy_to_rdev(dev->ieee80211_ptr->wiphy);
	cur = rdev->ops;
	if (!cur->get_station)
		return;
	for (i = 0; i < atv_nops; i++) {
		if (atv_ops[i].patched == cur)
			return;			/* already done */
		if (atv_ops[i].orig == cur)
			goto swap;		/* same driver, new wiphy */
	}
	if (atv_nops == ATV_MAX_OPS) {
		pr_warn("atv_wifi_stainfo: too many Wi-Fi drivers, %s left as is\n", dev->name);
		return;
	}
	p = kmemdup(cur, sizeof(*p), GFP_KERNEL);
	if (!p)
		return;
	p->get_station = atv_get_station;
	if (cur->dump_station)
		p->dump_station = atv_dump_station;
	atv_ops[i].orig = cur;
	atv_ops[i].patched = p;
	smp_wmb();			/* entry visible before count and swap */
	WRITE_ONCE(atv_nops, i + 1);
swap:
	WRITE_ONCE(rdev->ops, atv_ops[i].patched);
	pr_info("atv_wifi_stainfo: %s (%s) now reports TX_FAILED to Android\n",
		dev->name, wiphy_name(dev->ieee80211_ptr->wiphy));
}

static int atv_netdev_event(struct notifier_block *nb, unsigned long ev, void *ptr)
{
	if (ev == NETDEV_REGISTER)
		atv_patch(netdev_notifier_info_to_dev(ptr));
	return NOTIFY_DONE;
}

static struct notifier_block atv_nb = { .notifier_call = atv_netdev_event };

static int __init atv_wifi_stainfo_init(void)
{
	/* Replays NETDEV_REGISTER for every existing interface, in every netns. */
	return register_netdevice_notifier(&atv_nb);
}

module_init(atv_wifi_stainfo_init);
MODULE_DESCRIPTION("PS4 Android TV: report TX_FAILED so Android shows Wi-Fi signal");
MODULE_LICENSE("GPL");
