# mdscraper

mdscraper extracts metadata from media files—including dimensions, codec, frame rate, timecode, date, camera, reel and audio
properties—and sends it to **Archiware P5** as archive index metadata. It takes the place of the example
[`exiftool.sh`](exiftool/exiftool.sh) as the metadata script of a P5 archive plan.

P5 can run two scripts for each file it archives:

| Step | Script |
|---|---|
| Preview (a thumbnail of the file) | [vid2mos](https://github.com/macvfx/vid2mos) |
| **Metadata (searchable fields)** | **mdscraper**, in place of `exiftool.sh` |

The stored metadata lets you search the archive even after the original file has been removed.

## How it compares with the example script

The historical [`exiftool.sh`](exiftool/exiftool.sh) script inspired mdscraper. It reads image size, compressor name and duration with
ExifTool and sends them to three P5 archive index fields. An unchanged copy is preserved in [`exiftool/`](exiftool/) for reference.

| | Sample `exiftool.sh` | mdscraper |
|---|---|---|
| Dependencies | ExifTool at a fixed path | P5's own `ffprobe` for video and audio; ExifTool for photos and missing metadata |
| Codec | Compressor name, which can be missing for MXF | Codec names such as `ProRes 422 HQ` and `H.264` |
| MXF dimensions | May report padded dimensions, such as 1920x1088 | Reports display dimensions, such as 1920x1080 |
| Fields | Three fixed fields | Configurable fields selected through a map |
| Missing metadata | Sends blank values | Omits the field |
| Special characters | No escaping | Escaped for P5 |
| Slow files | No timeout | Default 25-second limit; sends any metadata collected |
| Logging | No log | One log entry per file |

## Try it without P5

```bash
./mdscraper.sh --test --map copytrust "/path/to/a clip.mov"
```

Test mode shows the extracted metadata and the exact output P5 would receive. It does not write files alongside the media.

### What is the `copytrust` map?

[CopyTrust](https://github.com/macvfx/MHL#copytrust) is a macOS app for copying and verifying camera cards and folders, with MHL hash
lists and optional Archiware P5 archiving. Its public documentation and releases are in the MHL repository.

CopyTrust generates its own media metadata and, when enabled, previews for P5. It also adds `CT_*` (CopyTrust) archive index fields,
including media properties such as `CT_FRAME`, `CT_CODEC`, `CT_DUR` and `CT_AUDIO`, plus copy-verification details such as
`CT_ASSET`, `CT_XXH64`, `CT_STATE` and `CT_CARD`.

The `--map copytrust` option uses [`copytrust.map`](copytrust.map) to write media properties into those same index fields for files
archived through other workflows, sound files included. A sound file's `CT_CODEC` is the name ffprobe gives it (`pcm_s16le`, `aac`);
CopyTrust itself writes `LPCM` or `AAC`, so a search may need both. The map does not recreate CopyTrust's
verification evidence or write its asset, hash, state or card fields.
For archives submitted by CopyTrust, use a P5 plan without its own preview or metadata scripts, since CopyTrust supplies these itself.
See the [CopyTrust User Guide](https://github.com/macvfx/MHL/blob/main/copytrust/CopyTrust_UserGuide.md) for P5 setup and field definitions.

## Use it in P5

See **[SETUP.md](SETUP.md)** for mapping fields, installing the scripts, configuring an archive plan, replacing an existing
`exiftool.sh` and troubleshooting missing metadata.

Three things to know first:

1. **A map is required.** It connects each metadata value to a field in your archive index. `mdscraper-map.sh` creates and validates
   maps. P5 silently ignores fields that do not exist in the index.
2. **P5 skips the script when a submitted file already includes metadata**, as some archive apps provide (observed on P5 8.0.6).
   A description entered in P5's web interface does not prevent the script from running.
3. **Install the script on every machine that runs the plan's scripts**, owned by root, with its map in the same directory.

| File | Purpose |
|---|---|
| `mdscraper.sh` | The script P5 runs |
| `mdscraper-map.sh` | Creates or validates a field map; reads field definitions, not archive entries |
| `mdscraper-batch.sh` | Processes a folder and exports timings and metadata to CSV; no P5 or map required |
| `build-pkgs.sh` | Builds separate installer packages for the script, tools and an optional map (`--map`), or one package of the script and map (`--combined`), suitable for Munki |
| `copytrust.map`, `exiftool-sh.map`, `example.map` | Ready-to-use maps and a template |
| `test-mdscraper.sh` | Tests using generated media and simulated tools |

## Process a folder

To inspect metadata across a folder and measure processing times on your storage:

```bash
./mdscraper-batch.sh --label SAN --limit 300 --out ~/Desktop "/Volumes/SAN/folder"
```

- `--map NAME` measures processing with the same field selection used by P5. Without a map, it extracts all supported metadata.
- `--sample N` selects a random sample after listing all files. `--jobs N` processes files in parallel. Ctrl-C stops the run and keeps completed results.
- Results include `results.csv` (contains file names and paths: **keep it private**), plus `summary.txt` and `stats.tsv` (neither contains file names or paths).
- `--compare DIR DIR` compares previous runs. For storage timing comparisons, use different files in each run: repeated reads may be served from cache.
- When importing the CSV into a spreadsheet, set columns to text so file names beginning with `=` are not interpreted as formulas.

## What has been tested

- Automated tests using generated media and simulated tools.
- P5 8.0.6 on macOS: metadata was read back correctly after archiving through P5's web interface and through app-submitted jobs.
  `source_path` matched byte for byte, including braces, `$`, brackets and accented characters.
- P5 8.0.6 with 0.6.2 and `copytrust.map`: codec, duration and audio were read back as sent for WAV, AIFF, MP3 and M4A (AAC and Apple Lossless),
  and for video with and without sound. A field the index does not have was dropped and the rest kept. Other sound formats have not been
  archived in P5. The script ran on a sound file only once the plan listed its extension.
- About 1,400 files on SAN and NAS storage, without P5: median processing times were 87 ms per file on the SAN and 118 ms on the NAS.
  The slowest file took 0.43 seconds and was 111 GB.

Not yet tested: running the script on an archive client separate from the P5 server; Linux; P5 versions other than 8.0.6; or combining
a description entered in the web interface with `source_path=description`.

## Good to know

- During metadata extraction, the script returns exit status 0 because P5 discards metadata when a script reports failure.
- The script does not modify media, contact servers or store passwords. Because P5 runs it as root, it rejects maps writable by other users.
- By default, logs are written to `/var/log/mdscraper-DATE.log` and retained for 30 days. They contain file paths: keep them private.
- The `description` field is written only when the map assigns `source_path` to it. `CT_ASSET`, `CT_XXH64`, `CT_STATE` and `CT_CARD` are never written.
- Dates use UTC by default. With `set.dates=local`, the script uses the date at the file's recorded time zone offset, or this Mac's local
  date if no local offset is available. Camera timestamps without a time zone are preserved as recorded.
- Make and model values that identify a Mac are omitted because they describe the editing computer rather than the camera.
- Proxies and transcodes may carry their own creation dates rather than the original recording date.

## Licence

[MIT](LICENSE). Archiware P5 is a product of Archiware GmbH; this project is independent and not affiliated with or supported by Archiware. Provided
as is, without warranty: test it on copies before relying on it.
