# Gallery (Cloudora Drive)

A photo view for the phone that stores its backups in your Telegram cloud (the Cloudora channel).

## What it does
* Reads photos and videos with plain file access (Android: DCIM, Pictures, Movies; Windows:
  Pictures, Videos). Hidden folders and Android's trash are skipped. It never changes or deletes
  device files.
* Timeline by day, albums = device folders, filters, search, favorites (stored per account),
  "On this day", viewer with zoom and video playback.
* A cloud tick on an item means it is in the auto-backup ledger. "Back up" on selected items queues
  them into Drive under `Backups/<folder name>`; the same ledger is used by Auto backup, so nothing
  is uploaded twice.
* "Only in the cloud": photos/videos in the Drive index that have no file with the same name and size
  on this device.

## Not included (yet)
* Video thumbnails (videos show a play icon), faces/places/AI search, edit tools, sharing from the
  viewer, a duplicate finder, "free up space" (deleting device photos), shared albums.
* Background backup while the app is closed (Android does not allow ordinary apps to watch folders).
* "Backed up" is what Cloudora recorded, not a live check against Telegram.
* On very large libraries the first scan can take a while (limit 20,000 items).
