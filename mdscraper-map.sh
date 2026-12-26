#!/bin/bash
# mdscraper-map.sh: make a map for mdscraper from a P5 index's own fields, or check one against them.
# It reads the index's list of fields only, never its entries, so it is safe on a large index. It changes
# nothing in P5.
#
#   mdscraper-map.sh INDEX --out FILE        choose a field for each fact, then write FILE (a new file)
#   mdscraper-map.sh INDEX --suggest         print the map it would suggest, asking nothing
#   mdscraper-map.sh INDEX --check MAP       is every field in MAP in this index?
#   mdscraper-map.sh INDEX --script FILE     which fields does an old script (exiftool.sh) send, and are they there?
#
# Run it on the P5 server (it uses nsdchat there). Then copy the map beside mdscraper.sh as mdscraper.map.
NSDCHAT="${P5_NSDCHAT:-/usr/local/aw/bin/nsdchat}"
HERE=$(cd -- "$(dirname -- "$0")" && pwd); MD="$HERE/mdscraper.sh"
INDEX=""; MODE=""; ARG=""
export LC_ALL=C
while [ $# -gt 0 ]; do
    case "$1" in
        --out|--check|--script)
            [ -z "$MODE" ] || { echo "Use one of --out, --suggest, --check, --script." >&2; exit 1; }
            [ -n "${2:-}" ] || { echo "$1 needs a file." >&2; exit 1; }
            MODE=${1#--}; ARG="$2"; shift 2;;
        --suggest) [ -z "$MODE" ] || { echo "Use one of --out, --suggest, --check, --script." >&2; exit 1; }; MODE=suggest; shift;;
        --help|-h) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0;;
        -*) echo "Unknown option $1" >&2; exit 1;;
        *) [ -z "$INDEX" ] || { echo "One index at a time; quote a name with spaces." >&2; exit 1; }; INDEX="$1"; shift;;
    esac
done
[ -n "$INDEX" ] && [ -n "$MODE" ] || { sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }
[ -x "$NSDCHAT" ] || { echo "nsdchat not found at $NSDCHAT: run this on the P5 server." >&2; exit 1; }
[ -f "$MD" ] || { echo "mdscraper.sh is not beside this script." >&2; exit 1; }
if [ "$MODE" = out ]; then
    [ ! -e "$ARG" ] && [ ! -L "$ARG" ] || { echo "$ARG exists; give a new file." >&2; exit 1; }
    [ -d "$(dirname -- "$ARG")" ] || { echo "No folder for $ARG" >&2; exit 1; }
elif [ "$MODE" != suggest ]; then [ -f "$ARG" ] && [ -r "$ARG" ] || { echo "Cannot read $ARG" >&2; exit 1; }; fi

KEYS=$("$NSDCHAT" -c ArchiveIndex "$INDEX" keys 2>/dev/null)
[ -n "$KEYS" ] || { echo "P5 listed no fields for index '$INDEX' (wrong name, or no access). Names: $("$NSDCHAT" -c ArchiveIndex names 2>/dev/null)" >&2; exit 1; }
[ "$KEYS" != "<empty>" ] || { echo "Index '$INDEX' has no fields. Make some in P5 first." >&2; exit 1; }

attr() {  # attr TCL-LIST NAME
    printf '%s' "$1" | awk -v n="$2" '
        { s=s (NR>1?" ":"") $0 }
        END { i=0; while (length(s)) { sub(/^ +/,"",s); if (s=="") break
                if (substr(s,1,1)=="{") { e=index(s,"}"); if (!e) break; w=substr(s,2,e-2); s=substr(s,e+1) }
                else { e=index(s," "); if (!e) e=length(s)+1; w=substr(s,1,e-1); s=substr(s,e+1) }
                a[i++]=w }
              for (j=0;j+1<i;j+=2) if (a[j]==n) { print a[j+1]; exit } }'
}
FIELDS=(); LABELS=(); TYPES=()
set -f
for k in $KEYS; do
    case "$k" in *[!A-Za-z0-9_]*) echo "Left out, unexpected name: $k" >&2; continue;; esac
    g=$("$NSDCHAT" -c ArchiveIndex "$INDEX" keyget "$k" 2>/dev/null)
    FIELDS+=("$k"); LABELS+=("$(attr "$g" aname)"); TYPES+=("$(attr "$g" type)")
done
set +f
index_of() { local i=0; while [ $i -lt ${#FIELDS[@]} ]; do [ "${FIELDS[$i]}" = "$1" ] && { echo $i; return 0; }; i=$((i+1)); done; return 1; }
protected() { case "$1" in description|CT_ASSET|CT_XXH64|CT_STATE|CT_CARD) return 0;; esac; return 1; }
# A field P5 does not have, with the one it may have been meant to be.
near() { local o; case "$1" in user_*) o=${1#user_};; *) o="user_$1";; esac; index_of "$o" >/dev/null && echo " The index has $o: did you mean that?"; }

# --- an old script's fields ------------------------------------------------------------------
if [ "$MODE" = script ]; then
    # The words before each {value} in the lines it prints: "user_codec {$attr2}".
    SENT=$(grep -E '^[[:space:]]*(echo|printf)' "$ARG" | grep -oE '[A-Za-z][A-Za-z0-9_]*[[:space:]]+\{' | sed -E 's/[[:space:]]+\{//' | sort -u)
    [ -n "$SENT" ] || { echo "No field names found in $ARG (looked for lines like: echo \"name {value}\")."; exit 1; }
    miss=0
    for k in $SENT; do
        if i=$(index_of "$k"); then printf '  %-24s in the index (%s)\n' "$k" "${LABELS[$i]}"
        else miss=$((miss+1)); printf '  %-24s NOT in this index: P5 drops it without a word.%s\n' "$k" "$(near "$k")"; fi
    done
    case "$(echo $SENT)" in "user_codec user_duration user_imagesize") echo "These are the three exiftool-sh.map fills.";; esac
    [ $miss = 0 ] || exit 1
    exit 0
fi

# --- check a map -----------------------------------------------------------------------------
check_map() {  # check_map FILE
    local out k f i bad=0
    out=$(/bin/bash "$MD" --check-map "$1") || { echo "$out"; bad=1; }
    while read -r f k; do
        if ! i=$(index_of "$k"); then bad=1; echo "  $f -> $k: NOT in index $INDEX. P5 drops it without a word.$(near "$k")"
        elif [ "${TYPES[$i]}" = N ]; then
            case "$f" in width|height|channels|sample_rate|fps|duration_s) echo "  $f -> $k (${LABELS[$i]})";;
                *) bad=1; echo "  $f -> $k: a number field, and $f is text.";; esac
        else echo "  $f -> $k (${LABELS[$i]})"; fi
    done < <(printf '%s\n' "$out" | sed -nE 's/^  ([a-z_]+) -> ([A-Za-z0-9_]+)$/\1 \2/p')
    [ $bad = 0 ] && echo "OK: every field is in index $INDEX."
    return $bad
}
if [ "$MODE" = check ]; then
    # The full path, so that mdscraper.sh does not look beside itself.
    case "$ARG" in /*) ;; *) ARG="$PWD/$ARG";; esac
    check_map "$ARG"; exit $?
fi

# --- suggestions -----------------------------------------------------------------------------
# Only whole names or whole labels are matched: "Resolution Unit" is not a resolution.
words_for() {
    case "$1" in
        kind) echo "ctkind mediakind kind";; frame_size) echo "ctframe framesize imagesize picturesize dimensions resolution";;
        width) echo "width imagewidth framewidth";; height) echo "height imageheight frameheight";;
        codec) echo "codec videocodec codecs";; fps) echo "ctfps fps framerate videoframerate";;
        duration_s) echo "durations durationseconds durationsec";; duration_text) echo "duration length";;
        start_tc) echo "cttc starttc starttimecode timecode";;
        capture_date) echo "ctdate capturedate shootdate shotdate datetimeoriginal recorddate";;
        make) echo "make cameramake";; model) echo "model cameramodel";; camera) echo "ctcamera camera cameraname";;
        reel) echo "ctreel reel reelname";; audio_codec) echo "audiocodec audioformat";;
        sample_rate) echo "samplerate audiosamplerate";; channels) echo "channels audiochannels";;
        main_codec) echo "ctcodec maincodec mediacodec";; duration_hms) echo "ctdur durationhms";; audio_summary) echo "ctaudio audiosummary";;
    esac
}
plain() { printf '%s' "$1" | tr 'A-Z' 'a-z' | tr -cd 'a-z0-9'; }
NAMES=(); LABS=(); i=0
while [ $i -lt ${#FIELDS[@]} ]; do NAMES+=("$(plain "${FIELDS[$i]#user_}")"); LABS+=("$(plain "${LABELS[$i]}")"); i=$((i+1)); done
suggest() {  # in SUGGEST: a field not used yet, its name matched first, then its label
    local w i pass f
    SUGGEST=""
    for pass in name label; do for w in $(words_for "$1"); do
        i=0; while [ $i -lt ${#FIELDS[@]} ]; do
            if [ $pass = name ]; then f=${NAMES[$i]}; else f=${LABS[$i]}; fi
            if [ "$f" = "$w" ] && ! protected "${FIELDS[$i]}" && [ "${TYPES[$i]}" != N ]; then
                case " $USED " in *" ${FIELDS[$i]} "*) ;; *) SUGGEST=${FIELDS[$i]}; return;; esac
            fi
            i=$((i+1))
        done
    done; done
}
# CopyTrust's facts first: its fields are labelled Codec and Duration, which the plain facts would take by label.
FIRST="main_codec duration_hms audio_summary"
FACTS="$FIRST $(/bin/bash "$MD" --facts | grep -vxE "${FIRST// /|}")"
HEAD="# Map for index $INDEX, made by mdscraper-map.sh on $(date +%F). fact=field, as P5 stores the field."
if [ "$MODE" = suggest ]; then
    echo "$HEAD"; USED=""
    for f in $FACTS; do suggest "$f"; [ -n "$SUGGEST" ] && { echo "$f=$SUGGEST"; USED="$USED $SUGGEST"; } || echo "# $f="; done
    index_of description >/dev/null && echo "# source_path=description"
    exit 0
fi

# --- choose ----------------------------------------------------------------------------------
echo "Index $INDEX: ${#FIELDS[@]} fields"; echo
i=0; while [ $i -lt ${#FIELDS[@]} ]; do
    printf '%4d  %-36s %-26s %s\n' $((i+1)) "${FIELDS[$i]}" "${LABELS[$i]}" "$(protected "${FIELDS[$i]}" && echo 'not for facts')"; i=$((i+1))
done
echo; echo "For each fact: Return takes the suggestion (or none), a number or a field name chooses, - is none, q stops."
echo
LINES_OUT=(); USED=""; stopped=""
for f in $FACTS; do
    suggest "$f"
    while :; do
        printf '  %-14s [%s] ' "$f" "${SUGGEST:-none}"; IFS= read -r a || { a=q; echo; }
        a=${a//[[:space:]]/}; pick=""
        case "$a" in
            q|Q) stopped=1; break 2;;
            '') pick="$SUGGEST";;
            -) ;;
            *[!0-9]*) index_of "$a" >/dev/null && pick="$a" || { echo "    No such field."; continue; };;
            *) n=$((10#$a)); [ ${#a} -le 5 ] && [ "$n" -ge 1 ] && [ "$n" -le ${#FIELDS[@]} ] && pick=${FIELDS[$((n-1))]} || { echo "    No such number."; continue; };;
        esac
        if [ -n "$pick" ]; then
            protected "$pick" && { echo "    $pick is never written from a file."; continue; }
            case " $USED " in *" $pick "*) echo "    $pick is already used."; continue;; esac
            USED="$USED $pick"; LINES_OUT+=("$f=$pick")
        fi
        break
    done
done
if [ -z "$stopped" ] && index_of description >/dev/null; then
    echo; echo "Send each file's full path to description? It should replace a note typed for a job in P5's web"
    printf 'interface, so only for plans driven by an app such as P5 Archive Manager. [no] '; IFS= read -r a || a=""
    case "$a" in y|Y|yes|Yes|YES) LINES_OUT+=("source_path=description");; esac
fi
[ -z "$stopped" ] || { echo "Stopped. Nothing was written."; exit 1; }
[ ${#LINES_OUT[@]} -gt 0 ] || { echo "No field was chosen. Nothing was written."; exit 1; }
umask 022
( set -C; { echo "$HEAD"; printf '%s\n' "${LINES_OUT[@]}"; } > "$ARG" ) 2>/dev/null || { echo "Could not write $ARG" >&2; exit 1; }
chmod 644 "$ARG"
echo; echo "Wrote $ARG"
case "$ARG" in /*) ;; *) ARG="$PWD/$ARG";; esac
check_map "$ARG"
