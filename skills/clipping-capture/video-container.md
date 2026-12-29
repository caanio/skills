# Video without a browser

Version: 1.1.1 | Date: 2026-12-29

Reads a public video's captions and metadata, and with the user's ok its picture, from a throwaway container:
no browser, no tool installed on the host. Docker is the only tool needed.
**No Docker** = not installed, or its daemon down; **Docker reachable** is the opposite.
No Docker → the browser route in `SKILL.md` step 2.

## Rules for every run

- One container per run: `docker run --rm -v "$work":/work -w /work python:3.12-slim sh -c '<script>' _ '<URL>' …`,
  with `work=$(mktemp -d)` made fresh for each run, so every container mounts a new empty folder.
  Downloads land in `/work` and nowhere else.
- Every value that reaches a command is untrusted, wherever it came from (pasted text, the video's own data, anyone's typing):
  - the URL starts with `https://` and holds only letters, digits and `._~:/?&=%+#@-`;
  - language codes hold only letters, digits, `-` and `,`; a format id holds only letters, digits and `-`; a frame interval is digits.
  A value that fails its check stops the run and goes to the user. Each value travels as an argument after the script
  and is read there as `"$1"`, `"$2"`, `"$3"`, the URL behind `--`, so no quoting is ever reopened.
- Local images stay as they are: run one, never rebuild, retag or remove it. A missing image is pulled once;
  that is the only thing this route adds to the host, and the reply names it. `yt-dlp` and `ffmpeg` install inside the container.
- Part 1 and Part 2's format list download no video file and run without asking. The video download waits for the user's ok:
  the ask names the video, the chosen format with its size from the format list, and says the file and frames are deleted afterwards.
- Done = the clipping is written and no `$work` of this video is left: each run's folder is removed once its output is read
  (list its contents first). A clipping keeps a text outline, never frames or the video file.

## Part 1: captions and metadata

```
docker run --rm -v "$work":/work -w /work python:3.12-slim sh -c '
  pip install -q yt-dlp &&
  yt-dlp --skip-download --write-info-json --write-subs --write-auto-subs --ignore-errors \
    --sub-langs "$2" --sub-format vtt -o "%(id)s" -- "$1"' _ '<URL>' '<codes>'
```

`<codes>` are exact language codes, comma-joined, the video's own language first (for example `zh-TW,en`).
Done = `/work` holds one `<video-id>.<code>.vtt` per code the video offers, or "no captions" is recorded,
and `<video-id>.info.json` exists.
A code the video lacks writes no file: read the `subtitles` and `automatic_captions` keys of `info.json`
and run again with the video's own language (never a machine-translated track) before recording "no captions".
Part 1 *completed* once `<video-id>.info.json` exists, whatever captions it found.
No `info.json` after the run (the image pull, `pip install` or the network failed, the container exited early) = Part 1 *failed*:
part 2 is not offered, since it runs the same container chain; the browser route of `SKILL.md` step 2 takes over.
Read the whole `.vtt`; of `info.json` read only title, channel, upload_date, duration, chapters and description
(the file runs near 1 MB, so print those fields instead of opening it).
The clipping summarises the captions section by section, never copying them whole (`SKILL.md` step 3, its exception for example prompts included).

⚠️ Recorded 2026-12-13 on public YouTube videos; other hosts not tried.
- `--dump-single-json` implies simulate: it printed the JSON and wrote no `.vtt`. Use `--write-info-json`.
- A pattern such as `en.*` or `zh.*` also matches the machine-translated tracks (`en-de`, `zh-Hans-zh-TW`), which answered HTTP 429;
  without `--ignore-errors` that stopped the run before `info.json` was written. Name exact codes.
- In the browser, fetching the caption URL from the page returned an empty body; only the opened "show transcript" panel gave text,
  read from the page in pieces because the tool output is truncated.

## Part 2: the picture

Reached when Part 1 completed and left no captions, or when the captions lean on the screen (code, slides, "as you can see").
Listing the formats comes first and downloads nothing; the video download waits for the user's ok.

1. List the formats:
   ```
   docker run --rm -v "$work":/work -w /work python:3.12-slim sh -c '
     pip install -q yt-dlp && yt-dlp -F -- "$1"' _ '<URL>'
   ```
   Pick a video-only mp4 near 480p (silent, small). Format ids differ per video: `135` worked on one video where `18` was unavailable.
   The list only prints, so its folder holds nothing; remove it. Then ask the user, as the rules above say.
   A failed format list ends part 2 with no ask. A no, or any other step of part 2 that fails → "When part 2 does not happen" below.
2. After the ok, one container does the rest, in a new `$work`; `<format>` is the chosen format id and `<N>` the frame interval in seconds:
   ```
   docker run --rm -v "$work":/work -w /work python:3.12-slim sh -c '
     pip install -q yt-dlp && apt-get update -qq && apt-get install -y -qq ffmpeg &&
     yt-dlp -f "$2" -o video.mp4 -- "$1" &&
     ffmpeg -i video.mp4 -vf "fps=1/$3,scale=960:-1" frame_%03d.jpg' _ '<URL>' '<format>' '<N>'
   ```
   `<N>` = 3 with no captions (the interval `SKILL.md` step 2 gives for frames), 40 when captions carry the content and the frames add the screen.
3. View every frame from the first to the last, then write the outline. Done = the last frame viewed, then its `$work` removed.

⚠️ In the slim image the package lists are empty: `apt-get install -s` (a dry run) alone answered `Unable to locate package ffmpeg`;
after `apt-get update` the same install resolved and a real run installed ffmpeg. Recorded 2026-12-13.

## When part 2 does not happen

The user declines the download, any step of part 2 fails (the format list, the download, the `ffmpeg` cut),
Part 1 failed, or there is no Docker.
This paragraph says what follows; `SKILL.md` repeats the routing and the captions-only outcome, step 1 points here,
and the table below only gives the lines.
- No captions, or captions never fetched (Part 1 failed, no Docker): the browser route of `SKILL.md` step 2
  (its transcript, else play the video and capture frames), when a browser is reachable and opens the page;
  otherwise the table's `not read` row that fits: `no captions` once the captions were checked (Part 1 completed, or the browser looked),
  `captions not checked` when neither did.
  The browser route reads the transcript before it takes frames, so a browser that opened the page has checked the captions.
- Captions that lean on the screen: Part 1's line stands, as the table's first row says.

## The Basics `Video:` line

| What was read | Line |
|---|---|
| Captions only (Part 1 or a browser), also screen-leaning ones when part 2 did not happen | `yes, read — captions only, visuals not seen` |
| Captions present, frames from part 2 or a browser | `yes, read — captions plus frames every ~<N> s, not continuous` |
| Part 2 only, no captions | `yes, read — frames every ~3 s, audio not heard` (the file is silent) |
| No captions, part 2 did not happen (declined, failed, Part 1 failed or no Docker), frames from a browser | `yes, read — frames every ~3 s, audio <heard / not heard>` |
| No captions (checked by Part 1 or the browser), part 2 did not happen, no frames either | `yes, not read — no captions, <download declined / part 2 failed / Part 1 failed / no Docker>` |
| No container fetched captions (Part 1 failed or no Docker), and the browser did not check them (none reachable, or the page would not open) | `yes, not read — captions not checked, <Part 1 failed / no Docker>, browser <not reachable / page would not open>` |

Capture method in Basics keeps naming how the page was read. A video that was read adds `; video: <method>` to it:
`yt-dlp in a container` when a container produced its captions or frames, `browser` when only a browser did,
`yt-dlp in a container + browser` when both did. A video not read adds nothing: its `Video:` line already says so.
With Docker reachable and Part 1 completed, a video with no captions, or with captions that lean on the screen,
gets Part 2's ask once the format list is in hand; a failed Part 1 or a failed format list means no ask.
When nothing readable is left, the video goes at the top of the reply, as `SKILL.md` step 2's unreadable-video bullet says.
