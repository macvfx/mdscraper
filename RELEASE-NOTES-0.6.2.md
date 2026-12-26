# mdscraper 0.6.2 (beta)

## Fixed: sound files got only `CT_KIND` with `copytrust.map`

The script read a sound file's codec, duration, sample rate and channels, but the map sent none of them. It now fills:

| Field | Sound file | Video |
|---|---|---|
| `CT_CODEC` | the name ffprobe gives it: `pcm_s16le`, `aac` | the video codec, as before |
| `CT_DUR` | `00:01:23.457` | the same (new) |
| `CT_AUDIO` | `2 ch, 48 kHz, 24-bit` | the same when it has sound (new) |

AAC and MP3 have no bit depth, so it is left out. CopyTrust itself writes `LPCM` or `AAC` for a sound file's codec, so a search may
need both. Files already archived are not changed.

## Fixed: `mdscraper-map.sh` could choose the wrong fact for `CT_CODEC` and `CT_DUR`

It could suggest `codec` and `duration_text` for them, because it also matches a field's label. A map it made for an index with CopyTrust's
fields is worth checking: it should say `main_codec=CT_CODEC` and `duration_hms=CT_DUR`.

## New facts, for any map

`main_codec`, `duration_hms` and `audio_summary`: the three values above. The other facts are unchanged, so other maps send what they
did. The batch tool's CSV has three more columns, at the end.

## Upgrading from 0.6.1

1. **Replace `mdscraper.sh` first, on every Mac that runs the plan's scripts.** It works with the map already there.
2. Then replace the map, if you use `copytrust.map`. Script 0.6.1 does not know `main_codec`: with the new map it would leave `CT_CODEC`
   empty for video too. If you added lines of your own, such as `source_path=description`, add them to the new map.
3. **List the sound file extensions in the plan** (`wav`, `aif`, `aiff`, `mp3`, `m4a`). P5 runs the script only for those the plan lists.

`CT_DUR` and `CT_AUDIO` are optional. P5 drops a field the index does not have and keeps the rest.

## Tested

On P5 8.0.6, WAV, AIFF, MP3 and M4A (AAC and Apple Lossless) files, and video with and without sound, were archived and their fields read
back as sent. P5 ran the script on a sound file only once the plan listed its extension. Still a beta: not tried in a plan that deletes after archiving. Provided as is.
