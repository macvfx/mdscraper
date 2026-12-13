# Changelog

## Unreleased

### Features

- **`build-pkgs.sh` builds installer packages** for Munki or another Mac management tool: one with the script
  (`/Library/Scripts/mdscraper.sh`, versioned as the script), one with the map and batch tools, the tests and the example maps
  (`/Library/Scripts/mdscraper-tools/`, versioned as the script plus the commits that changed them), and, with `--map FILE`, one with
  that map as `/Library/Scripts/mdscraper.map`, versioned by when it was built. The map is kept out of the script's package so an update
  never replaces a site's map, and it is checked with `--check-map` before anything is built. Scripts are packaged 755, maps 644, all
  root:wheel, without extended attributes, and each package is opened and checked for exactly that. Unsigned by default; `--sign`
  uses mac-release-kit. Copying by hand left room for a wrong mode or owner on one Mac among several, and a map others can write to is
  refused at run time. 20 tests.

## 0.6.1 (beta)

### Fixes

- **Synology `@eaDir` thumbnails were read as media.** A Synology NAS writes thumbnails into `@eaDir` folders under the media's own names and
  extensions, so P5 ran the script on them and they got the values of a thumbnail, or of an unreadable stub. `mdscraper.sh` now skips a path with an
  `@eaDir` folder and sends nothing, not even `source_path`; the log says `SKIP reason="Synology @eaDir folder"`. `mdscraper-batch.sh` leaves the
  folders out of its listing. P5 still archives the files: exclude `@eaDir` in the plan. 3 tests.

## 0.6.0 (beta)

First public version.

- `mdscraper.sh`: facts from ffprobe and ExifTool, sent to the fields a map names. Always exits 0, one time limit for the whole run, special characters
  quoted the way P5 reads them, a log without values.
- `source_path`: an opt-in fact, the full path P5 gave, which may go to `description`.
- `mdscraper-map.sh`: makes a map from an index's own fields, checks one against them, and says which fields an old script sends that the
  index does not have.
- `mdscraper-batch.sh`: times it over a folder and writes a CSV, without P5.
- Maps for CopyTrust's fields and for the three fields of the sample `exiftool.sh`.
