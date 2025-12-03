#!/usr/bin/env bash
# wav2flac.sh — WAV → FLAC converter (Termux / Linux / macOS)

set -o pipefail
shopt -s nullglob

SCRIPT_PATH="$(realpath "$BASH_SOURCE" 2>/dev/null || printf "%s" "$BASH_SOURCE")"

# -------------------------
# Defaults / flags
# -------------------------
FORCE=false
DRY_RUN=false
REMOVE_SOURCE=false
RECURSIVE=false
NO_COLOR=false
PICK_MODE=false
COMPRESSION_LEVEL=5

INDEX=0    # <-- new correct file counter

# Colors
CYAN="\e[36m"
GREEN="\e[32m"
YELLOW="\e[33m"
RED="\e[31m"
NC="\e[0m"

err(){ printf "%s\n" "$*" >&2; }

# -------------------------
# Dependency checks
# -------------------------
check_deps() {
    local missing=()

    # Required tools
    for cmd in ffmpeg ffprobe; do
        command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
    done

    if (( ${#missing[@]} > 0 )); then
        echo "Missing required tools: ${missing[*]}"
        echo "Install with:"
        echo "  Termux: pkg install ffmpeg"
        echo "  Debian/Ubuntu: sudo apt install ffmpeg"
        echo "  Arch: sudo pacman -S ffmpeg"
        echo "  macOS: brew install ffmpeg"
        exit 1
    fi

    # Optional tools
    if $PICK_MODE && ! command -v fzf >/dev/null 2>&1; then
        echo "fzf not found — picker disabled."
        PICK_MODE=false
    fi

    # Optional trash utility (best effort)
    if $REMOVE_SOURCE && ! command -v trash-put >/dev/null 2>&1; then
        echo "trash-put not found — fallback to manual Trash directory."
    fi
}

check_deps

# -------------------------
# Helpers
# -------------------------
hr_size() {
    local b=$1
    if (( b < 1024 )); then
        printf "%dB" "$b"
    elif (( b < 1048576 )); then
        awk -v n="$b" 'BEGIN { printf "%.1fK", n/1024 }'
    elif (( b < 1073741824 )); then
        awk -v n="$b" 'BEGIN { printf "%.1fM", n/1048576 }'
    else
        awk -v n="$b" 'BEGIN { printf "%.1fG", n/1073741824 }'
    fi
}


display_metadata() {
    local file="$1"
    echo -e "${CYAN}File:${NC} $(basename "$file")"
    echo -e "${CYAN}Folder:${NC} $(dirname "$file")"

    local dur
    dur=$(ffprobe -v error -show_entries format=duration \
        -of default=noprint_wrappers=1:nokey=1 "$file")

    if [[ -n "$dur" && "$dur" != "N/A" ]]; then
        local sec=$(printf "%.0f" "$dur")
        local h=$((sec/3600))
        local m=$(((sec%3600)/60))
        local s=$((sec%60))
        if ((h>0)); then
            printf "Duration: %d:%02d:%02d | " "$h" "$m" "$s"
        else
            printf "Duration: %02d:%02d | " "$m" "$s"
        fi
    fi

    local bytes
    bytes=$(stat -c%s "$file" 2>/dev/null || stat -f%z "$file")
    printf "Size: %s\n" "$(hr_size "$bytes")"

    local title artist album
    title=$(ffprobe -v quiet -show_entries format_tags=title  -of csv=p=0 "$file")
    artist=$(ffprobe -v quiet -show_entries format_tags=artist -of csv=p=0 "$file")
    album=$(ffprobe -v quiet -show_entries format_tags=album  -of csv=p=0 "$file")

    [[ -n "$title" ]]  && echo "🎵 Title:  $title"
    [[ -n "$artist" ]] && echo "👤 Artist: $artist"
    [[ -n "$album" ]]  && echo "💿 Album:  $album"
}

if [[ "$1" == "--meta" ]]; then
    display_metadata "$2"
    exit 0
fi

recyclebin() {
    local file="$1"
    local base="$(basename "$file")"

    if [[ "$PREFIX" == *com.termux* ]]; then
        local trash="$HOME/storage/shared/Trash"
        mkdir -p "$trash"
        mv "$file" "$trash/$base" 2>/dev/null && return 0
        return 1
    fi

    if [[ "$OSTYPE" == "darwin"* ]]; then
        osascript -e "tell application \"Finder\" to delete POSIX file \"${file}\"" \
            >/dev/null 2>&1 && return 0
        return 1
    fi

    if command -v trash-put >/dev/null 2>&1; then
        trash-put "$file" >/dev/null 2>&1 && return 0
        return 1
    fi

    local trash_dir="${XDG_DATA_HOME:-$HOME/.local/share}/Trash/files"
    mkdir -p "$trash_dir"
    mv "$file" "$trash_dir/$base" 2>/dev/null && return 0

    return 1
}

get_size_stable() {
    local f="$1"
    local last=0 cur=0
    for _ in {1..5}; do
        cur=$(stat -c%s "$f" 2>/dev/null || stat -f%z "$f")
        if [[ "$cur" -gt 0 && "$cur" -eq "$last" ]]; then break; fi
        last="$cur"
        sleep 1
    done
    echo "$cur"
}

ffmpeg_progress() {
    local infile="$1"
    local outfile="$2"

    local total_seconds
    total_seconds=$(ffprobe -v error -show_entries format=duration \
        -of default=noprint_wrappers=1:nokey=1 "$infile")
    total_seconds=${total_seconds:-0}

    ffmpeg -i "$infile" -map_metadata 0 -compression_level "$COMPRESSION_LEVEL" "$outfile" \
        -y -nostats -loglevel error -progress pipe:2 2>&1 \
    | stdbuf -o0 tr '\r' '\n' \
    | while IFS='=' read -r key value; do
        case "$key" in
            out_time_ms)
                local out_sec
                out_sec=$(awk -v v="$value" 'BEGIN { printf "%.3f", v/1000000 }')
                local sec_int=$(printf "%.0f" "$out_sec")
                local hh=$((sec_int/3600))
                local mm=$(((sec_int%3600)/60))
                local ss=$((sec_int%60))

                LAST_TIME=$(printf "%02d:%02d:%02d (%ds)" "$hh" "$mm" "$ss" "$sec_int")

                if [[ "$total_seconds" != "0" ]]; then
                    LAST_PCT=$(awk -v t="$total_seconds" -v o="$out_sec" 'BEGIN {
						    if (t == 0) print 0;
 						   else printf "%.0f", (o*100)/t;
					}')

                else
                    LAST_PCT=0
                fi
                ;;
            speed)
                printf "\rTime: %s Speed: %s (%3s%%)" \
                    "${LAST_TIME:-00:00:00 (0s)}" "$value" "${LAST_PCT:-0}"
                ;;
            progress)
                [[ "$value" == "end" ]] && printf "\r%-100s\n" "Finished"
                ;;
        esac
    done
}

# -------------------------
# convert_file()
# -------------------------
convert_file() {
    local infile="$1"
    local outfile="${infile%.wav}.flac"

    # Correct file counter
    ((INDEX++))
    echo -e "${CYAN}(File $INDEX of $TOTAL)${NC}"

    display_metadata "$infile"
    echo -e "${CYAN}Converting:${NC} $(basename "$infile") → $(basename "$outfile")"

    if $DRY_RUN; then
        echo -e "${YELLOW}[Dry run]${NC} Would convert."
        ((SKIPPED++))
        echo "------------------------------"
        return
    fi

    if $FORCE || [[ ! -f "$outfile" ]]; then
        ffmpeg_progress "$infile" "$outfile"

        local ws fs
        ws=$(get_size_stable "$infile")
        fs=$(get_size_stable "$outfile")

        local saved
        if (( ws == 0 )); then
            saved=0
        else
            saved=$(awk -v fs="$fs" -v ws="$ws" 'BEGIN {
            	    if (ws == 0) print 0;
 				   else printf "%.0f", 100 - (fs*100/ws);
		}')

        fi

        echo -e "${GREEN}Done:${NC} $(basename "$outfile")"
        echo "File size: WAV=$(hr_size "$ws") → FLAC=$(hr_size "$fs") (${saved}%)"

        ((CONVERTED++))
    else
        echo -e "${YELLOW}Skipping existing file:${NC} $(basename "$outfile")"
        ((SKIPPED++))
    fi

    # remove source
    if $REMOVE_SOURCE; then
        if recyclebin "$infile"; then
            echo -e "${YELLOW}Moved to Trash:${NC} $(basename "$infile")"
        else
            echo -e "${RED}Failed to Trash:${NC} $(basename "$infile")"
        fi
    fi

    echo "------------------------------"
}

# -------------------------
# fzf picker
# -------------------------
pick_files_fzf() {
    if command -v fzf >/dev/null 2>&1; then
        mapfile -t selected < <(
            find . -type f -name "*.wav" |
            fzf --multi --height 60% \
                --preview "$SCRIPT_PATH --meta {}" \
                --preview-window=right:50%:wrap
        )

        [[ ${#selected[@]} -eq 0 ]] && exit 0

        TOTAL=${#selected[@]}
        for f in "${selected[@]}"; do convert_file "$f"; done

    else
        echo "fzf not found — simple mode"
        read -p "Enter files: " -r -a files

        TOTAL=${#files[@]}
        for f in "${files[@]}"; do convert_file "$f"; done
    fi

    echo -e "\nConversion complete!"
    exit 0
}

# -------------------------
# Usage
# -------------------------
usage() {
cat <<EOF
Usage: $0 [options] [file.wav|directory]

Options:
  --pick, --select       Choose files via fzf
  --force                Overwrite existing FLAC
  --level N              Set FLAC compression level (0–8)
  --compression N        Same as --level
  --dry-run              Show actions only
  --remove-source        Move source WAV to Trash
  --recursive            Search subdirectories
  --help                 Show this help
EOF
}

# -------------------------
# Argument parsing
# -------------------------
# -------------------------
# Argument parsing
# -------------------------
ARGS=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --pick|--select)
            PICK_MODE=true; shift ;;
        --force)
            FORCE=true; shift ;;
        --dry-run)
            DRY_RUN=true; shift ;;
        --remove-source)
            REMOVE_SOURCE=true; shift ;;
        --recursive)
            RECURSIVE=true; shift ;;
        --compress|--level)
            if [[ -n "$2" && "$2" =~ ^[0-8]$ ]]; then
                COMPRESSION_LEVEL="$2"
                shift 2
            else
                err "Invalid compression value. Must be 0–8."
                exit 1
            fi
            ;;
        --help|-h)
            usage; exit 0 ;;
        *)
            ARGS+=("$1"); shift ;;
    esac
done


# fzf mode
$PICK_MODE && pick_files_fzf

TARGET="${ARGS[0]:-.}"
FILES=()

if [[ -f "$TARGET" ]]; then
    FILES+=("$TARGET")
elif [[ -d "$TARGET" ]]; then
    if $RECURSIVE; then
        while IFS= read -r -d '' f; do FILES+=("$f"); done \
            < <(find "$TARGET" -type f -name "*.wav" -print0)
    else
        for f in "$TARGET"/*.wav; do [[ -f "$f" ]] && FILES+=("$f"); done
    fi
fi

TOTAL=${#FILES[@]}

[[ $TOTAL -eq 0 ]] && { echo "No WAV files."; exit 0; }

echo "Starting  WAV → FLAC conversion..."
echo

for wav in "${FILES[@]}"; do convert_file "$wav"; done

echo
echo "Conversion complete!"
echo "Total: $TOTAL"
echo "Converted: $CONVERTED"
echo "Skipped:   $SKIPPED"

exit 0
