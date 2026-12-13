#!/bin/bash
# mdscraper-batch.sh: run mdscraper.sh over many files, time each one, and write a CSV and a summary.
# For trying it on a SAN or a NAS without P5. It only reads media: no P5, no preview, nothing written
# beside the media, and nothing in mdscraper's normal log.
#
#   mdscraper-batch.sh [options] FOLDER...          every media file below the folders
#   mdscraper-batch.sh [options] --list FILE        paths from a text file, one per line
#   mdscraper-batch.sh --compare DIR DIR...         results of earlier runs, side by side
#
#   --label NAME    name for this run, such as SAN or NAS (default: run)
#   --sample N      N files at random from everything found (--seed S repeats the same choice)
#   --limit N       the first N found, and stop looking there (faster on a huge volume)
#   --map NAME      time it with this map, as P5 would run it. Without one, every fact is looked for
#   --jobs N        N at a time (default 1, as P5 runs it)
#   --names-only    file names without folders in the CSV
#   --out DIR       where to make the results folder (default: the current folder)
#
# The results folder holds results.csv, summary.txt, and stats.tsv (timings without names or paths).
# results.csv holds client file names and paths: keep it private.
# Compare storage with different files each time: a second read of the same file comes from memory.
HERE=$(cd -- "$(dirname -- "$0")" && pwd); SELF="$HERE/$(basename -- "$0")"; MD="$HERE/mdscraper.sh"
export LC_ALL=C
umask 077

csv() {  # one CSV field; quoted when needed
    case "$1" in
        *[\",]*|*$'\n'*|*$'\r'*) printf '"%s"' "$(printf '%s' "$1" | sed 's/"/""/g')";;
        *) printf '%s' "$1";;
    esac
}
ms() { printf '%s' "$1" | awk '/^[0-9]+(\.[0-9]+)?$/ { printf "%d", $1*1000+0.5 }'; }

# The summary is sent to other people. A tool's message can hold a path, cut short or with spaces, so
# none of its words are copied: only the messages known here, in these words. results.csv has the rest.
plain_reason() {
    local m="" tool=""
    case "$1" in
        '') return;;
        "symbolic link"|"empty file"|"not a media file type"|"not a file, or not there"|"no temporary folder"|"ffprobe not found"|"exiftool not found") echo "$1"; return;;
        "ffprobe stopped at the "*) echo "ffprobe stopped at the limit"; return;;
        "exiftool stopped at the "*) echo "exiftool stopped at the limit"; return;;
        "ffprobe: "*) tool=ffprobe;;
        "exiftool: "*) tool=exiftool;;
        *) echo "other (the reason is in results.csv)"; return;;
    esac
    case "$1" in
        *"moov atom not found"*) m="moov atom not found";;
        *"Invalid data found"*) m="invalid data";;
        *"Operation not permitted"*) m="operation not permitted";;
        *"Permission denied"*) m="permission denied";;
        *"No such file"*|*"File not found"*) m="file not found";;
        *"Input/output error"*) m="input/output error";;
        *"Unknown file type"*) m="unknown file type";;
        *"File format error"*) m="file format error";;
        *) m="other message (in results.csv)";;
    esac
    echo "$tool: $m"
}

# --- one file, run by xargs ------------------------------------------------------------------
if [ "$1" = "--worker" ]; then
    W="$2"; n=${3%%$'\t'*}; f=${3#*$'\t'}
    . "$W/settings"
    TIMEFORMAT=%3R
    { time /bin/bash "$MD" --record --map "$MAP" "$f" > "$W/rec.$n" 2>/dev/null < /dev/null; } 2> "$W/time.$n"
    total=$(ms "$(tail -1 "$W/time.$n")")
    for k in $FACTS; do printf -v "R_fact_$k" '%s' ""; done
    R_log=""; R_time_ffprobe=""; R_time_exiftool=""
    while IFS=$'\t' read -r k v; do case "$k" in log|time_ffprobe|time_exiftool|fact_*) printf -v "R_$k" '%s' "$v";; esac; done < "$W/rec.$n"
    log="$R_log"
    status=${log%% *}; [ -n "$status" ] || status=FAIL
    reason=$(printf '%s' "$log" | sed -n 's/.* reason="\([^"]*\)".*/\1/p; s/^SKIP reason="\([^"]*\)".*/\1/p' | head -1)
    # ffprobe repeats the path in its messages, and an address that differs each time.
    reason=${reason//"$f"/<file>}
    reason=$(printf '%s' "$reason" | sed -E 's/ @ 0x[0-9a-f]+//g')
    short=$(plain_reason "$reason"); [ -n "$NAMES_ONLY" ] && reason="$short"
    missing=$(printf '%s' "$log" | sed -n 's/.* missing=\([^ ]*\).*/\1/p'); [ "$missing" = "-" ] && missing=""
    tools=$(printf '%s' "$log" | sed -n 's/.* tools=\([^ ]*\).*/\1/p'); [ "$tools" = "-" ] && tools=""
    # After the timing, so that asking for the size does not warm anything up first.
    # Size and modification date (seconds since 1970, as P5 keeps it) identify the file for matching later.
    size=""; mtime=""; modified=""
    read -r size mtime <<< "$(stat -f '%z %m' "$f" 2>/dev/null)"
    [ -n "$mtime" ] && modified=$(date -u -r "$mtime" '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null)
    base=$(basename -- "$f"); ext=$(printf '%s' "${base##*.}" | tr 'A-Z' 'a-z')
    p="$f"; [ -n "$NAMES_ONLY" ] && p=""
    tf=$(ms "$R_time_ffprobe"); te=$(ms "$R_time_exiftool")
    # Read all the facts at once.
    facts=""; filled=""
    for k in $FACTS; do
        fv="R_fact_$k"; v="${!fv}"; facts="$facts,$(csv "$v")"; [ -n "$v" ] && filled="$filled${filled:+,}$k"
    done
    { printf '%s,%s,' "$(csv "$LABEL")" "$n"; csv "$p"; printf ','; csv "$base"
      printf ',%s,%s,%s,%s,%s,' "$(csv "$ext")" "$size" "$mtime" "$modified" "$status"; csv "$reason"
      printf ',%s,%s,%s,%s,%s%s\n' "$total" "$tf" "$te" "$(csv "$tools")" "$(csv "$missing")" "$facts"; } > "$W/row.$n.part"
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$n" "$ext" "${size:-0}" "$status" "${total:-0}" "${tf:-}" "${te:-}" \
        "$R_fact_kind" "$filled" "$short" > "$W/stat.$n"
    mv "$W/row.$n.part" "$W/row.$n"
    rm -f "$W/rec.$n" "$W/time.$n"
    if [ $((n % 10)) = 0 ] || [ "$n" = "$TOTAL" ]; then printf '\r%s of %s  ' "$n" "$TOTAL" >&2; fi
    exit 0
fi

# --- numbers ---------------------------------------------------------------------------------
pct() {  # pct P < numbers
    sort -n | awk -v p="$1" '{a[NR]=$1} END { if (!NR) { print "-"; exit } i=int((p/100)*NR+0.9999); if (i<1) i=1; if (i>NR) i=NR; print a[i] }'
}
read_ms() { awk -F'\t' '$4!="SKIP" && $4!="FAIL" { print $5 }' "$1"; }
size_band() { awk -F'\t' -v lo="$2" -v hi="$3" '$4!="SKIP" && $4!="FAIL" && $3>=lo && (hi==0 || $3<hi) { print $5 }' "$1"; }

# --- compare ---------------------------------------------------------------------------------
if [ "$1" = "--compare" ]; then
    shift; [ $# -gt 0 ] || { echo "Give the results folders to compare." >&2; exit 1; }
    printf '%-18s %7s %8s %8s %8s %8s %9s %9s %7s\n' run files median p95 slowest mean ffprobe exiftool no-data
    for d in "$@"; do
        s="$d/stats.tsv"; [ -f "$s" ] || { echo "$d: no stats.tsv" >&2; continue; }
        awk -F'\t' '/^#/ { next } { print }' "$s" > "${TMPDIR:-/tmp}/mdsb.$$" || exit 1
        t="${TMPDIR:-/tmp}/mdsb.$$"
        printf '%-18s %7s %8s %8s %8s %8s %9s %9s %7s\n' "$(sed -n 's/^#label	//p' "$s" | cut -c1-18)" "$(read_ms "$t" | wc -l | tr -d ' ')" \
            "$(read_ms "$t" | pct 50)" "$(read_ms "$t" | pct 95)" "$(read_ms "$t" | pct 100)" \
            "$(read_ms "$t" | awk '{s+=$1} END { printf "%d", NR?s/NR:0 }')" \
            "$(awk -F'\t' '$6!=""{print $6}' "$t" | pct 50)" "$(awk -F'\t' '$7!=""{print $7}' "$t" | pct 50)" \
            "$(awk -F'\t' '$4=="NONE"' "$t" | wc -l | tr -d ' ')"
        rm -f "$t"
    done
    echo "Times in milliseconds a file; ffprobe and exiftool are medians of the files each ran on."
    exit 0
fi

# --- arguments -------------------------------------------------------------------------------
LABEL=run; SAMPLE=""; LIMIT=""; SEED=""; MAP=""; JOBS=1; NAMES_ONLY=""; OUT="$PWD"; LIST=""; ROOTS=()
need() { [ -n "$2" ] || { echo "$1 needs a value" >&2; exit 1; }; }
number() { case "$2" in ''|*[!0-9]*|0) echo "$1 needs a number" >&2; exit 1;; esac; }
while [ $# -gt 0 ]; do
    case "$1" in
        --label) need "$1" "$2"; LABEL="$2"; shift 2;;
        --sample) number "$1" "$2"; SAMPLE="$2"; shift 2;;
        --seed) number "$1" "$2"; SEED="$2"; shift 2;;
        --limit) number "$1" "$2"; LIMIT="$2"; shift 2;;
        --map) need "$1" "$2"; MAP="$2"; shift 2;;
        --jobs) number "$1" "$2"; JOBS="$2"; shift 2;;
        --names-only) NAMES_ONLY=1; shift;;
        --out) need "$1" "$2"; OUT="$2"; shift 2;;
        --list) need "$1" "$2"; LIST="$2"; shift 2;;
        --help|-h) sed -n '2,23p' "$SELF" | sed 's/^# \{0,1\}//'; exit 0;;
        -*) echo "Unknown option $1" >&2; exit 1;;
        *) ROOTS+=("$1"); shift;;
    esac
done
case "$LABEL" in *[!A-Za-z0-9._-]*) echo "--label: letters, digits, dot, dash and underscore only" >&2; exit 1;; esac
[ -f "$MD" ] || { echo "mdscraper.sh is not beside this script." >&2; exit 1; }
[ -n "$LIST" ] || [ ${#ROOTS[@]} -gt 0 ] || { echo "Give a folder, or --list FILE. --help explains." >&2; exit 1; }
[ -z "$LIST" ] || [ -f "$LIST" ] || { echo "No list file $LIST" >&2; exit 1; }
i=0
while [ $i -lt ${#ROOTS[@]} ]; do
    r=$(cd -- "${ROOTS[$i]}" 2>/dev/null && pwd -P) || { echo "Cannot read folder ${ROOTS[$i]}" >&2; exit 1; }
    ROOTS[$i]="$r"; i=$((i+1))
done
OUT=$(cd -- "$OUT" 2>/dev/null && pwd -P) || { echo "No folder for --out" >&2; exit 1; }
for r in "${ROOTS[@]}"; do
    case "$OUT/" in "${r%/}/"*) echo "The results would go inside $r. Choose another --out." >&2; exit 1;; esac
done

DIR="$OUT/mdscraper-$LABEL-$(date +%Y%m%d-%H%M%S)"
mkdir "$DIR" || exit 1
W=$(mktemp -d /private/tmp/mdscraper-batch.XXXXXX) || exit 1
trap 'rm -rf "$W"' EXIT
STOPPED=""; XP=""
trap 'STOPPED=1; [ -n "$XP" ] && kill -TERM "$XP" 2>/dev/null' INT TERM HUP

FACTS=$(/bin/bash "$MD" --facts | tr '\n' ' ')
if [ -z "$MAP" ]; then
    for k in $FACTS; do echo "$k=all_$k"; done > "$W/all.map"; chmod 600 "$W/all.map"; MAP="$W/all.map"; MAPNAME="none (every fact)"
else
    case "$MAP" in */*) MAP="$(cd -- "$(dirname -- "$MAP")" && pwd)/$(basename -- "$MAP")";; esac
    MAPNAME=$(basename -- "$MAP")
    /bin/bash "$MD" --check-map "$MAP" > "$W/check" || { cat "$W/check" >&2; rmdir "$DIR"; exit 1; }
fi

# --- find the files --------------------------------------------------------------------------
echo "Looking for media files..." >&2
s0=$SECONDS
if [ -n "$LIST" ]; then
    tr -d '\r' < "$LIST" | awk 'NF' > "$W/found"
    [ -z "$LIMIT" ] || { head -n "$LIMIT" "$W/found" > "$W/f2"; mv "$W/f2" "$W/found"; }
else
    names=(); for e in $(/bin/bash "$MD" --extensions); do
        [ ${#names[@]} -eq 0 ] || names+=(-o); names+=(-iname "*.$e"); done
    # Stays on the folder's own volume; hidden files and folders, and Synology's @eaDir thumbnail folders, are
    # left out. A path with a line break cannot be listed, so it is left out too.
    scan() { find -x "${ROOTS[@]}" \( -name '.?*' -o -name '@eaDir' \) -prune -o -type f ! -path $'*\n*' \( "${names[@]}" \) -print 2> "$W/finderr" \
        | awk '{ print; if (NR%200==0) { printf "\r%d found so far", NR > "/dev/stderr" } } END { if (NR>=200) print "" > "/dev/stderr" }'; }
    if [ -n "$LIMIT" ]; then scan | head -n "$LIMIT" > "$W/found"; else scan > "$W/found"; fi
fi
scan_s=$((SECONDS-s0)); FOUND=$(wc -l < "$W/found" | tr -d ' ')
unreadable=$(grep -c . "$W/finderr" 2>/dev/null); unreadable=${unreadable:-0}
[ -n "$STOPPED" ] && { echo "Stopped." >&2; rmdir "$DIR"; exit 1; }
[ "$FOUND" -gt 0 ] || { echo "No media files found." >&2; rmdir "$DIR"; exit 1; }
if [ -n "$SAMPLE" ] && [ "$SAMPLE" -lt "$FOUND" ]; then
    [ -n "$SEED" ] || SEED=$(( RANDOM * 32768 + RANDOM ))
    awk -v s="$SEED" 'BEGIN { srand(s) } { printf "%.9f\t%s\n", rand(), $0 }' "$W/found" | sort | cut -f2- | head -n "$SAMPLE" > "$W/pick"
else cp "$W/found" "$W/pick"; fi
TOTAL=$(wc -l < "$W/pick" | tr -d ' ')
{ printf 'MD=%q\nMAP=%q\nLABEL=%q\nNAMES_ONLY=%q\nTOTAL=%q\nFACTS=%q\n' "$MD" "$MAP" "$LABEL" "$NAMES_ONLY" "$TOTAL" "$FACTS"; } > "$W/settings"

# --- run -------------------------------------------------------------------------------------
echo "$FOUND found in ${scan_s}s; reading $TOTAL, $JOBS at a time. Ctrl-C stops and keeps what is done." >&2
r0=$SECONDS
awk '{ printf "%d\t%s%c", NR, $0, 0 }' "$W/pick" > "$W/queue"
# In the background, so a stop is acted on at once rather than after the last file.
xargs -0 -n 1 -P "$JOBS" /bin/bash "$SELF" --worker "$W" < "$W/queue" &
XP=$!
while kill -0 "$XP" 2>/dev/null; do wait "$XP" 2>/dev/null; done
XP=""
# A stop lets the files in hand finish (each has its own limit).
while [ -n "$STOPPED" ] && pgrep -f -- "--worker $W" >/dev/null 2>&1; do sleep 0.2; done
run_s=$((SECONDS-r0)); echo >&2

# --- results ---------------------------------------------------------------------------------
{ printf 'label,order,path,file,ext,size_bytes,mtime_epoch,modified_utc,status,reason,ms_total,ms_ffprobe,ms_exiftool,tools,mapped_missing'
  for k in $FACTS; do printf ',%s' "$k"; done; echo
  find "$W" -name 'row.*' ! -name '*.part' | sed 's/.*row\.//' | sort -n | while read -r n; do cat "$W/row.$n"; done; } > "$DIR/results.csv"
find "$W" -name 'stat.*' | sed 's/.*stat\.//' | sort -n | while read -r n; do [ -f "$W/row.$n" ] && cat "$W/stat.$n"; done > "$W/stats"
DONE=$(wc -l < "$W/stats" | tr -d ' ')
{ printf '#label\t%s\n#version\t%s\n#jobs\t%s\n' "$LABEL" "$(/bin/bash "$MD" --version)" "$JOBS"
  awk -F'\t' -v OFS='\t' '{ $10=""; print }' "$W/stats"; } > "$DIR/stats.tsv"

S="$W/stats"; LIMITNOTE=""; [ -n "$LIMIT" ] && [ "$FOUND" -ge "$LIMIT" ] && LIMITNOTE=" (stopped looking at $LIMIT)"
{
    echo "mdscraper batch: $LABEL, $(date '+%Y-%m-%d %H:%M'), $(/bin/bash "$MD" --version)"
    echo "map: $MAPNAME; $JOBS at a time${SEED:+; seed $SEED}"
    [ -z "$STOPPED" ] || echo "STOPPED EARLY: $DONE of $TOTAL done."
    echo
    echo "found        $FOUND media files in ${scan_s}s$LIMITNOTE"
    [ "$unreadable" = 0 ] || echo "             $unreadable folders or files could not be listed"
    echo "read         $DONE in ${run_s}s"
    for k in OK NONE SKIP FAIL; do n=$(awk -F'\t' -v k=$k '$4==k' "$S" | wc -l | tr -d ' '); [ "$n" = 0 ] || printf '  %-10s %s\n' "$k" "$n"; done
    n=$(read_ms "$S" | wc -l | tr -d ' ')
    if [ "$n" -gt 0 ]; then
        mean=$(read_ms "$S" | awk '{s+=$1} END { printf "%d", s/NR }')
        echo
        echo "milliseconds a file (the whole script, as P5 would wait for it)"
        echo "  median $(read_ms "$S" | pct 50)   mean $mean   95% under $(read_ms "$S" | pct 95)   slowest $(read_ms "$S" | pct 100)"
        echo "  ffprobe median $(awk -F'\t' '$6!=""{print $6}' "$S" | pct 50)   exiftool median $(awk -F'\t' '$7!=""{print $7}' "$S" | pct 50)"
        echo "  one at a time: about $(awk -v m="$mean" 'BEGIN { printf "%.1f", m?1000/m:0 }') files a second; 1,000 files take about $(awk -v m="$mean" 'BEGIN { t=m; printf "%d min %02d s", t/60, t%60 }')"
        echo
        echo "by size                  files   median   95%"
        while read -r lo hi name; do
            c=$(size_band "$S" "$lo" "$hi" | wc -l | tr -d ' '); [ "$c" = 0 ] && continue
            printf '  %-20s %7s %8s %6s\n' "$name" "$c" "$(size_band "$S" "$lo" "$hi" | pct 50)" "$(size_band "$S" "$lo" "$hi" | pct 95)"
        done <<'BANDS'
0 100000000 under_100_MB
100000000 1000000000 100_MB_to_1_GB
1000000000 10000000000 1_to_10_GB
10000000000 0 over_10_GB
BANDS
        echo
        echo "by type                  files   median   95%"
        awk -F'\t' '$4!="SKIP"&&$4!="FAIL"{print $2}' "$S" | sort | uniq -c | sort -rn | head -12 | while read -r c e; do
            t=$(awk -F'\t' -v e="$e" '$2==e&&$4!="SKIP"&&$4!="FAIL"{print $5}' "$S" | pct 50); q=$(awk -F'\t' -v e="$e" '$2==e&&$4!="SKIP"&&$4!="FAIL"{print $5}' "$S" | pct 95)
            printf '  %-20s %7s %8s %6s\n' "$e" "$c" "$t" "$q"; done
        echo
        echo "how often each fact was found, of $(awk -F'\t' '$4=="OK"' "$S" | wc -l | tr -d ' ') files with data"
        awk -F'\t' -v facts="$FACTS" '$4=="OK" { n++; m=split($9,a,","); for(i=1;i<=m;i++) c[a[i]]++ }
            END { k=split(facts,f," "); for(i=1;i<=k;i++) printf "  %-14s %6d  %3d%%\n", f[i], c[f[i]], n?100*c[f[i]]/n+0.5:0 }' "$S"
    fi
    if awk -F'\t' '$10!=""{f=1} END{exit !f}' "$S"; then
        echo; echo "reasons"
        awk -F'\t' '$10!=""{print $10}' "$S" | cut -c1-100 | sort | uniq -c | sort -rn | head -12
    fi
    if [ "$n" -gt 0 ]; then
        echo; echo "slowest (the number is the order column in results.csv)"
        awk -F'\t' '$4!="SKIP"&&$4!="FAIL"' "$S" | sort -t"$(printf '\t')" -k5,5nr | head -10 | awk -F'\t' '{ printf "  %6d ms  #%-6d %-5s %.1f MB\n", $5, $1, $2, $3/1000000 }'
    fi
} > "$DIR/summary.txt"
cat "$DIR/summary.txt"
echo
echo "Results: $DIR"
