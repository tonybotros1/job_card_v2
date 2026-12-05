#!/bin/sh
# Nightly copy of the Job Card database into ./backups on the server, kept for
# 30 days. The photos are not part of it: they live on the server's mirrored
# disks under ./data/files.
#
# Restore one with:
#   mongorestore --uri "$MONGODB_URI" --gzip --archive=/backups/<file> --nsInclude "jobcard.*"
set -u
while true; do
  stamp=$(date +%Y-%m-%d)
  target="/backups/${MONGODB_DB}-${stamp}.archive.gz"
  if mongodump --uri "$MONGODB_URI" --db "$MONGODB_DB" --gzip --archive="$target" --quiet; then
    echo "$(date '+%Y-%m-%d %H:%M') backup written: $(du -h "$target" | cut -f1)"
  else
    echo "$(date '+%Y-%m-%d %H:%M') BACKUP FAILED"
    rm -f "$target"
  fi
  find /backups -name "${MONGODB_DB}-*.archive.gz" -mtime +30 -delete
  # Again at about three in the night (the server's clock, UTC+4 for Dubai).
  now=$(date +%s)
  next=$(date -d "tomorrow 23:00" +%s 2>/dev/null || echo $((now + 86400)))
  sleep $((next - now))
done
