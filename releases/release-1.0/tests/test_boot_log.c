/* Unit test for the one launcher boot-log formatter (atv-boot-log.h). */
#include "atv-boot-log.h"
#include <assert.h>
#include <string.h>
#include <stdio.h>
#include <stdlib.h>

static void eq(const char *got, const char *want)
{
	if (strcmp(got, want)) {
		fprintf(stderr, "got  [%s]\nwant [%s]\n", got, want);
		abort();
	}
}

int main(void)
{
	char b[256];

	/* info: no tag; sub-second is zero-padded to milliseconds */
	atv_blog_format(b, sizeof(b), 12345000ULL, 'i', "hello");
	eq(b, "[T+12.345 s] hello\n");
	/* warn + error tags */
	atv_blog_format(b, sizeof(b), 2007000ULL, 'w', "careful");
	eq(b, "[T+2.007 s] WARN careful\n");
	atv_blog_format(b, sizeof(b), 500000ULL, 'e', "boom");
	eq(b, "[T+0.500 s] ERR boom\n");
	/* zero time */
	atv_blog_format(b, sizeof(b), 0ULL, 'i', "start");
	eq(b, "[T+0.000 s] start\n");

	/* return value is the line length without the NUL */
	size_t n = atv_blog_format(b, sizeof(b), 1000000ULL, 'i', "x");
	assert(n == strlen(b));

	/* a message longer than the buffer is truncated, never overflows, stays NUL-terminated */
	char big[4096];
	memset(big, 'x', sizeof(big) - 1);
	big[sizeof(big) - 1] = 0;
	n = atv_blog_format(b, sizeof(b), 0ULL, 'i', big);
	assert(n < sizeof(b));
	assert(b[n] == 0);

	/* tiny buffers never write past cap */
	char tiny[4];
	n = atv_blog_format(tiny, sizeof(tiny), 9999999ULL, 'e', "overflow");
	assert(n < sizeof(tiny));
	assert(tiny[n] == 0);

	printf("ok\n");
	return 0;
}
