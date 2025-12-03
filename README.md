`wav2flac.sh` is a portable Bash script for converting WAV audio files to FLAC format using `ffmpeg`. It works on Termux (Android), Linux, and macOS, offering options for recursive conversion, interactive file selection, compression control, and optional removal of the original WAV files.

---

## Features

- Converts single files or entire directories of WAV files to FLAC.
- Supports recursive folder scanning.
- Optional interactive file selection via `fzf`.
- Move original WAV files to Trash after conversion.
- Displays metadata (title, artist, album) and file size before conversion.
- Progress display with time, percentage, and speed.
- Configurable FLAC compression level (0–8).

---

## Installation

1. Ensure `ffmpeg` and `ffprobe` are installed:

**Termux**:
```bash
pkg install ffmpeg
````

**Debian/Ubuntu**:

```bash
sudo apt install ffmpeg
```

**Arch Linux**:

```bash
sudo pacman -S ffmpeg
```

**macOS**:

```bash
brew install ffmpeg
```

2. Make the script executable:

```bash
chmod +x wav2flac.sh
```

3. Run the script:

```bash
./wav2flac.sh [options] [file_or_directory]
```

---

## Usage

```bash
Usage: ./wav2flac.sh [options] [file.wav|directory]

Options:
  --pick, --select       Choose files interactively via fzf
  --force                Overwrite existing FLAC files
  --level N              Set FLAC compression level (0–8)
  --compression N        Same as --level
  --dry-run              Show actions without converting
  --remove-source        Move original WAV to Trash
  --recursive            Convert WAV files in subdirectories
  --help                 Show this help
```

---

## Why FLAC Compression Only Goes Up to Level 8

FLAC levels 0–8 all produce identical audio quality; the difference is file size versus encoding time. Levels above 8 would save almost no additional space but would take significantly longer to encode, so the FLAC format caps compression at 8. Level 5–8 already provides near-maximum compression with efficient performance.

---

## Examples

Convert all WAV files in the current directory with default settings:

```bash
./wav2flac.sh .
```

Convert recursively with maximum compression:

```bash
./wav2flac.sh --recursive --level 8 /path/to/music
```

Select files interactively:

```bash
./wav2flac.sh --pick
```

Move original WAV files to Trash after conversion:

```bash
./wav2flac.sh --remove-source /path/to/files
```

---

## Notes

* For interactive file selection, `fzf` is required.
* On Android (Termux), moved files go to `$HOME/storage/shared/Trash`.
* macOS uses Finder for trashing files.
* Linux defaults to `$XDG_DATA_HOME/Trash/files` or `~/.local/share/Trash/files`.

