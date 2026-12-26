#!/bin/bash
# mdscraper.sh: media metadata for P5 archive index fields, from ffprobe and ExifTool.
#
# P5 runs it on each file in an archive plan (the plan's metadata script) and stores what it prints.
# It reads the file, prints "field {value} field {value}" on standard output, and writes one log
# line. It never contacts P5, holds no password, and changes no media file.
#
#   mdscraper.sh FILE                  what P5 runs; always exits 0
#   mdscraper.sh --map NAME FILE       the same, with NAME.map (or a path to a map)
#   mdscraper.sh --test [--map NAME] FILE...   show everything; stays out of the normal log
#   mdscraper.sh --record [--map NAME] FILE    one file as name/value lines with timings (the batch)
#   mdscraper.sh --facts | --extensions   the facts a map can use; the file types read
#   mdscraper.sh --check-map [NAME]    check a map
#   mdscraper.sh --version
#
# THE MAP says which P5 field takes which fact, one "fact=field" per line. Fields differ from server
# to server and index to index, so nothing is sent without one. Use the name P5 stores: a field
# made in the web interface is stored as user_NAME; made over REST or the CLI it is NAME.
# P5 drops a wrong name without a word. Read the stored names with:
#   /usr/local/aw/bin/nsdchat -c ArchiveIndex <index> keys
#
# Which map: --map, else MDSCRAPER_MAP, else <this script's name>.map beside the script. A copy or
# link called mdscraper-video.sh uses mdscraper-video.map, so one Mac can serve several indexes.
#
# Settings, in the map (or the environment, MDSCRAPER_*):
#   set.ffprobe=/path   set.exiftool=/path   set.limit=SECONDS for the whole run (25)   set.logdir=/folder
#   set.dates=utc (default, as CopyTrust writes it) or local (the day where it was shot, else this Mac's)
#
# Why it always exits 0: P5 throws away a file's values when the script exits non-zero.
# Why ffprobe first: for video, ExifTool gives an MXF's coded height (1088) and, for many files,
# the encoder's name as the codec. ExifTool is used for stills, and to fill what ffprobe lacks.
VERSION="0.6.2"

# Speed: P5 runs this on one file after another, so what it costs to start matters more than the
# reading. Each small program started costs a few milliseconds: shell built-ins are used instead,
# and each tool's output is read by one awk.
SELF="$0"
SELF_DIR=${SELF%/*}; [ "$SELF_DIR" = "$SELF" ] && SELF_DIR="."
case "$SELF_DIR" in /*) ;; *) SELF_DIR="$PWD/$SELF_DIR";; esac
SELF_NAME=${SELF##*/}; SELF_NAME=${SELF_NAME%.sh}

FACTS="kind frame_size width height codec fps duration_s duration_text start_tc capture_date make model camera reel audio_codec sample_rate channels main_codec duration_hms audio_summary"
# Not read from the media, so not among the facts the batch times: the full path P5 gave, as it is. Off unless
# a map names it, and the only thing that may go to description: there it replaces a note typed for the job.
PATH_FACT="source_path"
# Written only by CopyTrust or a person, never from a file.
PROTECTED="description CT_ASSET CT_XXH64 CT_STATE CT_CARD"

VIDEO_EXT=" mov mp4 m4v mxf avi mkv mpg mpeg m2v mts m2ts m2t ts mod tod vob dv 3gp wmv webm mj2 "
AUDIO_EXT=" wav aif aiff aifc mp3 m4a aac flac bwf rf64 w64 caf ogg opus wma "
IMAGE_EXT=" jpg jpeg png tif tiff heic heif webp gif bmp psd dng cr2 cr3 crw nef nrw arw srf sr2 raf orf rw2 pef srw x3f 3fr fff iiq erf dpx exr "

# Bytes, not characters: a name that is not valid UTF-8 must not stop a tool.
export LC_ALL=C

# --- arguments ---------------------------------------------------------------------------------
TEST=""; RECORD=""; MODE="file"; MAP_ARG=""
while [ $# -gt 0 ]; do
    case "$1" in
        --test) TEST=1; shift;;
        --map) MAP_ARG="$2"; shift; [ $# -gt 0 ] && shift;;
        --record) RECORD=1; TEST=1; shift;;
        --facts) MODE="facts"; shift;;
        --extensions) MODE="extensions"; shift;;
        --check-map) MODE="check"; shift; case "${1:-}" in ''|-*) ;; *) MAP_ARG="$1"; shift;; esac;;
        --version) echo "mdscraper $VERSION"; exit 0;;
        --help|-h) awk 'NR>1 { if (!/^#/) exit; sub(/^# ?/,""); print }' "$SELF"; exit 0;;
        *) break;;
    esac
done
if [ "$MODE" = "extensions" ]; then printf '%s\n' $VIDEO_EXT $AUDIO_EXT $IMAGE_EXT; exit 0; fi
if [ "$MODE" = "facts" ]; then printf '%s\n' $FACTS; exit 0; fi

# --- map ---------------------------------------------------------------------------------------
S_FFPROBE="${MDSCRAPER_FFPROBE:-}"; S_EXIFTOOL="${MDSCRAPER_EXIFTOOL:-}"
S_LIMIT="${MDSCRAPER_LIMIT:-}"; S_LOGDIR="${MDSCRAPER_LOGDIR:-}"; S_DATES="${MDSCRAPER_DATES:-}"
MAP_FACTS=(); MAP_FIELDS=(); MAP_PROBLEMS=""; MAP_FATAL=""

MAP="$MAP_ARG"
[ -n "$MAP" ] || MAP="${MDSCRAPER_MAP:-}"
[ -n "$MAP" ] || MAP="$SELF_NAME"
case "$MAP" in
    */*) ;;
    *.map) MAP="$SELF_DIR/$MAP";;
    *) MAP="$SELF_DIR/$MAP.map";;
esac

problem() { MAP_PROBLEMS="${MAP_PROBLEMS}${MAP_PROBLEMS:+; }$1"; }
has_word() { case " $2 " in *" $1 "*) return 0;; esac; return 1; }

FIELD_RE='^[A-Za-z][A-Za-z0-9_]*$'
load_map() {
    local line key val n=0 seen=" " perms
    if [ ! -f "$MAP" ] || [ ! -r "$MAP" ]; then MAP_FATAL="no readable map at $MAP"; return; fi
    # P5 runs this as root and a map can name programs to run, so anyone able to edit it could too.
    perms=$(stat -L -f '%Lp' "$MAP" 2>/dev/null)
    case "$perms" in
        *[2367]|*[2367]?) MAP_FATAL="map is writable by group or everyone (mode $perms): chmod 644 it"; return;;
    esac
    while IFS= read -r line || [ -n "$line" ]; do
        n=$((n+1))
        line=${line%$'\r'}
        case "$line" in ''|'#'*) continue;; esac
        case "$line" in *=*) ;; *) problem "line $n has no ="; continue;; esac
        key=${line%%=*}; val=${line#*=}
        key=${key//[[:space:]]/}
        val=${val#"${val%%[![:space:]]*}"}; val=${val%"${val##*[![:space:]]}"}
        case "$key" in
            set.ffprobe)  [ -n "$S_FFPROBE" ]  || S_FFPROBE="$val"; continue;;
            set.exiftool) [ -n "$S_EXIFTOOL" ] || S_EXIFTOOL="$val"; continue;;
            set.limit)    [ -n "$S_LIMIT" ]    || S_LIMIT="$val"; continue;;
            set.logdir)   [ -n "$S_LOGDIR" ]   || S_LOGDIR="$val"; continue;;
            set.dates)    case "$val" in local|utc) [ -n "$S_DATES" ] || S_DATES="$val";; *) problem "line $n: set.dates is local or utc";; esac; continue;;
        esac
        [ -n "$val" ] || continue      # "reel=" : a fact this index has no field for
        if ! has_word "$key" "$FACTS $PATH_FACT"; then problem "line $n: unknown fact '$key'"; continue; fi
        if ! [[ $val =~ $FIELD_RE ]]; then
            problem "line $n: '$val' is not a P5 field name"; continue; fi
        if has_word "$val" "$PROTECTED" && [ "$key=$val" != "$PATH_FACT=description" ]; then problem "line $n: $val is never written from a file"; continue; fi
        case "$seen" in *" $val "*) problem "line $n: field $val is used twice"; continue;; esac
        seen="$seen$val "
        MAP_FACTS+=("$key"); MAP_FIELDS+=("$val")
    done < "$MAP"
    [ "${#MAP_FACTS[@]}" -gt 0 ] || MAP_FATAL="the map names no fields"
}
load_map
case "$S_LIMIT" in ''|*[!0-9]*|0) S_LIMIT=25;; esac

if [ "$MODE" = "check" ]; then
    echo "map: $MAP"
    if [ -n "$MAP_FATAL" ]; then echo "PROBLEM: $MAP_FATAL"; exit 1; fi
    i=0; while [ $i -lt ${#MAP_FACTS[@]} ]; do echo "  ${MAP_FACTS[$i]} -> ${MAP_FIELDS[$i]}"; i=$((i+1)); done
    # The same name with and without user_ is two different fields to P5.
    for a in "${MAP_FIELDS[@]}"; do has_word "user_$a" "${MAP_FIELDS[*]}" && problem "both $a and user_$a"; done
    if [ -n "$MAP_PROBLEMS" ]; then echo "PROBLEM: $MAP_PROBLEMS"; exit 1; fi
    echo "OK. This cannot tell whether the index has these fields: compare with the stored names."
    exit 0
fi

needs() { local f; for f in "$@"; do has_word "$f" "${MAP_FACTS[*]}" && return 0; done; return 1; }

# --- log ---------------------------------------------------------------------------------------
log() {
    local now who d LOG
    if [ -n "$RECORD" ]; then printf 'log\t%s\n' "$1"; return; fi
    now=$(date '+%Y-%m-%d %H:%M:%S %z')
    if [ "$EUID" = 0 ]; then who=root; else who=$(id -un); fi
    if [ -n "$TEST" ]; then printf '%s host=%s user=%s pid=%s %s\n' "$now" "${HOSTNAME%%.*}" "$who" "$$" "$1" >&2; return; fi
    d="$S_LOGDIR"
    if [ -z "$d" ]; then d=/var/log; [ -w "$d" ] || d=/private/tmp; fi
    LOG="$d/mdscraper-${now%% *}.log"
    [ "$d" = "/private/tmp" ] && LOG="$d/mdscraper-$who-${now%% *}.log"
    [ -L "$LOG" ] && return
    # A new day: remove old logs. The pattern is this script's own names only.
    [ -e "$LOG" ] || find "$d" -maxdepth 1 -type f -user "$who" -name 'mdscraper-*.log' -mtime +30 -delete 2>/dev/null
    printf '%s host=%s user=%s pid=%s %s\n' "$now" "${HOSTNAME%%.*}" "$who" "$$" "$1" >> "$LOG" 2>/dev/null
}
oneline() { ONE=${1//[$'\n\r\t']/ }; ONE=${ONE//\"/\'}; }

# --- tools -------------------------------------------------------------------------------------
TMP=""
cleanup() { [ -n "$TMP" ] && rm -rf "$TMP"; }
trap cleanup EXIT

find_tool() {   # setting, then candidates; the answer is in TOOL
    local c
    TOOL=""
    if [ -n "$1" ]; then [ -x "$1" ] && TOOL="$1"; return; fi
    shift
    for c in "$@"; do if [ -f "$c" ] && [ -x "$c" ]; then TOOL="$c"; return; fi; done
}
find_tool "$S_FFPROBE" /usr/local/aw/bin/ffprobe /usr/local/bin/ffprobe /opt/homebrew/bin/ffprobe /opt/local/bin/ffprobe; FFPROBE="$TOOL"
find_tool "$S_EXIFTOOL" /usr/local/bin/exiftool /opt/homebrew/bin/exiftool /opt/local/bin/exiftool; EXIFTOOL="$TOOL"

# run_limited OUT CMD...: 0 finished, 124 stopped at the limit (or no time left to start). One limit
# covers the whole run, all tools together, so P5's own limit for the script is never reached first.
# Polls rather than leaving a timer behind, and never waits for a process that will not die
# (stalled storage).
DEADLINE=0
run_limited() {
    local out="$1" pid; shift
    [ "$SECONDS" -lt "$DEADLINE" ] || return 124
    "$@" > "$out" 2> "$out.err" < /dev/null &
    pid=$!
    disown "$pid" 2>/dev/null      # no "Killed" message; the exit status is not needed
    while kill -0 "$pid" 2>/dev/null; do
        if [ "$SECONDS" -ge "$DEADLINE" ]; then kill -9 "$pid" 2>/dev/null; return 124; fi
        sleep 0.02
    done
    return 0
}

[ "$S_DATES" = "local" ] || S_DATES=utc

# As run_limited, and in record mode how long it took, in seconds to the millisecond.
timed() {
    local name="$1" rc; shift
    if [ -z "$RECORD" ]; then run_limited "$@"; return; fi
    local TIMEFORMAT=%3R
    { time run_limited "$@"; } 2> "$TMP/time"; rc=$?
    printf 'time_%s\t%s\n' "$name" "$(tail -1 "$TMP/time")"
    return $rc
}

# --- reading the tools' output -----------------------------------------------------------------
# Both awks print "fact<tab>value" lines: clean values (no control characters or outer spaces), and
# only the ones that are there. A value that is not plain ASCII is marked with a leading "u:".
AWK_COMMON='
    function put(k,v) { gsub(/[\001-\037\177]/," ",v); sub(/^ +/,"",v); sub(/ +$/,"",v)
        if (v!="") print (v ~ /[^ -~]/ ? "u:" : "") k "\t" v }
    function dsec(v) { if (v !~ /^[0-9]+(\.[0-9]+)?$/ || v+0<=0) return ""
        v=sprintf("%.3f",v); sub(/0+$/,"",v); sub(/\.$/,"",v); return v }
    function pint(v) { return (v ~ /^[0-9]+$/ && v+0>0) ? sprintf("%d",v) : "" }'
AWK_FFPROBE="$AWK_COMMON"'
    function unesc(v,   o,i,c) { if (v !~ /^"/) return v
        v=substr(v,2,length(v)-2); if (!index(v,"\\")) return v
        o=""; for (i=1;i<=length(v);i++) { c=substr(v,i,1)
            if (c=="\\" && i<length(v)) { i++; c=substr(v,i,1); if (c=="n"||c=="r"||c=="t") c=" " }
            o=o c }
        return o }
    function rate(v,   a,n,d) { n=split(v,a,"/"); d=(n>1?a[2]:1); if (a[1]+0<=0||d+0<=0) return ""
        v=sprintf("%.3f",a[1]/d); sub(/0+$/,"",v); sub(/\.$/,"",v); return v }
    function dtext(v,   t,d,h,m) { if (v+0<=0) return ""; t=v+0; if (t<30) return sprintf("%.2f s",t)
        t=int(t+0.5); d=int(t/86400); h=int(t%86400/3600); m=int(t%3600/60); t=t%60
        return (d ? d " days " : "") sprintf("%d:%02d:%02d",h,m,t) }
    # HH:MM:SS.mmm, as CopyTrust and P5Kit write CT_DUR.
    function dhms(v,   ms,s) { if (v+0<=0) return ""; ms=int(v*1000+0.5); s=int(ms/1000)
        return sprintf("%02d:%02d:%02d.%03d",int(s/3600),int(s%3600/60),s%60,ms%1000) }
    # "2 ch, 48 kHz, 24-bit", as they write CT_AUDIO: what is known. AAC and MP3 have no bit depth (ffprobe says 0).
    function asum(ch,sr,bits,   o) { o=(ch!="" ? ch " ch" : "")
        if (sr!="") { sr=sprintf("%.1f",sr/1000); sub(/\.0$/,"",sr); o=o (o!="" ? ", " : "") sr " kHz" }
        if (bits!="") o=o (o!="" ? ", " : "") bits "-bit"
        return o }
    function vcodec(c,p) { if (c==""||c=="unknown") return ""
        if (c=="h264") return "H.264"; if (c=="hevc") return "H.265"; if (c=="mpeg4") return "MPEG-4"; if (c=="mpeg2video") return "MPEG-2"
        if (c=="prores") { if (p=="Proxy") return "ProRes 422 Proxy"; if (p=="LT") return "ProRes 422 LT"; if (p=="Standard") return "ProRes 422"
            if (p=="HQ") return "ProRes 422 HQ"; if (p=="4444") return "ProRes 4444"; if (p=="XQ"||p=="4444 XQ") return "ProRes 4444 XQ"; return "ProRes" }
        return toupper(c) }
    function acodec(c) { if (c==""||c=="unknown") return ""
        if (c ~ /^pcm_/) return "LPCM"; if (c=="aac") return "AAC"; if (c=="opus") return "Opus"; if (c=="ac3") return "AC-3"; if (c=="eac3") return "E-AC-3"
        return toupper(c) }
    # First of the named tags: container, then the video stream, then the audio stream.
    function tag(names,   a,n,i,v) { n=split(names,a," ")
        for (i=1;i<=n;i++) { v=f["format.tags." a[i]]
            if (v=="" && vs!="") v=f["streams.stream." vs ".tags." a[i]]
            if (v=="" && as!="") v=f["streams.stream." as ".tags." a[i]]
            gsub(/^[ \t]+|[ \t]+$/,"",v); if (v!="") return v }
        return "" }
    { e=index($0,"="); if (!e) next; k=tolower(substr($0,1,e-1)); if (!(k in f)) f[k]=unesc(substr($0,e+1)) }
    END {
        vs=""; as=""
        for (n=0;n<=64;n++) { b="streams.stream." n "."; t=f[b "codec_type"]; if (t=="") break
            if (t=="video" && vs=="" && f[b "disposition.attached_pic"]!="1") vs=n
            if (t=="audio" && as=="") as=n }
        if (vs=="" && as=="") exit
        if (vs!="") { b="streams.stream." vs "."; put("kind","video")
            w=pint(f[b "width"]); h=pint(f[b "height"])
            if (w!="" && h!="") { put("width",w); put("height",h); put("frame_size",w "x" h) }
            v=vcodec(f[b "codec_name"],f[b "profile"]); put("codec",v); put("main_codec",v)
            # A raw MPEG-2 stream has no clock: the average is always 25 there, whatever the rate.
            v=(f["format.format_name"]=="mpegvideo" ? "" : rate(f[b "avg_frame_rate"])); if (v=="") v=rate(f[b "r_frame_rate"]); put("fps",v)
            v=f[b "tags.timecode"]; if (v=="") v=f["format.tags.timecode"]
            for (i=0;i<n && v=="";i++) v=f["streams.stream." i ".tags.timecode"]
            if (v ~ /^[0-9][0-9]:[0-9][0-9]:[0-9][0-9][:;.][0-9][0-9][0-9]?$/) put("start_tc",v) }
        else { put("kind","audio")
            # The codec name as ffprobe gives it (pcm_s16le), as P5Kit writes it.
            v=f["streams.stream." as ".codec_name"]; put("main_codec",v=="unknown" ? "" : v) }
        if (as!="") { b="streams.stream." as "."; put("audio_codec",acodec(f[b "codec_name"]))
            put("sample_rate",pint(f[b "sample_rate"])); put("channels",pint(f[b "channels"]))
            v=pint(f[b "bits_per_raw_sample"]); if (v=="") v=pint(f[b "bits_per_sample"])
            put("audio_summary",asum(pint(f[b "channels"]),pint(f[b "sample_rate"]),v)) }
        v=dsec(f["format.duration"]); put("duration_s",v); put("duration_text",dtext(v)); put("duration_hms",dhms(v))
        # company_name and product_name are left out: in MXF they are the program that wrote the file.
        put("make",tag("com_apple_quicktime_make make com_android_manufacturer com_apple_proapps_image__tiff__make"))
        put("model",tag("com_apple_quicktime_model model com_android_model com_apple_proapps_image__tiff__model"))
        put("reel",tag("reel_name com_apple_proapps_reel com_apple_quicktime_reel"))
        # The tag with an offset says where it was shot; CopyTrust reads creation_time first.
        put("date",tag(dates=="local" ? "com_apple_quicktime_creationdate creation_time" : "creation_time com_apple_quicktime_creationdate"))
    }'
AWK_EXIFTOOL="$AWK_COMMON"'
    { e=index($0,": "); if (e) { k=substr($0,1,e-1); if (!(k in f)) f[k]=substr($0,e+2) } }
    END {
        n=split(f["ImageSize"],a,"x"); if (n==2) { w=pint(a[1]); h=pint(a[2]); if (w!="" && h!="") { put("iw",w); put("ih",h) } }
        put("make",f["Make"]); put("model",f["Model"]); put("reel",f["ReelName"]!="" ? f["ReelName"] : f["Reel"])
        put("date1",f["DateTimeOriginal"]); put("date2",f["CreationDate"]); put("date3",f["CreateDate"])
    }'
load() {  # load PREFIX FILE: each line becomes the variable PREFIXname
    local name val
    while IFS=$'\t' read -r name val; do
        case "$name" in u:*) name=${name#u:}; val=$(printf '%s' "$val" | iconv -c -f UTF-8 -t UTF-8 2>/dev/null); [ -n "$val" ] || continue;; esac
        printf -v "$1$name" '%s' "$val"
    done < "$2"
}

DATE_RE='^([0-9]{4})[:-](0[1-9]|1[0-2])[:-](0[1-9]|[12][0-9]|3[01])([T ]([0-9]{2}:[0-9]{2}:[0-9]{2})(\.[0-9]+)?(Z|[+-][0-9]{2}:?[0-9]{2})?)?'
iso_date() {  # yyyy-MM-dd, in DAY
    # utc (default): a time with a zone becomes the UTC day, as CopyTrust writes it.
    # local: a time with its own offset keeps the day written there, where it was shot. A UTC time
    #        (QuickTime's usual one, which says nothing of the place) becomes this Mac's day.
    # A camera clock with no zone is kept as written in both.
    local d time zone t=""
    DAY=""
    [[ $1 =~ $DATE_RE ]] || return
    d="${BASH_REMATCH[1]}-${BASH_REMATCH[2]}-${BASH_REMATCH[3]}"; time="${BASH_REMATCH[5]}"; zone="${BASH_REMATCH[7]}"
    zone=${zone/:/}; [ "$zone" = "Z" ] && zone="+0000"
    if [ -n "$zone" ]; then
        # A zero clock must be judged before a time zone can move it to the year before.
        case "$d" in 1904-*|1970-01-01|0000-*) return;; esac
        case "$S_DATES $zone" in
            "utc "[+-]0000|"local "[+-][0-9][1-9]*|"local "[+-][1-9]*|"local "[+-]00[0-9][1-9]|"local "[+-]00[1-9]0) ;;
            utc*) t=$(date -j -u -f '%Y-%m-%dT%H:%M:%S%z' "${d}T$time$zone" '+%Y-%m-%d' 2>/dev/null);;
            *) t=$(date -j -f '%Y-%m-%dT%H:%M:%S%z' "${d}T$time$zone" '+%s' 2>/dev/null); [ -n "$t" ] && t=$(date -r "$t" '+%Y-%m-%d' 2>/dev/null);;
        esac
        [ -n "$t" ] && d="$t"
    fi
    # Years no digital camera has.
    [ "${d%%-*}" -ge 1985 ] && DAY="$d"
}

# --- Tcl list words: what P5 parses ------------------------------------------------------------
tcl_word() {  # in WORD
    case "$1" in
        *[{}]*|*\\*) WORD=$(printf '%s' "$1" | sed 's/[][\\{}$;" ]/\\&/g');;
        *) WORD="{$1}";;
    esac
}

# An editing program writes the Mac it ran on as make and model ("Apple", "MacPro6,1"). That is not a camera.
not_a_mac() {  # clears F_make and F_model when the model is a Mac
    [[ "$F_model" =~ ^(VirtualMac|iMacPro|iMac|MacPro|MacBookPro|MacBookAir|MacBook|Macmini|Mac|Xserve|RackMac|PowerMac|PowerBook)[0-9]+,[0-9]+$ ]] || return 1
    F_make=""; F_model=""
}

# --- one file ----------------------------------------------------------------------------------
one_file() {
    local f="$1" base ext start=$SECONDS f1 fv i v reason="" used="" pairs="" sent="" missing="" hint="" rc mac="" skip="" F_source_path=""
    local P_date="" E_iw="" E_ih="" E_make="" E_model="" E_reel="" E_date1="" E_date2="" E_date3=""
    for f1 in $FACTS; do printf -v "F_$f1" '%s' ""; done
    DEADLINE=$((SECONDS+S_LIMIT))
    [ -n "$f" ] || { log "SKIP no file given"; return; }
    case "$f" in /*) ;; *) f="$PWD/$f";; esac
    oneline "$f"; local shown="$ONE"
    if [ -n "$MAP_FATAL" ]; then oneline "$MAP_FATAL"; log "NONE (0s) reason=\"$ONE\" input=\"$shown\""; return; fi
    if [ -L "$f" ]; then log "SKIP reason=\"symbolic link\" input=\"$shown\""; return; fi
    if [ ! -f "$f" ]; then log "SKIP reason=\"not a file, or not there\" input=\"$shown\""; return; fi
    # A Synology NAS keeps thumbnails in @eaDir folders under the media's own names and extensions: not media,
    # and nothing true to read. Nothing is sent for them, not even the path.
    case "$f" in */@eaDir/*) log "SKIP reason=\"Synology @eaDir folder\" input=\"$shown\""; return;; esac
    # A path with a line break or another control character is not sent: it could only be sent changed.
    if needs "$PATH_FACT" && ! [[ $f == *[[:cntrl:]]* ]] && printf '%s' "$f" | iconv -f UTF-8 -t UTF-8 >/dev/null 2>&1; then F_source_path="$f"; fi
    [ -s "$f" ] || skip="empty file"
    base=${f##*/}; ext=${base##*.}; [ "$ext" = "$base" ] && ext=""
    case "$ext" in ''|*[!A-Za-z0-9]*) ;; *)
        shopt -s nocasematch
        case "$VIDEO_EXT" in *" $ext "*) hint=video;; esac
        case "$AUDIO_EXT" in *" $ext "*) hint=audio;; esac
        case "$IMAGE_EXT" in *" $ext "*) hint=image;; esac
        shopt -u nocasematch;;
    esac
    [ -n "$hint" ] || skip="${skip:-not a media file type}"
    # Nothing to read from it, but its path can still be sent when the map asks for it.
    if [ -n "$skip" ]; then
        if [ -z "$F_source_path" ]; then log "SKIP reason=\"$skip\" input=\"$shown\""; return; fi
        reason="$skip"; hint=""
    fi

    TMP=$(mktemp -d /private/tmp/mdscraper.XXXXXX) || { log "NONE reason=\"no temporary folder\" input=\"$shown\""; return; }

    # 1. ffprobe, for video and audio.
    if [ "$hint" = "video" ] || [ "$hint" = "audio" ]; then
        if [ -z "$FFPROBE" ]; then reason="ffprobe not found"
        else
            timed ffprobe "$TMP/ff" "$FFPROBE" -v error -protocol_whitelist file -show_entries \
                "format=format_name,duration:format_tags:stream=codec_name,profile,codec_type,width,height,avg_frame_rate,r_frame_rate,sample_rate,channels,bits_per_sample,bits_per_raw_sample:stream_tags:stream_disposition=attached_pic" \
                -of flat -i "$f"
            rc=$?; used="ffprobe"
            if [ $rc = 124 ]; then reason="ffprobe stopped at the ${S_LIMIT}s limit"
            elif [ ! -s "$TMP/ff" ]; then oneline "$(head -c 160 "$TMP/ff.err" 2>/dev/null)"; reason="ffprobe: $ONE"
            else
                awk -v dates="$S_DATES" "$AWK_FFPROBE" "$TMP/ff" > "$TMP/ff.facts"
                load F_ "$TMP/ff.facts"; P_date="$F_date"; F_date=""
                if [ -n "$P_date" ]; then iso_date "$P_date"; F_capture_date="$DAY"; fi
                not_a_mac && mac=1
            fi
        fi
    fi

    # 2. ExifTool: stills, and what ffprobe did not have.
    v=""
    if [ "$hint" = "image" ]; then v=1
    elif [ "$F_kind" = "video" ]; then
        for f1 in make model reel capture_date; do
            # ExifTool would read the same Mac again.
            [ -n "$mac" ] && case "$f1" in make|model) continue;; esac
            fv="F_$f1"; [ -z "${!fv}" ] && needs "$f1" && v=1
        done
        [ -z "$F_model" ] && [ -z "$mac" ] && needs camera && v=1
    fi
    if [ -n "$v" ]; then
        if [ -z "$EXIFTOOL" ]; then
            [ "$hint" = "image" ] && reason="exiftool not found"
        else
            # -config "" : never load a user's ExifTool configuration, which is a program, as root.
            timed exiftool "$TMP/et" "$EXIFTOOL" -config "" -api QuickTimeUTC=1 -s -s -charset UTF8 -charset filename=UTF8 -ImageSize -Make -Model \
                -DateTimeOriginal -CreationDate -CreateDate -ReelName -Reel "$f"
            rc=$?; used="$used${used:+,}exiftool"
            if [ $rc = 124 ]; then reason="${reason:+$reason; }exiftool stopped at the ${S_LIMIT}s limit"
            elif [ -s "$TMP/et" ]; then
                awk "$AWK_EXIFTOOL" "$TMP/et" > "$TMP/et.facts"
                load E_ "$TMP/et.facts"
                if [ "$hint" = "image" ] && [ -n "$E_iw" ]; then
                    F_kind=image; F_width="$E_iw"; F_height="$E_ih"; F_frame_size="${E_iw}x${E_ih}"
                fi
                [ -n "$F_make" ]  || F_make="$E_make"
                [ -n "$F_model" ] || F_model="$E_model"
                not_a_mac
                [ -n "$F_reel" ]  || F_reel="$E_reel"
                for v in "$E_date1" "$E_date2" "$E_date3"; do
                    [ -n "$F_capture_date" ] || { iso_date "$v"; F_capture_date="$DAY"; }
                done
            elif [ "$hint" = "image" ]; then oneline "$(head -c 160 "$TMP/et.err" 2>/dev/null)"; reason="exiftool: $ONE"; fi
        fi
    fi

    # 3. Camera: make and model, without repeating the make.
    F_camera="$F_make"
    if [ -n "$F_model" ]; then
        shopt -s nocasematch
        if [[ "$F_model" == "$F_make"* ]]; then F_camera="$F_model"; else F_camera="$F_make $F_model"; fi
        shopt -u nocasematch
    fi

    # 4. Facts to fields.
    i=0
    while [ $i -lt ${#MAP_FACTS[@]} ]; do
        fv="F_${MAP_FACTS[$i]}"; v="${!fv}"
        if [ -n "$v" ]; then
            tcl_word "$v"; pairs="$pairs${pairs:+ }${MAP_FIELDS[$i]} $WORD"; sent="$sent${sent:+,}${MAP_FIELDS[$i]}"
        else missing="$missing${missing:+,}${MAP_FACTS[$i]}"; fi
        i=$((i+1))
    done

    if [ -n "$RECORD" ]; then
        for f1 in $FACTS; do fv="F_$f1"; [ -n "${!fv}" ] && printf 'fact_%s\t%s\n' "$f1" "${!fv}"; done
    elif [ -n "$TEST" ]; then
        echo "== $f"
        for f1 in $FACTS; do fv="F_$f1"; [ -n "${!fv}" ] && printf '   %-14s %s\n' "$f1" "${!fv}"; done
        echo "   P5 output:     ${pairs:-(nothing)}"
    elif [ -n "$pairs" ]; then
        printf '%s\n' "$pairs"
    fi
    if [ -n "$pairs" ]; then v="OK"; else v="NONE"; fi
    oneline "$MAP_PROBLEMS"
    v="$v ($((SECONDS-start))s) kind=${F_kind:-${hint:--}}"; log "$v tools=${used:--} sent=${sent:--} missing=${missing:--}${reason:+ reason=\"$reason\"}${MAP_PROBLEMS:+ map=\"$ONE\"} input=\"$shown\""
    rm -rf "$TMP"; TMP=""
}

if [ -n "$TEST" ]; then
    [ $# -gt 0 ] || { echo "Give one or more files." >&2; exit 1; }
    if [ -n "$RECORD" ]; then
        [ -z "$MAP_FATAL" ] || { echo "$MAP_FATAL" >&2; exit 1; }
        one_file "$1"; exit 0
    fi
    echo "mdscraper $VERSION  map=$MAP"
    echo "ffprobe=${FFPROBE:-not found}  exiftool=${EXIFTOOL:-not found}  limit=${S_LIMIT}s"
    [ -z "$MAP_FATAL" ] || { echo "PROBLEM: $MAP_FATAL" >&2; exit 1; }
    [ -z "$MAP_PROBLEMS" ] || echo "MAP: $MAP_PROBLEMS"
    for f in "$@"; do one_file "$f"; done
    exit 0
fi

one_file "${1:-}"
exit 0
