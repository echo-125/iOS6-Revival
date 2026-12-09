#ifndef LNK_TESTS_H
#define LNK_TESTS_H

/* Runs the full acceptance suite synchronously and returns a report.
 * Must be called from the main thread; it pumps a run loop while waiting. */
void lnk_tests_run_all(void);

#endif
