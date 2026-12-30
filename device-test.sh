#!/usr/bin/env bash
# Evaluation device test: installs the built APK, drives the app's own share-intent
# download path, records screenshots, logcat and every downloaded file, and probes each file.
set -u
PKG=com.deniscerri.ytdl
DIR=/sdcard/Download/YTDLnis
mkdir -p out logcat out/media out/ui
APK=$(ls apks/*x86_64*release*.apk 2>/dev/null | head -1)
[ -z "${APK:-}" ] && APK=$(ls apks/*universal*release*.apk 2>/dev/null | head -1)
[ -z "${APK:-}" ] && APK=$(ls apks/*.apk | head -1)
echo "APK: $APK"
echo "$APK" > out/apk-used.txt
adb wait-for-device
adb shell 'while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 2; done'
adb shell settings put global window_animation_scale 0 || true
adb shell settings put global transition_animation_scale 0 || true
adb shell settings put global animator_duration_scale 0 || true
adb shell wm dismiss-keyguard || true
adb shell input keyevent 82 || true
adb shell svc power stayon true || true

shot() { adb exec-out screencap -p > "out/$1.png"; adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb pull /sdcard/ui.xml "out/ui/$1.xml" >/dev/null 2>&1; }
count_media() { adb shell "find $DIR -type f 2>/dev/null | wc -l" | tr -d '\r' ; }
show_errors() { adb logcat -d | grep -iE "error|exception|unable|failed|denied|blocked|not available|sign in" | tail -8 | cut -c1-220; }

adb install -r -g "$APK" 2>&1 | tee out/install.txt
adb shell pm list packages | grep -q "$PKG" && echo "installed: yes" | tee -a out/install.txt
adb logcat -c
adb shell am start -n "$PKG/.MainActivity" >/dev/null 2>&1
sleep 12
shot 01-first-launch
echo "=== first launch screenshot captured"

run_link() {
  name="$1"; url="$2"; type="${3:-video}"
  before=$(count_media)
  echo "--- $name ($type): $url"
  adb logcat -c
  adb shell am start -a android.intent.action.SEND -t text/plain \
    --es android.intent.extra.TEXT "'$url'" --es TYPE "$type" --ez BACKGROUND true \
    -n "$PKG/.receiver.ShareActivity" >/dev/null 2>&1
  i=0
  for i in $(seq 1 30); do
    sleep 4
    now=$(count_media)
    if [ "$now" -gt "$before" ]; then break; fi
  done
  sleep 6
  after=$(count_media)
  adb logcat -d > "logcat/$name.txt" 2>/dev/null
  echo "RESULT $name files_before=$before files_after=$after waited_s=$((i*4)) new=$((after-before))"
  echo "LOGTAIL $name:"; show_errors
  shot "dl-$name"
}

run_link youtube_video "https://www.youtube.com/watch?v=jNQXAC9IVRw" video
run_link youtube_audio "https://www.youtube.com/watch?v=jNQXAC9IVRw" audio
run_link youtube_playlist "https://www.youtube.com/playlist?list=PLFgquLnL59alCl_2TQvOiD5Vgm1hCaGSI" video
run_link tiktok "https://www.tiktok.com/@scout2015/video/6718335390845095173" video
run_link instagram_reel "https://www.instagram.com/reel/C0zvrCwo8fL/" video
run_link facebook "https://www.facebook.com/watch/?v=10153231379946729" video
run_link soundcloud "https://soundcloud.com/forss/flickermood" audio
run_link direct_mp4 "https://test-videos.co.uk/vids/bigbuckbunny/mp4/h264/360/Big_Buck_Bunny_360_10s_1MB.mp4" video

echo "=== file listing with sizes"
adb shell "find $DIR -type f -exec ls -l {} \;" | tee out/file-listing.txt
adb pull "$DIR" out/media 2>&1 | tail -2
echo "=== ffprobe of every downloaded file"
for f in $(find out/media -type f 2>/dev/null); do
  echo "FILE $f ($(stat -c%s "$f") bytes)"
  ffprobe -v error -show_entries stream=codec_type,codec_name,duration -of default=noprint_wrappers=1 "$f" 2>&1 | tr '\n' ' '
  echo ""
done
adb logcat -d > logcat/full-session.txt 2>/dev/null
adb shell dumpsys package "$PKG" > out/package-info.txt 2>/dev/null
shot 99-final
echo "=== done"
