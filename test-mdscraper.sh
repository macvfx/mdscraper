#!/bin/bash
# Tests for mdscraper.sh, mdscraper-batch.sh and mdscraper-map.sh, with generated media and stand-in tools. Needs ffmpeg
# and exiftool for the media cases (skipped without), tclsh to parse the output the way P5 does.
# Touches nothing outside its own temporary folder, and no P5 server.
HERE=$(cd -- "$(dirname -- "$0")" && pwd); S="$HERE/mdscraper.sh"
T=$(mktemp -d /private/tmp/mdscraper-test.XXXXXX) || exit 1
trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { if [ "$2" = "$3" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL $1"; echo "   expected: $3"; echo "   got:      $2"; fi; }
has() { case "$2" in *"$3"*) pass=$((pass+1));; *) fail=$((fail+1)); echo "FAIL $1"; echo "   missing: $3"; echo "   in:      $2";; esac; }
hasnt() { case "$2" in *"$3"*) fail=$((fail+1)); echo "FAIL $1 (found: $3)";; *) pass=$((pass+1));; esac; }
L="$T/log"; mkdir "$L" "$T/m"
run() { env -i TZ=America/Vancouver HOME="$T" PATH=/usr/bin:/bin MDSCRAPER_LOGDIR="$L" "$@"; }
lastlog() { tail -1 "$L"/mdscraper-*.log 2>/dev/null; }
FF=""; for c in /opt/local/bin/ffmpeg /opt/homebrew/bin/ffmpeg /usr/local/bin/ffmpeg; do [ -x $c ] && { FF=$c; break; }; done
ET=""; for c in /usr/local/bin/exiftool /opt/homebrew/bin/exiftool /opt/local/bin/exiftool; do [ -x $c ] && { ET=$c; break; }; done
PR=""; for c in /usr/local/aw/bin/ffprobe /opt/local/bin/ffprobe /opt/homebrew/bin/ffprobe /usr/local/bin/ffprobe; do [ -x $c ] && { PR=$c; break; }; done

printf 'frame_size=user_fs\ncodec=user_codec\nfps=user_fps\nduration_s=user_dur\nstart_tc=user_tc\ncapture_date=user_date\ncamera=user_cam\nkind=user_kind\naudio_codec=user_ac\nchannels=user_ch\n' > "$T/all.map"
printf 'frame_size=user_fs\n' > "$T/one.map"; chmod 644 "$T"/*.map

# --- media
if [ -n "$FF" ] && [ -n "$PR" ]; then
    cd "$T/m" || exit 1
    "$FF" -v error -y -f lavfi -i testsrc=s=1920x1080:r=24000/1001:d=1 -f lavfi -i sine=d=1 -c:v prores_ks -profile:v 3 -c:a pcm_s16le -timecode 01:00:00:00 -metadata creation_time=2026-03-04T23:30:00Z "pro res.mov"
    "$FF" -v error -y -f lavfi -i testsrc=s=1920x1080:r=25:d=1 -c:v mpeg2video -f mxf x.mxf
    "$FF" -v error -y -f lavfi -i testsrc=s=640x360:r=30000/1001:d=1 -c:v mpeg4 -movflags use_metadata_tags -metadata com.apple.quicktime.make='Brand {X}' -metadata com.apple.quicktime.model='C\1 } "q" $z [a]' -metadata com.apple.quicktime.creationdate='2026-03-04T20:30:00-0800' tags.mov
    "$FF" -v error -y -f lavfi -i sine=d=1 a.wav
    "$FF" -v error -y -f lavfi -i testsrc=s=720x480:r=30000/1001:d=2 -c:v mpeg2video -f mpeg2video raw.m2v
    for mm in MacPro6,1 iMac12,2 Mac14,2 MacBookPro18,1 iPhone12,1 Macro7; do
        "$FF" -v error -y -i tags.mov -c copy -map_metadata -1 -movflags use_metadata_tags -metadata com.apple.quicktime.make=Apple -metadata com.apple.quicktime.model="$mm" "mm $mm.mov"
        o=$(run /bin/bash "$S" --map "$T/all.map" "$T/m/mm $mm.mov")
        case $mm in iPhone*|Macro*) has "$mm is a camera" "$o" "user_cam {Apple $mm}";; *) hasnt "$mm is not a camera" "$o" user_cam; has "$mm: the rest is kept" "$o" 'user_fs {640x360}';; esac
    done
    o=$(run /bin/bash "$S" --map "$T/all.map" "$T/m/raw.m2v"); has "m2v codec" "$o" 'user_codec {MPEG-2}'; has "m2v rate, not 25" "$o" 'user_fps {29.97}'; hasnt "m2v has no duration" "$o" user_dur
    # Sound files with copytrust.map: the values P5Kit writes. The codec name is ffprobe's own.
    snd() { local o="$1"; shift; "$FF" -v error -y -f lavfi -i sine=d=2.5:r=48000 "$@" "$o"; }
    ct() { run /bin/bash "$S" --map copytrust "$T/m/$1"; }
    snd c16.wav -ac 2 -c:a pcm_s16le; ok "WAV" "$(ct c16.wav)" 'CT_KIND {audio} CT_CODEC {pcm_s16le} CT_DUR {00:00:02.500} CT_AUDIO {2 ch, 48 kHz, 16-bit}'
    snd c24.aiff -ac 1 -ar 44100 -c:a pcm_s24be; ok "AIFF" "$(ct c24.aiff)" 'CT_KIND {audio} CT_CODEC {pcm_s24be} CT_DUR {00:00:02.500} CT_AUDIO {1 ch, 44.1 kHz, 24-bit}'
    snd c.m4a -ac 2 -c:a aac; ok "M4A has no bit depth" "$(ct c.m4a)" 'CT_KIND {audio} CT_CODEC {aac} CT_DUR {00:00:02.500} CT_AUDIO {2 ch, 48 kHz}'
    snd c.mp3 -ac 2 -c:a libmp3lame 2>/dev/null
    if [ -s c.mp3 ]; then o=$(ct c.mp3); has "MP3 codec" "$o" 'CT_CODEC {mp3} CT_DUR {00:00:02.'; has "MP3 has no bit depth" "$o" 'CT_AUDIO {2 ch, 48 kHz}'; else echo "SKIP MP3: ffmpeg has no encoder"; fi
    o=$(ct "pro res.mov"); has "video with sound keeps the video codec" "$o" 'CT_CODEC {ProRes 422 HQ}'; has "...with duration" "$o" 'CT_DUR {00:00:01.'; has "...and audio" "$o" 'CT_AUDIO {1 ch, 44.1 kHz, 16-bit}'
    o=$(ct tags.mov); has "silent video has a duration" "$o" 'CT_DUR {00:00:01.'; hasnt "...and no CT_AUDIO" "$o" CT_AUDIO; hasnt "raw stream has no CT_DUR" "$(ct raw.m2v)" CT_DUR
    o=$(run /bin/bash "$S" --map "$T/all.map" "$T/m/c16.wav"); has "other maps keep their audio codec" "$o" 'user_ac {LPCM}'; hasnt "...and codec stays video only" "$o" user_codec
    printf 'duration_hms=user_d\naudio_summary=user_a\nmain_codec=user_c\n' > "$T/hms.map"; chmod 644 "$T/hms.map"
    while IFS='|' read -r d ch sr bits want; do   # a stand-in ffprobe, for values that are slow to make as files
        printf '#!/bin/bash\ncat <<X\nstreams.stream.0.codec_type="audio"\nstreams.stream.0.codec_name="unknown"\nstreams.stream.0.channels=%s\nstreams.stream.0.sample_rate="%s"\nstreams.stream.0.bits_per_sample=%s\nformat.duration="%s"\nX\n' "$ch" "$sr" "$bits" "$d" > "$T/fakeprobe"; chmod 755 "$T/fakeprobe"
        ok "duration $d, $ch ch, $sr Hz, $bits bits" "$(run MDSCRAPER_FFPROBE="$T/fakeprobe" /bin/bash "$S" --map "$T/hms.map" "$T/m/c16.wav")" "$want"
    done <<'E'
5025.0634|6|96000|24|user_d {01:23:45.063} user_a {6 ch, 96 kHz, 24-bit}
59.9996|0|22050|0|user_d {00:01:00.000} user_a {22.1 kHz}
360000|1|0|16|user_d {100:00:00.000} user_a {1 ch, 16-bit}
N/A|0|0|0|
E
    "$FF" -v error -y -f lavfi -i testsrc=s=640x480:d=1 -frames:v 1 s.jpg
    "$FF" -v error -y -f lavfi -i sine=d=1 -i s.jpg -map 0 -map 1 -c:a aac -c:v mjpeg -disposition:v attached_pic art.m4a 2>/dev/null
    cp "pro res.mov" "é 日本 100%d.MOV"
    o=$(run /bin/bash "$S" --map "$T/all.map" "$T/m/pro res.mov"); has "prores codec by profile" "$o" 'user_codec {ProRes 422 HQ}'
    has "fps rounded" "$o" 'user_fps {23.976}'; has "timecode" "$o" 'user_tc {01:00:00:00}'; has "date" "$o" 'user_date {2026-03-04}'
    has "audio" "$o" 'user_ac {LPCM} user_ch {1}'; hasnt "no padding" "$o" ' }'
    has "log line" "$(lastlog)" 'OK ('; has "log names fields" "$(lastlog)" 'sent=user_fs,'; hasnt "log has no values" "$(lastlog)" 'ProRes'
    o=$(run /bin/bash "$S" --map "$T/all.map" "$T/m/x.mxf"); has "mxf size" "$o" 'user_fs {1920x1080}'; has "mxf codec" "$o" 'user_codec {MPEG-2}'; hasnt "mxf writer is not a camera" "$o" 'user_cam'
    o=$(run /bin/bash "$S" --map "$T/all.map" "$T/m/é 日本 100%d.MOV"); has "name with accents and %d" "$o" 'ProRes 422 HQ'
    o=$(run /bin/bash "$S" --map "$T/all.map" "$T/m/tags.mov"); has "UTC by default" "$o" 'user_date {2026-03-05}'
    has "the day where it was shot" "$(run MDSCRAPER_DATES=local /bin/bash "$S" --map "$T/all.map" "$T/m/tags.mov")" 'user_date {2026-03-04}'
    "$FF" -v error -y -i tags.mov -c copy -map_metadata -1 -metadata creation_time=2026-02-24T03:43:00Z eve.mov
    has "UTC time kept" "$(run /bin/bash "$S" --map "$T/all.map" "$T/m/eve.mov")" 'user_date {2026-02-24}'
    has "local: this Mac's day" "$(run MDSCRAPER_DATES=local /bin/bash "$S" --map "$T/all.map" "$T/m/eve.mov")" 'user_date {2026-02-23}'
    has "UTC time east of it" "$(run TZ=Asia/Tokyo MDSCRAPER_DATES=local MDSCRAPER_LOGDIR="$T" /bin/bash "$S" --map "$T/all.map" "$T/m/eve.mov")" 'user_date {2026-02-24}'
    printf 'capture_date=user_date\nset.dates=local\n' > "$T/loc.map"; chmod 644 "$T/loc.map"
    has "local from the map" "$(run /bin/bash "$S" --map "$T/loc.map" "$T/m/eve.mov")" 'user_date {2026-02-23}'
    "$FF" -v error -y -i tags.mov -c copy -map_metadata -1 -metadata creation_time=1970-01-01T00:00:00Z zero.mov
    hasnt "zero clock" "$(run /bin/bash "$S" --map "$T/all.map" "$T/m/zero.mov")" 'user_date'
    if command -v tclsh >/dev/null; then
        printf '%s' "$o" > "$T/o"; r=$(printf 'set s [read [open %s]]\nfconfigure stdout -encoding utf-8\nputs [dict get $s user_cam]\n' "$T/o" | tclsh 2>&1)
        ok "special characters survive Tcl" "$r" 'Brand {X} C\1 } "q" $z [a]'
    fi
    o=$(run /bin/bash "$S" --map "$T/all.map" "$T/m/a.wav"); has "audio kind" "$o" 'user_kind {audio}'; hasnt "audio has no frame size" "$o" 'user_fs'
    [ -s art.m4a ] && { o=$(run /bin/bash "$S" --map "$T/all.map" "$T/m/art.m4a"); has "cover art is not video" "$o" 'user_kind {audio}'; }
    if [ -n "$ET" ]; then
        "$ET" -q -overwrite_original -Make=Sony -Model='SONY A7' -DateTimeOriginal='2026:03:04 23:59:00' s.jpg
        o=$(run /bin/bash "$S" --map "$T/all.map" "$T/m/s.jpg"); has "still" "$o" 'user_fs {640x480}'; has "camera clock date kept" "$o" 'user_date {2026-03-04}'; has "make not repeated" "$o" 'user_cam {SONY A7}'
        has "still without ffprobe" "$(run MDSCRAPER_FFPROBE=/nope /bin/bash "$S" --map "$T/all.map" "$T/m/s.jpg")" '640x480'
    else echo "SKIP stills: no exiftool"; fi
    o=$(run MDSCRAPER_EXIFTOOL=/nope /bin/bash "$S" --map "$T/all.map" "$T/m/x.mxf"); has "video without exiftool" "$o" '1920x1080'
    run /bin/bash "$S" --map "$T/all.map" --test "$T/m/a.wav" >/dev/null 2>&1; ok "--test leaves the log alone" "$(grep -c 'a.wav' "$L"/*.log)" 1
else echo "SKIP media cases: no ffmpeg or ffprobe"; fi

# --- failure is never an error to P5, and never noise on standard output
cd "$T" || exit 1
echo junk > "$T/m/bad.mov"; : > "$T/m/empty.mov"; echo t > "$T/m/n.txt"; ln -s bad.mov "$T/m/link.mov"
for f in bad.mov empty.mov n.txt link.mov nothere.mov; do
    o=$(run /bin/bash "$S" --map "$T/all.map" "$T/m/$f" 2>"$T/err"); ok "exit 0: $f" "$?" 0; ok "silent: $f" "$o$(cat "$T/err")" ""
done
mkdir "$T/m/@eaDir"; cp "$T/m/bad.mov" "$T/m/@eaDir/bad.mov"; printf 'kind=user_kind\nsource_path=description\n' > "$T/ea.map"; chmod 644 "$T/ea.map"
o=$(run /bin/bash "$S" --map "$T/ea.map" "$T/m/@eaDir/bad.mov" 2>"$T/err"); ok "@eaDir: exit 0, nothing sent, not even the path" "$?$o$(cat "$T/err")" 0
has "@eaDir is logged as a skip" "$(lastlog)" 'SKIP reason="Synology @eaDir folder"'
o=$(run /bin/bash "$S" 2>&1); ok "no arguments" "$?$o" 0
o=$(run /bin/bash "$S" --map "$T/none.map" "$T/m/bad.mov" 2>&1); ok "no map" "$?$o" 0; has "no map is logged" "$(lastlog)" "no readable map"
o=$(run MDSCRAPER_FFPROBE=/nope /bin/bash "$S" --map "$T/all.map" "$T/m/bad.mov" 2>&1); ok "no ffprobe" "$?$o" 0; has "no ffprobe is logged" "$(lastlog)" "ffprobe not found"

# --- a tool that never returns
printf '#!/bin/bash\nexec sleep 30\n' > "$T/slow"; chmod 755 "$T/slow"
s=$SECONDS; o=$(run MDSCRAPER_FFPROBE="$T/slow" MDSCRAPER_EXIFTOOL=/nope MDSCRAPER_LIMIT=1 /bin/bash "$S" --map "$T/all.map" "$T/m/bad.mov" 2>&1); rc=$?
ok "stopped at the limit, quietly" "$rc$o" 0; [ $((SECONDS-s)) -le 4 ]; ok "stopped in time" $? 0; has "limit is logged" "$(lastlog)" "ffprobe stopped at the 1s limit"

# ffprobe answers after 3s of 5, then ExifTool stalls: the rest of the limit is 2s, not a new 5.
printf '#!/bin/bash\nsleep 3\nprintf "streams.stream.0.codec_type=\\"video\\"\\nstreams.stream.0.codec_name=\\"h264\\"\\n"\n' > "$T/late"; chmod 755 "$T/late"
s=$SECONDS; o=$(run MDSCRAPER_FFPROBE="$T/late" MDSCRAPER_EXIFTOOL="$T/slow" MDSCRAPER_LIMIT=5 /bin/bash "$S" --map "$T/all.map" "$T/m/bad.mov" 2>&1); t=$((SECONDS-s))
[ $t -ge 4 ] && [ $t -le 6 ]; ok "one limit for both tools (took ${t}s of 5)" $? 0; has "late ffprobe is kept" "$o" 'user_codec {H.264}'
if [ -s "$T/m/x.mxf" ]; then
    s=$SECONDS; o=$(run MDSCRAPER_EXIFTOOL="$T/slow" MDSCRAPER_LIMIT=2 /bin/bash "$S" --map "$T/all.map" "$T/m/x.mxf" 2>&1)
    has "exiftool stalls, ffprobe's values are still sent" "$o" 'user_codec {MPEG-2}'; has "and it is logged" "$(lastlog)" "exiftool stopped at the 2s limit"
    [ $((SECONDS-s)) -le 4 ]; ok "in time" $? 0
fi
printf '#!/bin/bash\nsleep 2\nexec sleep 30\n' > "$T/slow2"; chmod 755 "$T/slow2"; printf 'kind=user_k\nset.limit=2\n' > "$T/lim.map"; chmod 644 "$T/lim.map"
s=$SECONDS; run MDSCRAPER_FFPROBE="$T/slow2" MDSCRAPER_EXIFTOOL="$T/slow2" /bin/bash "$S" --map "$T/lim.map" "$T/m/bad.mov" >/dev/null 2>&1; [ $((SECONDS-s)) -le 4 ]; ok "limit from the map" $? 0

# --- maps
m() { printf "$1" > "$T/t.map"; chmod "${2:-644}" "$T/t.map"; run /bin/bash "$S" --check-map "$T/t.map"; }
has "unknown fact" "$(m 'nope=user_x\nkind=user_k\n')" "unknown fact 'nope'"
has "protected field" "$(m 'kind=CT_STATE\ncodec=user_c\n')" "never written from a file"
has "bad field name" "$(m 'kind=user x;rm\ncodec=user_c\n')" "not a P5 field name"
has "field twice" "$(m 'kind=user_k\ncodec=user_k\n')" "used twice"
has "bad dates setting" "$(m 'kind=user_k\nset.dates=mars\n')" "set.dates is local or utc"
has "twins" "$(m 'kind=k\ncodec=user_k\n')" "both k and user_k"
has "empty map" "$(m '# nothing\nkind=\n')" "names no fields"
has "writable map refused" "$(m 'kind=user_k\n' 666)" "writable by group or everyone"
has "group-writable map refused" "$(m 'kind=user_k\n' 664)" "writable by group or everyone"
printf 'kind=user_k\r\ncodec=user_c' > "$T/t.map"; chmod 644 "$T/t.map"; has "CRLF and no last newline" "$(run /bin/bash "$S" --check-map "$T/t.map")" "codec -> user_c"
touch "$T/pwned.no"; printf 'kind=$(rm %s)\ncodec=user_c\n' "$T/pwned.no" > "$T/t.map"; run /bin/bash "$S" --check-map "$T/t.map" >/dev/null; [ -e "$T/pwned.no" ]; ok "a map is never run" $? 0
mkdir "$T/bin"; cp "$S" "$T/bin/mdscraper-video.sh"; cp "$T/one.map" "$T/bin/mdscraper-video.map"; has "map chosen by the script's name" "$(run /bin/bash "$T/bin/mdscraper-video.sh" --check-map)" "frame_size -> user_fs"
for mp in copytrust exiftool-sh example; do run /bin/bash "$S" --check-map $mp >/dev/null; ok "shipped map $mp" $? 0; done

# --- source_path
printf 'kind=user_kind\nsource_path=description\n' > "$T/path.map"; chmod 644 "$T/path.map"; mkdir "$T/p"; printf x > "$T/p/a doc.pdf"; : > "$T/p/empty.mov"; ln -s "a doc.pdf" "$T/p/l.pdf"
for n in 'it'"'"'s {odd} $x [y] "q" \z;#.pdf' 'é 日本 100%d *.pdf' ' two  spaces .pdf' '-n.pdf' $'nl\nx.pdf' ; do printf x > "$T/p/$n" 2>/dev/null; done
run /bin/bash "$S" --check-map "$T/path.map" >/dev/null; ok "source_path may go to description" $? 0
has "no other fact may" "$(m 'kind=description\ncodec=user_c\n')" "never written from a file"; has "nor source_path to another protected field" "$(m 'source_path=CT_STATE\ncodec=user_c\n')" "never written from a file"
ok "path of a file that is not media" "$(run /bin/bash "$S" --map "$T/path.map" "$T/p/a doc.pdf")" "description {$T/p/a doc.pdf}"
ok "path of an empty file" "$(run /bin/bash "$S" --map "$T/path.map" "$T/p/empty.mov")" "description {$T/p/empty.mov}"; has "the log says why nothing else" "$(lastlog)" 'reason="empty file"'
ok "not for a link" "$(run /bin/bash "$S" --map "$T/path.map" "$T/p/l.pdf")" ""
ok "off unless mapped" "$(run /bin/bash "$S" --map "$T/all.map" "$T/p/a doc.pdf")" ""; has "still a skip then" "$(lastlog)" 'SKIP reason="not a media file type"'
if command -v tclsh >/dev/null; then for n in 'it'"'"'s {odd} $x [y] "q" \z;#.pdf' 'é 日本 100%d *.pdf' ' two  spaces .pdf' '-n.pdf'; do
    run /bin/bash "$S" --map "$T/path.map" "$T/p/$n" > "$T/o.tcl"; printf '%s' "$T/p/$n" > "$T/o.want"
    ok "P5 reads back the exact path: $n" "$(echo 'fconfigure stdin -encoding utf-8; set f [open [lindex $argv 0]]; fconfigure $f -encoding utf-8; set d [read $f]; set g [open [lindex $argv 1]]; fconfigure $g -encoding utf-8; puts [expr {[dict get $d description] eq [read $g]}]' > "$T/o.t"; tclsh "$T/o.t" "$T/o.tcl" "$T/o.want")" 1; done; fi
ok "a path with a line break is not sent" "$(run /bin/bash "$S" --map "$T/path.map" "$T/p/"$'nl\nx.pdf')" ""
[ -s "$T/m/pro res.mov" ] && { o=$(run /bin/bash "$S" --map "$T/path.map" "$T/m/pro res.mov"); ok "with the facts for media" "$o" "user_kind {video} description {$T/m/pro res.mov}"; }
hasnt "not among the facts the batch asks for" "$(run /bin/bash "$S" --facts)" source_path

# --- the map helper, against a stand-in with a mix of fields
MP="$HERE/mdscraper-map.sh"; mkdir "$T/mh"
cat > "$T/mh/fields" <<'E'
description Description
user_proappsimagetiffresolutionunit Resolution Unit
user_comappleproappsstudioangle Camera Angle
user_imagesize Image Size
user_codec Codec
user_duration Duration
user_a Frame Rate
CT_CODEC Codec
CT_STATE CT State
num Width
E
cat > "$T/mh/nsd" <<'E'
#!/bin/bash
echo "$*" >> "${0%/*}/calls"; F="${0%/*}/fields"
case "$4" in keys) awk '{print $1}' "$F" | tr '\n' ' ';; keyget) awk -v k="$5" '$1==k{l=$0; sub(/^[^ ]+ +/,"",l); print "type " (k=="num"?"N":"C") " nocase 1 aname {" l "} comment {}"}' "$F";; *) exit 1;; esac
E
chmod 755 "$T/mh/nsd"; mapper() { P5_NSDCHAT="$T/mh/nsd" /bin/bash "$MP" Idx "$@" 2>&1; }
o=$(mapper --suggest); has "suggests by name" "$o" "frame_size=user_imagesize"; has "CopyTrust's field before another" "$o" "main_codec=CT_CODEC"; has "by label" "$o" "fps=user_a"; has "duration is text" "$o" "duration_text=user_duration"
# CopyTrust's fields as CopyTrust labels them: a plain fact must not take one by its label.
cp "$T/mh/fields" "$T/mh/fields.all"; printf 'CT_CODEC Codec\nCT_DUR Duration\nCT_AUDIO Audio\nCT_KIND Media Kind\n' > "$T/mh/fields"; o=$(mapper --suggest)
for l in main_codec=CT_CODEC duration_hms=CT_DUR audio_summary=CT_AUDIO "# codec=" "# duration_text="; do ok "CopyTrust index suggests $l" "$(grep -cxF "$l" <<< "$o")" 1; done
o=$(mapper --check "$HERE/copytrust.map"); has "a missing optional field is named" "$o" "start_tc -> CT_TC: NOT in index"; has "...the others pass" "$o" "duration_hms -> CT_DUR (Duration)"
mv "$T/mh/fields.all" "$T/mh/fields"; o=$(mapper --suggest)
hasnt "a resolution unit is not a size" "$o" resolutionunit; hasnt "a camera angle is not a camera" "$o" studioangle; hasnt "no number field for a guess" "$o" "=num"; has "the path is off" "$o" "# source_path=description"
o=$(yes '' | head -30 | P5_NSDCHAT="$T/mh/nsd" /bin/bash "$MP" Idx --out "$T/mh/b.map" 2>&1); has "Return all the way writes a checked map" "$o" "OK: every field is in index Idx"; ok "readable, not writable by others" "$(stat -f %Lp "$T/mh/b.map")" 644; has "no path by default" "x$(grep -c source_path "$T/mh/b.map")" x0
run /bin/bash "$S" --check-map "$T/mh/b.map" >/dev/null; ok "mdscraper accepts it" $? 0
o=$(mapper --out "$T/mh/b.map"); has "never overwrites" "$o" "give a new file"
o=$(printf -- '-\n-\n-\n99\nzz\ndescription\nCT_STATE\n5\n-\n\n\n5\n-\n\n\n\n\n\n\n\n\n\n\n\n\ny\n' | P5_NSDCHAT="$T/mh/nsd" /bin/bash "$MP" Idx --out "$T/mh/c.map" 2>&1); has "a wrong number is asked again" "$o" "No such number"; has "a wrong name too" "$o" "No such field"; has "description is not for a fact" "$o" "description is never written"; has "CT_STATE neither" "$o" "CT_STATE is never written"; has "a number picks" "$(cat "$T/mh/c.map")" "kind=user_codec"; has "a field is used once" "$o" "user_codec is already used"; has "the path on request" "$(cat "$T/mh/c.map")" "source_path=description"
printf 'q\n' | P5_NSDCHAT="$T/mh/nsd" /bin/bash "$MP" Idx --out "$T/mh/d.map" >/dev/null 2>&1; [ ! -e "$T/mh/d.map" ]; ok "q writes nothing" $? 0
P5_NSDCHAT="$T/mh/nsd" /bin/bash "$MP" Idx --out "$T/mh/e.map" </dev/null >/dev/null 2>&1; [ ! -e "$T/mh/e.map" ]; ok "no answers writes nothing" $? 0
printf 'codec=user_codec\nfps=user_nope\nkind=imagesize\nreel=num\n' > "$T/mh/bad.map"; chmod 644 "$T/mh/bad.map"; o=$(mapper --check "$T/mh/bad.map"); ok "a wrong map fails" $? 1; has "names the missing field" "$o" "fps -> user_nope: NOT in index"; has "offers the user_ name" "$o" "did you mean that?"; has "text in a number field" "$o" "reel -> num: a number field"
o=$(mapper --check "$HERE/exiftool-sh.map"); ok "exiftool-sh.map fits there" $? 0
printf '#!/bin/sh\n# echo "user_old {x}"\necho "user_imagesize {$a} user_codec {$b} nope {$c}"\n' > "$T/mh/old.sh"; o=$(mapper --script "$T/mh/old.sh"); ok "an old script with a field that is not there" $? 1; has "its fields are found" "$o" "user_imagesize"; has "the missing one is named" "$o" "nope                     NOT in this index"; hasnt "comments are not read" "$o" user_old
hasnt "never exports entries" "$(cat "$T/mh/calls")" inventory; ok "only reads fields" "$(awk '{print $4}' "$T/mh/calls" | sort -u | tr '\n' ' ')" "keyget keys "
# --- in an old script's place: a copy under its name, with a map of that name beside it
mkdir "$T/old"; cp "$S" "$T/old/exiftool.sh"; cp "$HERE/exiftool-sh.map" "$T/old/exiftool.map"; chmod 644 "$T/old/exiftool.map"
[ -s "$T/m/pro res.mov" ] && has "works under the old script's name" "$(run /bin/bash "$T/old/exiftool.sh" "$T/m/pro res.mov")" "user_imagesize {1920x1080} user_codec {ProRes 422 HQ} user_duration {1.00 s}"

# --- the batch
B="$HERE/mdscraper-batch.sh"; O="$T/out"; mkdir "$O" "$T/b" "$T/b/sub, \"x\"" "$T/b/.hidden"
for i in 1 2 3 4 5 6; do echo "junk $i" > "$T/b/f $i.mov"; done
echo j > "$T/b/sub, \"x\"/=q,\"r\".MXF"; echo j > "$T/b/.hidden/no.mov"; echo j > "$T/b/._f 1.mov"; echo j > "$T/b/n.txt"; mkdir "$T/b/@eaDir"; echo j > "$T/b/@eaDir/thumb.mov"; : > "$T/b/e.wav"; ln -s "f 1.mov" "$T/b/l.mov"
[ -s "$T/m/a.wav" ] && cp "$T/m/a.wav" "$T/b/a.wav"
before=$(cd "$T/b" && find . -exec stat -f '%N %z %m' {} + | sort | md5)
batch() { /bin/bash "$B" --out "$O" "$@" 2>"$T/berr"; }
res() { ls -d "$O"/mdscraper-"$1"-* | tail -1; }
want=8; [ -s "$T/b/a.wav" ] && want=9
o=$(batch --label one "$T/b"); has "batch finds media, not hidden, @eaDir, links or other files" "$o" "found        $want media files"
D1=$(res one); ok "one row a file" "$(($(python3 -I -c 'import csv,sys; print(len(list(csv.reader(open(sys.argv[1],newline="")))))' "$D1/results.csv")-1))" "$want"
r=$(python3 -I -c 'import csv,sys
rows=list(csv.DictReader(open(sys.argv[1],newline="",encoding="utf-8"))); print(all(len(x)==35 and None not in x for x in rows), [x["path"] for x in rows if x["ext"]=="mxf"][0]==sys.argv[2], [x["file"] for x in rows if x["ext"]=="mxf"][0], all(x["ms_total"].isdigit() for x in rows))' "$D1/results.csv" "$(cd "$T/b" && pwd -P)/sub, \"x\"/=q,\"r\".MXF")
ok "CSV with commas and quotes" "$r" 'True True =q,"r".MXF True'
touch -t 202401020304.05 "$T/b/f 2.mov"; before=$(cd "$T/b" && find . -exec stat -f '%N %z %m' {} + | sort | md5); batch --label mt "$T/b" >/dev/null
r=$(python3 -I -c 'import csv,sys,os
rows=list(csv.DictReader(open(sys.argv[1],newline="")))
print(all(int(x["mtime_epoch"])==int(os.stat(x["path"]).st_mtime) and int(x["size_bytes"])==os.stat(x["path"]).st_size for x in rows), [x["modified_utc"][:4] for x in rows if x["file"]=="f 2.mov"][0])' "$(res mt)/results.csv"); ok "size and modification date" "$r" "True 2024"
hasnt "no path in the timings file" "$(cat "$D1/stats.tsv")" "$T"; hasnt "no path in the summary" "$(sed '/^Results/d' "$D1/summary.txt")" "$T"
has "empty file is a skip" "$(cat "$D1/results.csv")" "SKIP,empty file"
mkdir "$T/b2" "$T/b2/Secret Client Name" "$T/b2/Secret Client Name/A Long Project Folder 2026-0XX With More Words In It To Cut The Message Short"
echo junk > "$T/b2/Secret Client Name/A Long Project Folder 2026-0XX With More Words In It To Cut The Message Short/Hidden Shot 1.mov"
printf '#!/bin/bash\nfor f; do :; done\nprintf "[mov @ 0x1234] moov atom not found\\n%%s: Invalid data found" "$f" >&2; exit 1\n' > "$T/leaky"
printf '#!/bin/bash\nfor f; do :; done\nprintf "something new about %%s" "$f" >&2; exit 1\n' > "$T/leaky2"; chmod 755 "$T/leaky" "$T/leaky2"
MDSCRAPER_FFPROBE="$T/leaky" batch --label leak "$T/b2" >/dev/null; s1=$(cat "$(res leak)/summary.txt"); has "a known reason is said" "$s1" "ffprobe: moov atom not found"
MDSCRAPER_FFPROBE="$T/leaky2" batch --label leak2 --names-only "$T/b2" >/dev/null; s2=$(cat "$(res leak2)/summary.txt"); has "an unknown one is not copied" "$s2" "ffprobe: other message"
for w in Secret Client Project 0XX Hidden "$T"; do hasnt "summary without $w" "$(printf '%s' "$s1$s2")" "$w"; done
for w in Secret Project 0XX; do hasnt "names only, reason without $w" "$(cat "$(res leak2)/results.csv")" "$w"; done
has "the full reason stays in the CSV" "$(cat "$(res leak)/results.csv")" "Secret Client"
[ -s "$T/b/a.wav" ] && has "facts in the CSV" "$(grep 'a.wav' "$D1/results.csv")" "LPCM"
batch --label names --names-only "$T/b" >/dev/null; hasnt "names only" "$(cat "$(res names)/results.csv")" "$T"
batch --label lim --limit 3 "$T/b" >/dev/null; ok "limit" "$(($(wc -l < "$(res lim)/results.csv")-1))" 3; has "limit reached is said" "$(cat "$(res lim)/summary.txt")" "stopped looking at 3"
batch --label lim2 --limit 99 "$T/b" >/dev/null; hasnt "limit not reached is not" "$(cat "$(res lim2)/summary.txt")" "stopped looking"
batch --label s1 --sample 4 --seed 7 "$T/b" >/dev/null; batch --label s2 --sample 4 --seed 7 "$T/b" >/dev/null; batch --label s3 --sample 4 --seed 8 "$T/b" >/dev/null
p() { python3 -I -c 'import csv,sys; print([x["file"] for x in csv.DictReader(open(sys.argv[1],newline=""))])' "$(res "$1")/results.csv"; }
ok "same seed, same files" "$(p s1)" "$(p s2)"; ok "sample size" "$(($(wc -l < "$(res s3)/results.csv")-1))" 4
batch --label j --jobs 4 "$T/b" >/dev/null; ok "several at once" "$(($(wc -l < "$(res j)/stats.tsv")-3))" "$want"
printf '%s\r\n\n%s\n' "$T/b/f 1.mov" "$T/b/nothere.mov" > "$T/list.txt"; batch --label list --list "$T/list.txt" >/dev/null; has "a listed file that is gone" "$(cat "$(res list)/results.csv")" "not there"; ok "list" "$(($(wc -l < "$(res list)/results.csv")-1))" 2
/bin/bash "$B" --out "$T/b" "$T/b" >/dev/null 2>&1; ok "refuses results inside the media" $? 1
/bin/bash "$B" --out "$O" --map "$T/none.map" "$T/b" >/dev/null 2>&1; ok "refuses a bad map" $? 1
/bin/bash "$B" --out "$O" --label '../x' "$T/b" >/dev/null 2>&1; ok "refuses a bad label" $? 1
has "compare" "$(/bin/bash "$B" --compare "$D1" "$(res j)")" "one "
ok "media untouched" "$(cd "$T/b" && find . -exec stat -f '%N %z %m' {} + | sort | md5)" "$before"
printf '#!/bin/bash\nsleep 1\n' > "$T/slow1"; chmod 755 "$T/slow1"
( MDSCRAPER_FFPROBE="$T/slow1" exec /bin/bash "$B" --out "$O" --label stop "$T/b" >"$T/stopout" 2>/dev/null ) & bp=$!
sleep 4; s=$SECONDS; kill -TERM $bp 2>/dev/null; wait $bp 2>/dev/null; [ $((SECONDS-s)) -le 4 ]; ok "stops soon" $? 0
has "stopping keeps what is done" "$(cat "$T/stopout")" "STOPPED EARLY"; n=$(($(wc -l < "$(res stop)/results.csv")-1)); [ $n -ge 1 ] && [ $n -lt $want ]; ok "some rows, not all ($n)" $? 0
[ "$(p s1)" != "$(p s3)" ]; ok "another seed, another choice" $? 0

# --- packages (build-pkgs.sh), macOS only
BP="$HERE/build-pkgs.sh"
if command -v pkgbuild >/dev/null 2>&1; then
    PK="$T/pkgs"; V=$(sed -n 's/^VERSION="\(.*\)"$/\1/p' "$S")
    printf 'codec=user_codec\n' > "$T/site.map"; chmod 664 "$T/site.map"
    /bin/bash "$BP" --output-dir "$PK" --tools-version 9.8.7 --map "$T/site.map" --map-version 3.1 >"$T/bpout" 2>&1; ok "builds three packages" $? 0
    for n in "mdscraper-$V" mdscraper-tools-9.8.7 mdscraper-map-3.1; do
        [ -f "$PK/$n.pkg" ] && (cd "$PK" && shasum -a 256 -c "$n.sha256.txt" >/dev/null); ok "$n.pkg and its sha256" $? 0
        pkgutil --expand-full "$PK/$n.pkg" "$PK/x-$n" >/dev/null 2>&1
    done
    ok "script package: just the script" "$(ls "$PK/x-mdscraper-$V/Payload")" "mdscraper.sh"
    cmp -s "$S" "$PK/x-mdscraper-$V/Payload/mdscraper.sh"; ok "script package: the script unchanged" $? 0
    has "script package: /Library/Scripts" "$(cat "$PK/x-mdscraper-$V/PackageInfo")" 'install-location="/Library/Scripts"'
    has "script package: the script's version" "$(cat "$PK/x-mdscraper-$V/PackageInfo")" "version=\"$V\""
    ok "tools package: tools, maps and a script copy" "$(ls "$PK/x-mdscraper-tools-9.8.7/Payload" | tr '\n' ' ')" \
        "copytrust.map example.map exiftool-sh.map mdscraper-batch.sh mdscraper-map.sh mdscraper.sh test-mdscraper.sh "
    has "tools package: in mdscraper-tools" "$(cat "$PK/x-mdscraper-tools-9.8.7/PackageInfo")" 'install-location="/Library/Scripts/mdscraper-tools"'
    ok "map package: the map, as mdscraper.map" "$(ls "$PK/x-mdscraper-map-3.1/Payload")" "mdscraper.map"
    cmp -s "$T/site.map" "$PK/x-mdscraper-map-3.1/Payload/mdscraper.map"; ok "map package: the map unchanged" $? 0
    has "map package: its own identifier" "$(cat "$PK/x-mdscraper-map-3.1/PackageInfo")" 'identifier="com.github.macvfx.mdscraper.map"'
    ok "scripts 755, maps 644, all root:wheel" "$(for n in "mdscraper-$V" mdscraper-tools-9.8.7 mdscraper-map-3.1; do lsbom "$PK/x-$n/Bom"; done | grep -v '/\._' \
        | awk -F'\t' '$1!="." && !(($1 ~ /\.sh$/ && $2=="100755") || ($1 ~ /\.map$/ && $2=="100644")) || $3!="0/0"')" ""
    printf 'codec=user_codec\ncolour=user_col\n' > "$T/bad.map"
    /bin/bash "$BP" --output-dir "$PK/b" --only map --map "$T/bad.map" >"$T/bpout" 2>&1; r=$?
    ok "a bad map is refused" "$r$(ls "$PK/b" 2>/dev/null | grep -c pkg)" "10"; has "...saying why" "$(cat "$T/bpout")" "unknown fact 'colour'"
    /bin/bash "$BP" --output-dir "$PK/o" --only map --map "$T/site.map" >"$T/bpout" 2>&1
    ok "--only map builds just the map, dated" "$?$(ls "$PK/o" | grep pkg$ | sed -E 's/[0-9]{4}\.[0-9]{4}\.[0-9]{4}/DATE/')" "0mdscraper-map-DATE.pkg"
    /bin/bash "$BP" --output-dir "$PK/p" --only script --id-prefix com.example.mdscraper >"$T/bpout" 2>&1
    ok "--only script and --id-prefix" "$?$(ls "$PK/p" | grep -c pkg$)" "01"; has "...with that identifier" "$(cat "$T/bpout")" "identifier com.example.mdscraper,"
    /bin/bash "$BP" --output-dir "$PK/c" --combined --map "$T/site.map" --map-version 3.1 --id-prefix com.example.mdscraper >"$T/bpout" 2>&1
    C="mdscraper-combined-$V.3.1"; ok "--combined builds one package" "$?$(ls "$PK/c" | tr '\n' ' ')" "0$C.pkg $C.sha256.txt "
    pkgutil --expand-full "$PK/c/$C.pkg" "$PK/x-c" >/dev/null 2>&1; cmp -s "$S" "$PK/x-c/Payload/mdscraper.sh" && cmp -s "$T/site.map" "$PK/x-c/Payload/mdscraper.map"; ok "...the script and the map, unchanged" $? 0
    ok "...755 and 644, root:wheel, nothing else" "$(lsbom "$PK/x-c/Bom" | grep -v '/\._' | cut -f1-3 | tr '\t\n' '  ')" ". 40755 0/0 ./mdscraper.map 100644 0/0 ./mdscraper.sh 100755 0/0 "
    has "...in /Library/Scripts" "$(cat "$PK/x-c/PackageInfo")" 'install-location="/Library/Scripts"'; has "...its own identifier" "$(cat "$PK/x-c/PackageInfo")" 'identifier="com.example.mdscraper.combined"'; has "...script and map version" "$(cat "$PK/x-c/PackageInfo")" "version=\"$V.3.1\""
    /bin/bash "$BP" --output-dir "$PK/cb" --combined --map "$T/bad.map" >"$T/bpout" 2>&1; ok "--combined refuses a bad map" "$?$(ls "$PK/cb" 2>/dev/null | grep -c pkg)" "10"
    /bin/bash "$BP" --combined >/dev/null 2>&1; r1=$?; /bin/bash "$BP" --combined --only map --map "$T/site.map" >/dev/null 2>&1; r2=$?; /bin/bash "$BP" --only combined --map "$T/site.map" >/dev/null 2>&1; r3=$?
    ok "--combined needs a map, and no --only" "$r1$r2$r3" "222"
    /bin/bash "$BP" --only bogus >/dev/null 2>&1; r1=$?; /bin/bash "$BP" --only map >/dev/null 2>&1; r2=$?
    /bin/bash "$BP" --only script --map "$T/site.map" >/dev/null 2>&1; r3=$?; /bin/bash "$BP" --map-version 1 >/dev/null 2>&1; r4=$?
    /bin/bash "$BP" --tools-version 1.x >/dev/null 2>&1; r5=$?; /bin/bash "$BP" --map >/dev/null 2>&1; r6=$?
    ok "bad options exit 2" "$r1$r2$r3$r4$r5$r6" "222222"
else echo "SKIP packages: no pkgbuild"; fi

echo "$pass passed, $fail failed"
[ "$fail" = 0 ]
