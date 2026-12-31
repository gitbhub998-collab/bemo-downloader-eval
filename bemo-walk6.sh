#!/bin/bash
PKG=com.bemo.downloader
OUT=out; mkdir -p $OUT
A(){ timeout 20 adb "$@" || echo "ADB_TIMEOUT:$*"; }
A wait-for-device
A shell settings put global window_animation_scale 0
A shell settings put global transition_animation_scale 0
A shell settings put global animator_duration_scale 0
A shell settings put secure immersive_mode_confirmations confirmed
A shell settings put global heads_up_notifications_enabled 0
A shell settings put global hide_error_dialogs 1
A shell settings put global development_settings_enabled 1
echo "=== boot done"
A shell getprop sys.boot_completed
echo "=== install"
A install -r bemo.apk
A shell pm list packages | grep bemo || true
A shell pm grant $PKG android.permission.POST_NOTIFICATIONS 2>/dev/null || true
A shell appops set $PKG SCHEDULE_EXACT_ALARM allow 2>/dev/null || true
A shell cmd deviceidle whitelist +$PKG 2>/dev/null || true

shot(){ timeout 25 adb exec-out screencap -p > $OUT/$1.png; echo "SHOT $1 $(stat -c %s $OUT/$1.png)"; }
dumpnow(){ timeout 20 adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; timeout 15 adb shell cat /sdcard/ui.xml > $OUT/last.xml 2>/dev/null; echo "DUMP_BYTES $(stat -c %s $OUT/last.xml)"; }
texts(){ tr '>' '\n' < $OUT/last.xml | grep -oE 'text="[^"]+"' | sed 's/text="//;s/"$//' | grep -v '^$' | head -30; }
tap(){ echo "TAP $1 $2"; timeout 12 adb shell input tap $1 $2; sleep 2; }
tap_btn(){
  local want="$1" b x y
  dumpnow >/dev/null
  b=$(tr '>' '\n' < $OUT/last.xml | grep -F "text=\"$want\"" | grep -F 'clickable="true"' | grep -oE 'bounds="\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"' | head -1 | grep -oE '[0-9]+' | tr '\n' ' ')
  if [ -z "$b" ]; then echo "NO_CLICKABLE:$want"; return 1; fi
  set -- $b
  x=$(( ($1+$3)/2 )); y=$(( ($2+$4)/2 ))
  echo "TAP_BTN '$want' at $x $y"
  timeout 12 adb shell input tap $x $y
  sleep 2
  return 0
}
tap_text(){
  local want="$1" b x y
  [ -s $OUT/last.xml ] || return 1
  b=$(tr '>' '\n' < $OUT/last.xml | grep -F "text=\"$want\"" | grep -oE 'bounds="\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"' | head -1 | grep -oE '[0-9]+' | tr '\n' ' ')
  [ -z "$b" ] && return 1
  set -- $b
  x=$(( ($1+$3)/2 )); y=$(( ($2+$4)/2 ))
  tap $x $y
  return 0
}

echo "=== launch"
A shell am start -n $PKG/com.deniscerri.ytdl.MainActivity
sleep 20
echo "=== focus at 20s"
A shell dumpsys window | grep -E 'mCurrentFocus|mFocusedApp' | head -4
A shell dumpsys activity activities | grep -E 'topResumedActivity' | head -2
echo "=== crash log"
timeout 15 adb logcat -d -b crash 2>/dev/null | grep -E "FATAL|AndroidRuntime" | tail -15
shot 01-first-launch
dumpnow; echo "--- texts"; texts

echo "=== wizard: text taps first, then fixed coordinates"
for i in 1 2 3 4 5 6 7 8; do
  if tap_text "Next"; then :; elif tap_text "Get started"; then :; elif tap_text "Allow"; then :; elif tap_text "Done"; then :; elif tap_text "Finish"; then :; else echo "NO_TEXT_BUTTON step $i -> coordinate tap"; tap 922 2242; fi
  sleep 1
  shot "30-step-$i"
  dumpnow >/dev/null
  echo "--- after step $i"; texts | head -8
done
shot 10-after-onboarding
dumpnow; echo "--- main texts"; texts

echo "=== toolbar check"
dumpnow >/dev/null
echo "TOOLBAR_TEXTS:"; texts | head -5
echo "=== paste a direct mp4 url into the search box"
dumpnow >/dev/null
echo "FOCUS_NOW:"; timeout 12 adb shell dumpsys window | grep -E 'mCurrentFocus' | head -1
if tap_text "Search or insert URL"; then :; else echo "NO_SEARCH_BOX - coordinate tap"; tap 541 405; fi
sleep 3
URL='https://download.samplelib.com/mp4/sample-5s.mp4'
ESC=$(echo "$URL" | sed 's/:/\\:/g')
echo "TYPING $ESC"
timeout 25 adb shell input text "$ESC" || echo "INPUT_TEXT_FAILED"
sleep 3
shot 40-url-typed
dumpnow; echo "--- after typing texts"; texts
timeout 12 adb shell input keyevent 66
sleep 10
shot 41-after-enter
dumpnow; echo "--- after enter texts"; texts
if tap_btn "Download"; then :; elif tap_btn "DOWNLOAD"; then :; elif tap_btn "Start"; then :; else echo "NO_DOWNLOAD_BUTTON - dumping and stopping"; texts; fi
sleep 45
echo "=== files under Download"
timeout 20 adb shell find /sdcard/Download -type f 2>/dev/null | head -20
timeout 20 adb shell ls -lR /sdcard/Download 2>/dev/null | head -30
echo "=== media dirs"
timeout 20 adb shell find /storage/emulated/0 -name '*.mp4' 2>/dev/null | head -10
shot 50-after-download
dumpnow; echo "--- after download texts"; texts
echo "=== downloads"
A shell ls -l /sdcard/Download/
timeout 20 adb shell find /sdcard -name '*.mp4' 2>/dev/null | head -10
echo "=== final focus"
A shell dumpsys window | grep -E 'mCurrentFocus' | head -2
echo "=== final crash log"
timeout 15 adb logcat -d -b crash 2>/dev/null | grep -E "FATAL|AndroidRuntime" | tail -15
echo "=== done"
