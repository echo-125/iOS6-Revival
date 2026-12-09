#ifndef LNK_SMOKE_H
#define LNK_SMOKE_H

/* Runs a call into OpenSSL, curl and zlib; returns a human readable report.
 * The first call also initialises the libraries. */
const char *lnk_smoke_run(void);

#endif
