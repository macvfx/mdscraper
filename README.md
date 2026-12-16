# mdscraper

Reads facts from media files (size, codec, frame rate, timecode, date, camera, reel, audio) and gives them to **Archiware P5** as archive
index metadata. It takes the place of the example [`exiftool.sh`](exiftool/exiftool.sh) as the metadata script of a P5 archive plan.

P5 can run two scripts on each file it archives:

| Step | Script |
|---|---|
| Preview (a picture of the file) | [vid2mos](https://github.com/macvfx/vid2mos) |
| **Metadata (searchable fields)** | **mdscraper**, in place of `exiftool.sh` |

Once a plan has deleted the original, this is the information you search by.

> **Beta.** It has not been tried in a plan that **deletes** after archiving. Start with one that does not, and read the fields back.

## Why not the sample script?

The historical [`exiftool.sh`](exiftool/exiftool.sh) script inspired mdscraper. It reads image size, compressor name and duration with
ExifTool and sends them to three P5 archive index fields. An unchanged copy is preserved in [`exiftool/`](exiftool/) for reference.

| | Sample `exiftool.sh` | mdscraper |
|---|---|---|
| Needs | ExifTool, at one fixed path | P5's own `ffprobe` for video and audio. ExifTool only for photos, and to fill gaps |
| Codec | The encoder's name, or nothing for MXF | The real codec: `ProRes 422 HQ`, `H.264` |
| MXF picture | Can be 1920x1088 | 1920x1080 |
| Fields | Three, written in the script | Any, chosen in a map |
| Nothing found | Sends blanks | Leaves the field out |
| Special characters | Not quoted | Quoted as P5 reads them |
| A slow file | Waits | Stops at 25 seconds and sends what it has |
| What happened | No log | One log line for each file |

## Try it, without P5

```bash
./mdscraper.sh --test --map copytrust "/path/to/a clip.mov"
```

It shows the facts found and exactly what P5 would be given. Nothing is written beside the media.

## Use it in P5

**[SETUP.md](SETUP.md)**: making the map, installing, the plan, replacing an existing `exiftool.sh`, and what to look at when nothing is
stored.

Three things to know first:

1. **It needs a map**: which fact goes to which of *your* index's fields. `mdscraper-map.sh` makes one and checks it. P5 drops a field it
   does not have without a word.
2. **P5 skips the script for a file that arrives with metadata of its own** (measured on 8.0.6), as some apps that submit archive jobs send. A
   description typed in P5's web interface does not stop it.
3. **It must be on every machine that runs the plan's scripts**, owned by root, with its map beside it.

| File | What it is |
|---|---|
| `mdscraper.sh` | The script P5 runs |
| `mdscraper-map.sh` | Makes a map from an index's fields, or checks one. Reads the list of fields only, never entries |
| `mdscraper-batch.sh` | Runs it over a folder: timings and a CSV. No P5, no map needed |
| `build-pkgs.sh` | Installer packages for Munki: the script, the tools, and your map (`--map`) in a package of its own |
| `copytrust.map`, `exiftool-sh.map`, `example.map` | Maps to use or start from |
| `test-mdscraper.sh` | The tests, on generated media and stand-in tools |

## Over a whole folder

To see what your footage has, or how long it would take on your storage:

```bash
./mdscraper-batch.sh --label SAN --limit 300 --out ~/Desktop "/Volumes/SAN/folder"
```

- `--map NAME` times it as P5 would run it; without one it looks for every fact.
- `--sample N` picks at random, after listing every file. `--jobs N` runs several at once. Ctrl-C keeps what is done.
- The results folder has `results.csv` (names and paths: **keep it private**), `summary.txt` and `stats.tsv` (neither has names or paths).
- `--compare DIR DIR` puts earlier runs side by side. Use different files each time: a second read of a file comes from memory.
- Open the CSV as text columns: a file name starting with `=` would be read as a formula.

## What has been tested

- The tests here, on generated media.
- P5 8.0.6 on a Mac: values read back as sent, from P5's web interface and from jobs submitted by an app; `source_path` byte for byte, with
  braces, `$`, brackets and an accent in the name.
- About 1,400 files on a SAN and a NAS, without P5: 87 ms a file on the SAN and 118 ms on the NAS (median), the slowest 0.43 s for 111 GB.

Not tested: a plan that deletes, an archive client other than the P5 server, Linux, P5 versions other than 8.0.6, a note typed in the web interface together with `source_path=description`.

## Good to know

- It always exits 0: P5 throws a file's values away when a script fails.
- It changes no media, contacts no server and holds no password. P5 runs it as root, so a map that others can write to is refused.
- The log, `/var/log/mdscraper-DATE.log`, is kept 30 days. It holds file paths: keep it private.
- `description` is written only by `source_path`, when a map says so. `CT_ASSET`, `CT_XXH64`, `CT_STATE` and `CT_CARD` are never written.
- Dates are the UTC day. `set.dates=local` in a map gives the day where it was shot when the file says its offset, else this Mac's day. A
  camera clock with no time zone is kept as written.
- A make and model that name a Mac are left out: that is where a movie was edited, not a camera.
- A proxy or transcode has its own creation date.

## Licence

[MIT](LICENSE). Archiware P5 is a product of Archiware GmbH; this project is independent and not affiliated with or supported by Archiware. Provided
as is, without warranty: test it on copies before relying on it.
