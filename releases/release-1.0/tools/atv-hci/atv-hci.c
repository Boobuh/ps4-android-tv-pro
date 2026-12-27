// SPDX-License-Identifier: GPL-2.0
/*
 * atv-hci — minimal HCI device probe for the Bluetooth bring-up work.
 * Runs in the host network namespace (HCI sockets exist only there):
 *   nsenter --net=/dev/atv-host-netns atv-hci info|up|down [index]
 * info: flags of hciN (UP, RUNNING, INIT, SETUP...), bdaddr, type.
 * up/down: HCIDEVUP / HCIDEVDOWN (up runs the driver's setup once; down
 * frees the device for the Android HAL's user channel).
 * ready: exit 0 when hciN finished setup (the controller reported its
 * address), else 1. Prints no address: boot logs must not carry it.
 */
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <unistd.h>

#ifndef AF_BLUETOOTH
#define AF_BLUETOOTH 31
#endif
#define BTPROTO_HCI 1
#define HCIDEVUP _IOW('H', 201, int)
#define HCIDEVDOWN _IOW('H', 202, int)
#define HCIGETDEVINFO _IOR('H', 211, int)

struct hci_dev_info {
	uint16_t dev_id;
	char name[8];
	uint8_t bdaddr[6];
	uint32_t flags;
	uint8_t type;
	uint8_t features[8];
	uint32_t pkt_type, link_policy, link_mode;
	uint16_t acl_mtu, acl_pkts, sco_mtu, sco_pkts;
	uint32_t stat[10];
};

int main(int argc, char **argv)
{
	const char *op = argc > 1 ? argv[1] : "";
	int dev = argc > 2 ? atoi(argv[2]) : 0, s, rc;
	struct hci_dev_info di;

	if (strcmp(op, "info") && strcmp(op, "up") && strcmp(op, "down") && strcmp(op, "ready")) {
		fprintf(stderr, "usage: %s info|up|down|ready [index]\n", argv[0]);
		return 2;
	}
	s = socket(AF_BLUETOOTH, SOCK_RAW, BTPROTO_HCI);
	if (s < 0) {
		perror("socket(AF_BLUETOOTH)");
		return 1;
	}
	if (!strcmp(op, "up") || !strcmp(op, "down")) {
		rc = ioctl(s, !strcmp(op, "up") ? HCIDEVUP : HCIDEVDOWN, dev);
		printf("hci%d %s: %s\n", dev, op, rc < 0 ? strerror(errno) : "ok");
	}
	memset(&di, 0, sizeof(di));
	di.dev_id = (uint16_t)dev;
	if (ioctl(s, HCIGETDEVINFO, &di) < 0) {
		printf("hci%d not present (%s)\n", dev, strerror(errno));
		close(s);
		return 1;
	}
	if (!strcmp(op, "ready")) {
		const uint8_t *a = di.bdaddr;
		const int ok = (a[0] | a[1] | a[2] | a[3] | a[4] | a[5]) != 0;

		printf("%s %s (acl_mtu=%u)\n", di.name, ok ? "ready" : "not ready: setup never finished", di.acl_mtu);
		close(s);
		return ok ? 0 : 1;
	}
	/* HCI_UP 0, INIT 1, RUNNING 2, PSCAN 3, ISCAN 4, AUTH 5, ENCRYPT 6, INQUIRY 7, RAW 8, RESET 9 */
	printf("%s flags=0x%x%s%s%s%s type=%u bdaddr=%02x:%02x:%02x:%02x:%02x:%02x acl_mtu=%u\n",
	       di.name, di.flags, di.flags & 1 ? " UP" : " DOWN", di.flags & 2 ? " INIT" : "",
	       di.flags & 4 ? " RUNNING" : "", di.flags & 0x200 ? " RESET" : "", di.type,
	       di.bdaddr[5], di.bdaddr[4], di.bdaddr[3], di.bdaddr[2], di.bdaddr[1], di.bdaddr[0], di.acl_mtu);
	close(s);
	return 0;
}
