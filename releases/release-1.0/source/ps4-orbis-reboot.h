#pragma once

/* Request PS4 warm reboot (elevated libc reboot). Returns 0 if dispatched. */
int atv_orbis_request_reboot(void);