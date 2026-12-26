# Setting up mdscraper in Archiware P5

mdscraper is a metadata script for P5 archive plans, in place of the sample `exiftool.sh`. P5 runs it on each archived file and stores
what it prints in the index's fields.

## What it needs

| | Needed? |
|---|---|
| `mdscraper.sh` | Yes, on each Mac where P5 runs the plan's scripts |
| A **map** (`mdscraper.map`) | Yes: which fact goes to which P5 field. Without one it sends nothing |
| `ffprobe` | For video and audio. **P5's own is used first** (`/usr/local/aw/bin/ffprobe`), then `/usr/local/bin`, Homebrew, MacPorts. Nothing to install |
| ExifTool | **Not for video or audio.** Needed for **photos**; also fills what ffprobe lacks (MXF date, some cameras and reels) when it is there |

ExifTool is found in `/usr/local/bin`, Homebrew or MacPorts. Prefer the official installer: Homebrew's belongs to a user account, and P5 runs scripts
as root.

The `mdscraper-batch.sh` CSV export needs no map and no P5.

## 1. Make the map (on the P5 server)

Copy this folder to the server. These read the **list of fields only, never entries**, so they are safe on a large index.

Index names:

```bash
/usr/local/aw/bin/nsdchat -c ArchiveIndex names
```

What it would suggest:

```bash
bash ~/mdscraper/mdscraper-map.sh Default-Archive --suggest
```

Choose field by field, and write the map:

```bash
bash ~/mdscraper/mdscraper-map.sh Default-Archive --out ~/mdscraper.map
```

Return takes the suggestion, a number or name chooses another, `-` is none, `q` stops. It ends by checking every field against the index.

One map for each index. If the index has CopyTrust's `CT_` fields, `copytrust.map` is already right. Any map can be checked, and should be, because **P5
drops a field it does not have without a word**:

```bash
bash ~/mdscraper/mdscraper-map.sh Default-Archive --check ~/mdscraper/copytrust.map
```

`CT_DUR` (duration) and `CT_AUDIO` (channels, sample rate, bit depth) are optional: an index set up by an older CopyTrust may not have them,
and `--check` then names them. The other fields are still filled. Add the two fields to the index, or remove their lines from the map.
This map needs mdscraper 0.6.2: install the script before the map.

**The path in `description`:** add the line `source_path=description`, for plans driven by P5 Archive Manager API with its
**Tag archived files with their source path** setting off. P5 skips the script for a file that arrives with metadata of its own, which that setting
sends. It should replace a note typed for a job in P5's web interface.

## 2. Install, on every Mac where P5 runs the plan's scripts

```bash
sudo install -o root -g wheel -m 755 ~/mdscraper/mdscraper.sh /Library/Scripts/mdscraper.sh
```

```bash
sudo install -o root -g wheel -m 644 ~/mdscraper.map /Library/Scripts/mdscraper.map
```

The map must have the script's name and sit beside it. For a second index, install the script again under another name, such as
`mdscraper-photo.sh` with `mdscraper-photo.map`. A map that group or everyone can write to is refused.

Check it:

```bash
/Library/Scripts/mdscraper.sh --check-map
```

```bash
/Library/Scripts/mdscraper.sh --test "/Volumes/SAN/folder/a clip.mov"
```

### Or as packages, with Munki or another Mac management tool

Where the Macs are already managed, packages do the same install on each of them and update them the same way. `build-pkgs.sh` makes
them in `./build`:

```bash
./build-pkgs.sh --map ~/mdscraper.map
```

| Package | Installs | Version |
|---|---|---|
| `mdscraper-<version>.pkg` | `/Library/Scripts/mdscraper.sh`, the script P5 runs. No map | the script's `VERSION`, e.g. `0.6.2` |
| `mdscraper-tools-<version>.pkg` | `mdscraper-map.sh`, `mdscraper-batch.sh`, the tests and the example maps in `/Library/Scripts/mdscraper-tools/`, with their own copy of the script | the script's version plus the number of commits that changed these files, e.g. `0.6.2.4` |
| `mdscraper-map-<version>.pkg` | only with `--map FILE`: that map as `/Library/Scripts/mdscraper.map`, beside the script | when it was built, e.g. `2026.1213.1405`, or `--map-version` |

- **The map has a package of its own,** so a new script never touches the map a machine has. Build it with `--map` the first time, and
  again only when the map changes; `--only map --map FILE` builds just that one. Installing it replaces the map that is there.
- The map is checked with `mdscraper.sh --check-map` before anything is built, and packaged mode 644 whatever its mode on your disk.
  Whether the index has its fields can only be checked on the P5 server: run `mdscraper-map.sh INDEX --check` there, as in step 1.
- Every file is copied without extended attributes (no quarantine or provenance flag), scripts mode 755 and maps 644, owned by
  root:wheel. Each package is opened again and checked for exactly that, and a `.sha256.txt` written beside it. It warns when the files
  have uncommitted changes, which the version would not show.
- `--id-prefix` sets the identifiers: `PREFIX`, `PREFIX.tools`, `PREFIX.map` and `PREFIX.combined`, by default `com.github.macvfx.mdscraper`. Keep it the same from
  one version to the next: it is the receipt `pkgutil --pkg-info` reports on each Mac.
- Unsigned packages are fine for Munki, which installs as root with no Gatekeeper check. `--sign` signs and notarizes them with
  mac-release-kit (`MAC_RELEASE_KIT` names its folder), which needs a Developer ID Installer identity in `MAC_PKG_SIGN_IDENTITY`.

The map can name your index's fields: keep the map package with your own builds rather than in a public place. Then `munkiimport`
the packages, for every Mac where P5 runs the plan's scripts, and run `/Library/Scripts/mdscraper.sh --check-map` on one. A package does
not change any P5 plan.

#### One package for the script and the map

When all your Macs use the same map, `--combined` puts both in one installer, so the script and the map always arrive together:

```bash
./build-pkgs.sh --combined --map ~/mdscraper.map
```

It builds only `mdscraper-combined-<version>.pkg`, whose version is the script's followed by the map's (`0.6.2.2026.1225.2253`), so a change
to either is an update. **Installing it always replaces the map on that Mac.** Give a Mac this package or the separate script and map packages,
not both: each keeps its own receipt, and an older one could be reinstalled over a newer one. Keep it private, like the map package.

## 3. Set the plan

In the plan's **User Defined Metadata Import Scripts**: the extensions, the script's path, and a time limit of 60 seconds (its own limit is 25).

**List the sound file extensions too** (`wav`, `aif`, `aiff`, `mp3`, `m4a` and any others you archive), not only the video ones. P5 runs the script
only for the extensions in the plan; other files are archived with no metadata and no line in the log. `mdscraper.sh --extensions` lists all
the types it reads.

On a Synology share, exclude `@eaDir` folders in the plan. They hold the NAS's thumbnails under the media's names and extensions; the
script skips them, but P5 would still archive them.

Archive one or two files. The job report should say `1/1 file metadata loaded`, and `/var/log/mdscraper-DATE.log` on the Mac that ran it what was sent.
Read the fields back in P5: the log says what was sent, not what was stored.

## In place of an existing exiftool.sh

### First: which fields does it send, and does the index have them?

Find its path in the plan, then on the server (copy the script there if it is on a client):

```bash
bash ~/mdscraper/mdscraper-map.sh Default-Archive --script /usr/local/bin/exiftool.sh
```

| It says | Then |
|---|---|
| All are in the index, and they are `user_imagesize`, `user_codec`, `user_duration` | Use `exiftool-sh.map` as it is: the same three fields |
| All are in the index, other names | Make a map with `--out`, choosing those fields |
| Some are NOT in the index | P5 has been dropping them. Choose fields that are there |
| None are in the index | It has stored nothing here. Use `copytrust.map` or make one |

To keep the old three and fill more, start from `exiftool-sh.map`, add lines, and run `--check`.

### Then replace it, either way

**A. Change the plan's script path** to `/Library/Scripts/mdscraper.sh`. Best: the old script stays as it was, and going back is changing the path again.

**B. Keep the plans as they are,** and put mdscraper under the old name. Useful when many plans name the same path. If the old script is
`/usr/local/bin/exiftool.sh`:

```bash
sudo cp -p /usr/local/bin/exiftool.sh /usr/local/bin/exiftool.sh.before-mdscraper
```

```bash
sudo install -o root -g wheel -m 755 ~/mdscraper/mdscraper.sh /usr/local/bin/exiftool.sh
```

```bash
sudo install -o root -g wheel -m 644 ~/mdscraper/exiftool-sh.map /usr/local/bin/exiftool.map
```

The map is `exiftool.map` because the script is called `exiftool.sh`. Do it on every Mac that has the old script: one left
behind goes on running there. Every plan with that path changes at once, **including plans that delete**.

To go back with B:

```bash
sudo install -o root -g wheel -m 755 /usr/local/bin/exiftool.sh.before-mdscraper /usr/local/bin/exiftool.sh
```

### What changes in the values

Entries already in P5 keep what they have. New ones differ:

| Field | exiftool.sh | mdscraper |
|---|---|---|
| Image size | `1920x1080    ` with trailing spaces; an MXF can be `1920x1088` | `1920x1080` |
| Codec | The encoder's name, or nothing for an MXF | The real codec: `ProRes 422 HQ`, `H.264`, `MPEG-2` |
| Duration | `10.00 s` with trailing spaces | `10.00 s` |
| Nothing found | Blank values sent | The field is left out |

A search for an exact codec may need both the old and new words.

## If nothing is stored

1. **`no file metadata loaded` in the job report:** P5 did not run it. The plan's extensions, or the file arrived with metadata of its own
   (CopyTrust always; P5 Archive Manager API while it tags source paths).
2. **No line in `/var/log/mdscraper-DATE.log`:** look on the other Mac; or the path in the plan is wrong, or the script is not executable.
3. **The log says NONE and names the map:** it is not beside the script under the same name, or others can write to it.
4. **The log says `sent=…` but the field is empty:** the index does not have it. Run `--check`.
5. **Photos have no values:** ExifTool is not installed on that Mac.

## Good to know

- It always exits 0: P5 throws a file's values away when a script fails.
- A link is skipped, and so is anything in a Synology `@eaDir` folder (the NAS's thumbnails, under the media's names), with nothing sent.
- An empty file or a type it does not read gets nothing, or only its path when the map sends it.
- `CT_ASSET`, `CT_XXH64`, `CT_STATE` and `CT_CARD` are never written.
- A proxy or transcode has its own creation date as its capture date.
- The log holds file paths: keep it private.
