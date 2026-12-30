#!/usr/bin/env bash
# Evaluation device test v2.
# Why v2: the v1 run left a "Pixel Launcher isn't responding" ANR dialog on top of the
# screen for the whole session, so every screenshot and UI dump showed the dialog and the
# app's own error text was never captured. v2 suppresses system error dialogs, re-probes the
# failing sites in FOREGROUND mode so the app's own error message is on screen, greps the
# app's logcat for the extractor error, and then runs a host-side yt-dlp control against the
# same URLs to separate an app problem from a datacenter-IP block.
set -u
PKG=com.deniscerri.ytdl
DIR=/sdcard/Download/YTDLnis
mkdir -p out logcat out/media out/ui
APK=$(ls apks/*x86_64*release*.apk 2>/dev/null | head -1)
[ -z "${APK:-}" ] && APK=$(ls apks/*.apk | head -1)
echo "APK: $APK"
adb wait-for-device
adb shell 'while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 2; done'
adb shell settings put global window_animation_scale 0 || true
adb shell settings put global transition_animation_scale 0 || true
adb shell settings put global animator_duration_scale 0 || true
adb shell settings put global hide_error_dialogs 1 || true
adb shell wm dismiss-keyguard || true
adb shell input keyevent 82 || true
adb shell svc power stayon true || true

shot() {
  adb exec-out screencap -p > "out/$1.png"
  adb shell uiautomator dump --compressed /sdcard/ui_$1.xml >/dev/null 2>&1
  adb pull "/sdcard/ui_$1.xml" "out/ui/$1.xml" >/dev/null 2>&1
}
count_media() { adb shell "find $DIR -type f 2>/dev/null | wc -l" | tr -d '\r' ; }
errlog() {
  adb logcat -d 2>/dev/null \
    | grep -iE 'yt-dlp|Sign in to confirm|Unsupported URL|HTTP Error|ExtractorError|ERROR:|Traceback|Error:|failed' \
    | tail -14 | cut -c1-230
}

adb install -r -g "$APK" 2>&1 | tee out/install.txt
adb logcat -c
adb shell am start -n "$PKG/.MainActivity" >/dev/null 2>&1
sleep 12
shot 01-first-launch
echo "=== first launch screenshot captured"

# --- background download of the reference failing case -------------------------
name=youtube_video
url="https://www.youtube.com/watch?v=jNQXAC9IVRw"
before=$(count_media)
echo "--- BACKGROUND $name: $url"
adb logcat -c
adb shell am start -a android.intent.action.SEND -t text/plain \
  --es android.intent.extra.TEXT "'$url'" --es TYPE video --ez BACKGROUND true \
  -n "$PKG/.receiver.ShareActivity" >/dev/null 2>&1
i=0
for i in $(seq 1 20); do
  sleep 4
  now=$(count_media)
  if [ "$now" -gt "$before" ]; then break; fi
done
sleep 6
after=$(count_media)
adb logcat -d > "logcat/$name.txt" 2>/dev/null
echo "RESULT $name files_before=$before files_after=$after waited_s=$((i*4)) new=$((after-before))"
echo "APPLOG $name:"; errlog
shot "dl-$name"

# --- foreground probes: the app's own error message should be on screen -------
probe_fg() {
  nm="$1"; u="$2"; ty="${3:-video}"
  echo "--- FOREGROUND $nm ($ty): $u"
  adb logcat -c
  adb shell am start -a android.intent.action.SEND -t text/plain \
    --es android.intent.extra.TEXT "'$u'" --es TYPE "$ty" --ez BACKGROUND false \
    -n "$PKG/.receiver.ShareActivity" >/dev/null 2>&1
  sleep 35
  shot "fg-$nm"
  echo "FGLOG $nm:"; errlog
  echo "NOTIF $nm:"
  adb shell dumpsys notification --noredact 2>/dev/null \
    | grep -iE 'android\.title=|android\.text=|ytdl' | head -10 | cut -c1-200
  adb shell input keyevent 4 >/dev/null 2>&1
  sleep 3
}

probe_fg youtube_video "https://www.youtube.com/watch?v=jNQXAC9IVRw" video
probe_fg youtube_playlist "https://www.youtube.com/playlist?list=PLFgquLnL59alCl_2TQvOiD5Vgm1hCaGSI" video
probe_fg instagram_reel "https://www.instagram.com/reel/C0zvrCwo8fL/" video

echo "=== file listing with sizes"
adb shell "find $DIR -type f -exec ls -l {} \;" | tee out/file-listing.txt
adb pull "$DIR" out/media 2>&1 | tail -2
echo "=== ffprobe of every downloaded file"
find out/media -type f -print0 2>/dev/null | while IFS= read -r -d '' f; do
  echo "FILE $f ($(stat -c%s "$f") bytes)"
  ffprobe -v error -show_entries stream=codec_type,codec_name,duration -of default=noprint_wrappers=1 "$f" < /dev/null 2>&1 | tr '\n' ' '
  echo ""
done
adb logcat -d > logcat/full-session.txt 2>/dev/null
shot 99-final

# --- host-side yt-dlp control: is it the app, or is it this network? ----------
echo "=== HOST YT-DLP CONTROL"
python3 -m pip install --quiet --disable-pip-version-check -U yt-dlp 2>&1 | tail -3
echo "CTRL_VERSION $(yt-dlp --version 2>&1 | tail -1)"
for u in \
  "https://www.youtube.com/watch?v=jNQXAC9IVRw" \
  "https://www.youtube.com/playlist?list=PLFgquLnL59alCl_2TQvOiD5Vgm1hCaGSI" \
  "https://www.instagram.com/reel/C0zvrCwo8fL/" ; do
  echo "CTRL_URL $u"
  timeout 120 yt-dlp --no-warnings --no-playlist --skip-download \
    --print "%(id)s | %(title)s | %(duration)s" "$u" > /tmp/ctrl.txt 2>&1
  echo "CTRL_EXIT $?"
  tail -18 /tmp/ctrl.txt | cut -c1-260
done
echo "=== done"
