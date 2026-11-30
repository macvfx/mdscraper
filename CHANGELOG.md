# Changelog

## 0.6.0 (beta)

First public version.

- `mdscraper.sh`: facts from ffprobe and ExifTool, sent to the fields a map names. Always exits 0, one time limit for the whole run, special characters
  quoted the way P5 reads them, a log without values.
- `source_path`: an opt-in fact, the full path P5 gave, which may go to `description`.
- `mdscraper-map.sh`: makes a map from an index's own fields, checks one against them, and says which fields an old script sends that the
  index does not have.
- `mdscraper-batch.sh`: times it over a folder and writes a CSV, without P5.
- Maps for CopyTrust's fields and for the three fields of the sample `exiftool.sh`.
