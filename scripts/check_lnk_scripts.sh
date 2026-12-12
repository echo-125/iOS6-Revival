#!/bin/bash
# Sanity-check the LegacyNetworkKit statistic scripts exit 0 after LNKPoC/ and
# docs/ were removed from the workspace.
set -u
cd /mnt/d/workspace/agent/ios6 || exit 1
for s in LegacyNetworkKit/scripts/final_numbers.sh LegacyNetworkKit/scripts/p0_size_report.sh; do
	bash "$s" >/tmp/lnk_out.txt 2>&1
	rc=$?
	printf '%-46s rc=%d\n' "$s" "$rc"
	if [ "$rc" -ne 0 ]; then
		echo "---- output ----"
		cat /tmp/lnk_out.txt
	fi
done
