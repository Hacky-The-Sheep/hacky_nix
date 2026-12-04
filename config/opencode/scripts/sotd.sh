#!/usr/bin/env bash
# Print the 1962 ordo entry (FSSPX) for a date. Usage: sotd.sh [date]
# date: anything `date -d` accepts, e.g. "tomorrow", "next sunday", 2026-12-08. Default: today.
set -euo pipefail

url='https://ordo.fsspx.org/api/v1/export/ical?lang=en'
when="${*:-today}"
day=$(date -d "$when" +%Y%m%d) || { echo "Could not understand date: $when" >&2; exit 2; }

curl -fsS --max-time 20 "$url" \
  | tr -d '\r' \
  | sed ':a;N;$!ba;s/\n //g' \
  | awk -v d="$day" '
      /^BEGIN:VEVENT/ { s=""; desc=""; hit=0 }
      $0 == "DTSTART;VALUE=DATE:" d { hit=1 }
      /^SUMMARY:/     { s=substr($0, 9) }
      /^DESCRIPTION:/ { desc=substr($0, 13) }
      /^END:VEVENT/ && hit { print s; if (desc != "") print desc; print ""; found=1 }
      END { if (!found) { print "No ordo entry found for " d " (the feed covers roughly this year and next)."; exit 1 } }
    ' \
  | sed 's/\\n/\n/g; s/\\,/,/g; s/\\;/;/g' \
  | { echo "Ordo for $(date -d "$when" '+%A, %B %-d, %Y'):"; cat; }
