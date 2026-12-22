#!/bin/bash
# Конвертер H.265 -> H.264 (Mac). Використання:
#   convert.sh --list <файли/папки...>   -> друкує список відео (по порядку)
#   convert.sh <файл>                     -> конвертує один файл у підпапку H264
DIR="$(cd "$(dirname "$0")" && pwd)"
FF="$DIR/ffmpeg"; FP="$DIR/ffprobe"
EXT='mov|mp4|m4v|mkv|avi|mts|m2ts|3gp|hevc|webm'
xattr -dr com.apple.quarantine "$DIR" 2>/dev/null

# Повідомлення про помилки мовою програми (KONVI_LANG = uk / en / pl)
msg() { case "${KONVI_LANG:-uk}" in en) echo "$2";; pl) echo "$3";; *) echo "$1";; esac; }

if [ "$1" = "--durations" ]; then   # тривалість кожного файлу в секундах, по рядку
  shift
  for f in "$@"; do
    d=$("$FP" -v error -show_entries format=duration -of default=nw=1:nk=1 "$f" 2>/dev/null | cut -d. -f1)
    [[ "$d" =~ ^[0-9]+$ ]] || d=0; echo "$d"
  done
  exit 0
fi
if [ "$1" = "--dest" ]; then
  f="$HOME/Library/Application Support/Konverter H264/dest"
  [ -f "$f" ] && cat "$f"; exit 0
fi
if [ "$1" = "--set-dest" ]; then
  d="$HOME/Library/Application Support/Konverter H264"; mkdir -p "$d"
  if [ -n "$2" ]; then printf '%s' "${2%/}" > "$d/dest"; else rm -f "$d/dest"; fi; exit 0
fi
if [ "$1" = "--list" ]; then
  shift
  for p in "$@"; do
    if [ -d "$p" ]; then
      find "$p" -maxdepth 1 -type f ! -name '.*' | grep -iE "\.($EXT)$" | LC_ALL=C sort
    elif echo "$p" | grep -qiE "\.($EXT)$"; then
      echo "$p"
    fi
  done
  exit 0
fi

SRC="$1"
# Куди зберігати: папка з налаштувань або «H264» поруч з оригіналом
DEST_FILE="$HOME/Library/Application Support/Konverter H264/dest"
DEST=""; [ -f "$DEST_FILE" ] && DEST="$(cat "$DEST_FILE")"
if [ -n "$DEST" ]; then OUTDIR="$DEST"; else OUTDIR="$(dirname "$SRC")/H264"; fi
mkdir -p "$OUTDIR" 2>/dev/null
[ -d "$OUTDIR" ] && [ -w "$OUTDIR" ] || { echo "$(msg "Не можу записати в папку" "Can’t write to the folder" "Nie można zapisać w folderze"): $OUTDIR" >&2; exit 4; }

# У спільній папці не перезаписуємо чужий файл з такою самою назвою
uniq_out() {
  [ -z "$DEST" ] && return
  local base="${OUT%.*}" ext="${OUT##*.}" n=2
  while [ -e "$OUT" ]; do OUT="$base ($n).$ext"; n=$((n+1)); done
}
NAME="$(basename "$SRC")"; BASE="${NAME%.*}"; E="$(echo "${NAME##*.}" | tr 'A-Z' 'a-z')"
case "$E" in mov) FMT=mov;; mkv) FMT=matroska;; *) FMT=mp4; NAME="$BASE.mp4";; esac
OUT="$OUTDIR/$NAME"
TMP="$OUTDIR/.tmp_$$_$NAME"
trap 'rm -f "$TMP"' EXIT

probe() { "$FP" -v error -select_streams "$1" -show_entries "$2" -of default=nw=1:nk=1 "$SRC" | head -1; }
VCODEC=$(probe v:0 stream=codec_name)
ACODEC=$(probe a:0 stream=codec_name)
TRC=$(probe v:0 stream=color_transfer)
VBR=$(probe v:0 stream=bit_rate)
[ -z "$VBR" ] || [ "$VBR" = "N/A" ] && VBR=$("$FP" -v error -show_entries format=bit_rate -of default=nw=1:nk=1 "$SRC")

[ -z "$VCODEC" ] && { echo "$(msg "Це не відео або файл пошкоджений" "Not a video or the file is damaged" "To nie wideo lub plik jest uszkodzony")" >&2; exit 2; }

finish() { uniq_out; mv -f "$TMP" "$OUT" && touch -r "$SRC" "$OUT"; }

# Не даємо Маку заснути, поки йде конвертація
/usr/bin/caffeinate -i -w $$ >/dev/null 2>&1 &

# Перевірка місця на диску. $1 = скільки потрібно байт
check_space() {
  local need=$1 avail
  avail=$(( $(df -k "$OUTDIR" | awk 'NR==2{print $4}') * 1024 ))
  if (( avail < need + 1000000000 )); then
    echo "$(msg "Мало місця на диску: потрібно" "Not enough disk space: need" "Za mało miejsca na dysku: potrzeba") ~$(( need/1000000000 + 1 )) GB, $(msg "вільно" "free" "wolne") $(( avail/1000000000 )) GB" >&2; exit 3
  fi
  if (( need > 3900000000 )); then
    local dev; dev=$(df "$OUTDIR" | awk 'NR==2{print $1}')
    if /usr/sbin/diskutil info "$dev" 2>/dev/null | grep -qiE "Type \(Bundle\):[[:space:]]*msdos"; then
      echo "$(msg "Диск у форматі FAT32 не вміщує файли понад 4 ГБ. Збережіть відео на інший диск." "FAT32 drives can’t hold files over 4 GB. Save to another drive." "Dysk FAT32 nie mieści plików powyżej 4 GB. Zapisz na innym dysku.")" >&2; exit 3
    fi
  fi
}
SIZE=$(stat -f %z "$SRC")
DUR=$("$FP" -v error -show_entries format=duration -of default=nw=1:nk=1 "$SRC" | cut -d. -f1)
[[ "$DUR" =~ ^[0-9]+$ ]] || DUR=0

# Вже H.264 — просто копіюємо, щоб нічого не втратити
if [ "$VCODEC" = "h264" ]; then check_space $SIZE; OUT="$OUTDIR/$(basename "$SRC")"; cp -p "$SRC" "$TMP" && finish; exit $?; fi

# Звук: AAC/MP3 копіюємо без змін, інше — у AAC 320k
case "$ACODEC" in aac|mp3|"") AOPT=(-c:a copy);; *) AOPT=(-c:a aac -b:a 320k);; esac

# HDR (iPhone Dolby Vision/HLG) -> нормальні кольори SDR
HDR=0; VF="format=yuv420p"
case "$TRC" in arib-std-b67|smpte2084) HDR=1;; esac
VF_HDR="colorspace=all=bt709:iall=bt2020:itrc=bt2020-10:format=yuv420p"

# Бітрейт H.264 = 2x від H.265 (так якість не падає), мінімум 12, максимум 200 Мбіт/с
[[ "$VBR" =~ ^[0-9]+$ ]] || VBR=20000000
BR=$(( VBR * 2 )); (( BR < 12000000 )) && BR=12000000; (( BR > 200000000 )) && BR=200000000

EST=$(( BR / 8 * DUR * 11 / 10 )); (( EST < SIZE * 2 )) && EST=$(( SIZE * 2 ))
[ $HDR = 1 ] && EST=$(( EST * 2 ))
check_space $EST

# Вікно програми просить прогрес (KH_PROGRESS=1): ffmpeg друкує out_time_us=… у stdout
PROG=(); [ -n "$KH_PROGRESS" ] && PROG=(-nostats -progress pipe:1)
COMMON=(-hide_banner -loglevel error -nostdin -y "${PROG[@]}" -i "$SRC" -map 0:v:0 -map "0:a?" -map_metadata 0 -fps_mode passthrough)
TAIL=("${AOPT[@]}" -movflags +faststart+use_metadata_tags -f $FMT)
[ "$FMT" = matroska ] && TAIL=("${AOPT[@]}" -f matroska)

run() {  # $1 = фільтр
  # 1) апаратне кодування Mac (швидко)
  "$FF" "${COMMON[@]}" -vf "$1" -c:v h264_videotoolbox -profile:v high -b:v $BR -maxrate $((BR*3/2)) -bufsize $((BR*2)) -allow_sw 1 "${TAIL[@]}" "$TMP" && return 0
  # 2) запасний варіант — програмне кодування майже без втрат
  "$FF" "${COMMON[@]}" -vf "$1" -c:v libx264 -preset veryfast -crf 17 "${TAIL[@]}" "$TMP"
}
if [ $HDR = 1 ]; then
  # Конвертер Apple правильно переводить HDR у звичайні кольори
  AV="$OUTDIR/.av_$$.mov"
  if [ -n "$KH_PROGRESS" ]; then
    /usr/bin/avconvert -s "$SRC" -p PresetHighestQuality -o "$AV" --replace --progress 2>/dev/null | tr '\r' '\n'
    avrc=${PIPESTATUS[0]}
  else
    /usr/bin/avconvert -s "$SRC" -p PresetHighestQuality -o "$AV" --replace >/dev/null 2>&1; avrc=$?
  fi
  if [ $avrc = 0 ]; then
    "$FF" -hide_banner -loglevel error -nostdin -y -i "$AV" -i "$SRC" -map 0 -map_metadata 1 -c copy -movflags +faststart+use_metadata_tags -f $FMT "$TMP"
    rc=$?; rm -f "$AV"; [ $rc = 0 ] && { finish; exit $?; }
  fi
  rm -f "$AV"
  run "$VF_HDR" && { finish; exit $?; }
fi
run "$VF" || { echo "$(msg "Не вдалося сконвертувати (можливо, файл пошкоджений)" "Conversion failed (the file may be damaged)" "Konwersja nie powiodła się (plik może być uszkodzony)")" >&2; exit 1; }
finish
