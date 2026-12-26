# Changelog

## Unreleased

### Features

- **`build-pkgs.sh --combined --map FILE` builds one package holding the script and the map.** Separate packages have an order to get wrong
  (0.6.2's map needs its script), and a site with one map gains nothing from keeping them apart. The default is still separate packages,
  which never touch a Mac's map; installing the combined one always replaces it. It has its own identifier, `PREFIX.combined`, and a
  version made of the script's and the map's. `mdscraper.sh` is unchanged. 8 tests.

## 0.6.2 (beta)

### Fixes

- **Sound files got only `CT_KIND` with `copytrust.map`.** The script read their codec, duration, sample rate and channels, but the map had
  no line for `CT_DUR` or `CT_AUDIO`, and its `codec` fact is the video codec, which a sound file does not have. The map now fills
  `CT_CODEC`, `CT_DUR` and `CT_AUDIO`; video gets `CT_DUR`, and `CT_AUDIO` when it has sound. `CT_CODEC` stays the video codec for video.
  Entries already archived are not changed. **Install the new script before the new map, on every Mac:** script 0.6.1 does not know
  `main_codec` and would leave `CT_CODEC` empty for video too. The new script with an old map works as before. 17 tests.
- **`mdscraper-map.sh` could suggest `codec=CT_CODEC` and `duration_text=CT_DUR`.** It also matches a field's label, and CopyTrust labels
  these Codec and Duration, so a map made that way would have left sound files without a codec and written durations in another form. The
  new facts are now offered those fields first. 7 tests.

### Features

- Three facts, for any map: `main_codec` (the video codec, or a sound file's own as ffprobe names it, `pcm_s16le`), `duration_hms`
  (`00:01:23.457`) and `audio_summary` (`2 ch, 48 kHz, 24-bit`, with what is known: AAC and MP3 have no bit depth). They are written as
  P5Kit's apps write them; CopyTrust differs only in a sound file's codec (`LPCM`, `AAC`). The other facts are unchanged, so other maps send what they did. The batch's CSV has three more columns, at the end.

## 0.6.1 (beta)

### Fixes

- **Synology `@eaDir` thumbnails were read as media.** A Synology NAS writes thumbnails into `@eaDir` folders under the media's own names and
  extensions, so P5 ran the script on them and they got the values of a thumbnail, or of an unreadable stub. `mdscraper.sh` now skips a path with an
  `@eaDir` folder and sends nothing, not even `source_path`; the log says `SKIP reason="Synology @eaDir folder"`. `mdscraper-batch.sh` leaves the
  folders out of its listing. P5 still archives the files: exclude `@eaDir` in the plan. 3 tests.

### Features

- **`build-pkgs.sh` builds installer packages** for Munki or another Mac management tool: one with the script
  (`/Library/Scripts/mdscraper.sh`, versioned as the script), one with the map and batch tools, the tests and the example maps
  (`/Library/Scripts/mdscraper-tools/`, versioned as the script plus the commits that changed them), and, with `--map FILE`, one with
  that map as `/Library/Scripts/mdscraper.map`, versioned by when it was built. The map is kept out of the script's package so an update
  never replaces a site's map, and it is checked with `--check-map` before anything is built. Scripts are packaged 755, maps 644, all
  root:wheel, without extended attributes, and each package is opened and checked for exactly that. Unsigned by default; `--sign`
  uses mac-release-kit. Copying by hand left room for a wrong mode or owner on one Mac among several, and a map others can write to is
  refused at run time. 20 tests.

## 0.6.0 (beta)

First public version.

- `mdscraper.sh`: facts from ffprobe and ExifTool, sent to the fields a map names. Always exits 0, one time limit for the whole run, special characters
  quoted the way P5 reads them, a log without values.
- `source_path`: an opt-in fact, the full path P5 gave, which may go to `description`.
- `mdscraper-map.sh`: makes a map from an index's own fields, checks one against them, and says which fields an old script sends that the
  index does not have.
- `mdscraper-batch.sh`: times it over a folder and writes a CSV, without P5.
- Maps for CopyTrust's fields and for the three fields of the sample `exiftool.sh`.
