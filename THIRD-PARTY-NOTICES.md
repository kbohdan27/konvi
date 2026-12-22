# Third-party notices

Konvi itself is MIT-licensed (see `LICENSE`). Release packages also contain the
following third-party software, which keeps its own license.

## FFmpeg (ffmpeg, ffprobe)

Konvi runs FFmpeg as a **separate program** (it starts `ffmpeg.exe` / `ffprobe.exe`
as child processes and does not link to FFmpeg libraries).

| Package | Build | Version | License |
|---|---|---|---|
| Windows | gyan.dev "essentials" build — https://www.gyan.dev/ffmpeg/builds/ | 9.1 | GNU GPL v3 or later (`--enable-gpl --enable-version3`) |
| macOS | martin-riedl.de static build — https://ffmpeg.martin-riedl.de/ | 9.1 | GNU GPL v3 or later (`--enable-gpl --enable-version3`) |

- FFmpeg is a trademark of Fabrice Bellard, originator of the FFmpeg project. Website: https://ffmpeg.org
- The full license text is shipped next to the binaries as `ffmpeg-LICENSE.txt`.
- **Source code.** The complete corresponding source code for the FFmpeg binaries
  in each Konvi release is attached to that release on GitHub
  (`ffmpeg-9.1-source.tar.xz`, from https://ffmpeg.org/releases/). The build
  configurations are printed by `ffmpeg -version`. On request, the author will
  provide the same source for at least three years after the release — open an
  issue in the GitHub repository.
- The FFmpeg binaries are unmodified copies of the builds listed above.

## Inter typeface (branding images only)

The logo and banner images in `website/img/` use Inter by Rasmus Andersson,
licensed under the SIL Open Font License 1.1 — https://rsms.me/inter/.
The font itself is not distributed with Konvi.
