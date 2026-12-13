# mdscraper 0.6.1 (beta)

## Fixed: Synology `@eaDir` thumbnails were read as media

A Synology NAS keeps its own thumbnails in `@eaDir` folders, under the media's names and extensions. P5 ran the
metadata script on them, and their index entries got the values of a thumbnail, or of an unreadable stub.

- `mdscraper.sh` now skips any file in an `@eaDir` folder and sends nothing, not even `source_path`. The log says
  `SKIP reason="Synology @eaDir folder"`.
- `mdscraper-batch.sh` leaves those folders out of its listing.

The script cannot stop P5 archiving those files. On a Synology share, also exclude `@eaDir` in the archive plan.

## New: installer packages for Munki

`build-pkgs.sh` makes installer packages, for Munki or another Mac management tool, so every Mac that runs the plan's
scripts gets the same files with the right owner and mode:

```bash
./build-pkgs.sh --map ~/mdscraper.map
```

- `mdscraper-<version>.pkg`: the script, as `/Library/Scripts/mdscraper.sh`. No map, so an update never replaces the
  map a Mac already has.
- `mdscraper-tools-<version>.pkg`: the map and batch tools, the tests and the example maps, in
  `/Library/Scripts/mdscraper-tools/`.
- `mdscraper-map-<version>.pkg`: only with `--map FILE`, for a first deployment or a changed map: that map, as
  `/Library/Scripts/mdscraper.map`. It is checked with `--check-map` before anything is built.

Scripts are packaged mode 755 and maps 644, owned by root:wheel. Each package is opened again and checked. Unsigned by
default, which Munki accepts; `--sign` signs and notarizes with mac-release-kit.

A map can name your index's fields: keep the map package with your own builds, not anywhere public.

Details: [SETUP.md](SETUP.md), "Or as packages, with Munki or another Mac management tool".

## Upgrading from 0.6.0

Replace `mdscraper.sh` on every Mac that runs the plan's scripts, by hand as in [SETUP.md](SETUP.md) or with the script
package. Maps are unchanged. `mdscraper.sh --version` says `mdscraper 0.6.1`.

Still a beta: not tried in a plan that deletes after archiving. Provided as is.
