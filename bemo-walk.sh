#!/bin/bash
PKG=com.bemo.downloader
OUT=out; mkdir -p $OUT
adb wait-for-device
adb shell settings put global window_animation_scale 0
adb shell settings put global transition_animation_scale 0
adb shell settings put global animator_duration_scale 0
adb shell settings put secure immersive_mode_confirmations confirmed
adb shell settings put global heads_up_notifications_enabled 0
adb shell settings put global hide_error_dialogs 1
adb shell settings put global anr_show_background 0
adb shell setprop persist.sys.dropbox.anr 0 2>/dev/null || true
adb shell settings put global development_settings_enabled 1
echo "=== install"
adb install -r bemo.apk || echo INSTALL_FAILED
adb shell pm list packages | grep bemo || true
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS 2>/dev/null || true
adb shell appops set $PKG SYSTEM_ALERT_WINDOW allow 2>/dev/null || true
adb shell appops set $PKG SCHEDULE_EXACT_ALARM allow 2>/dev/null || true
adb shell cmd deviceidle whitelist +$PKG 2>/dev/null || true

shot(){ adb exec-out screencap -p > $OUT/$1.png; echo "SHOT $1 $(stat -c %s $OUT/$1.png)"; }
dumpnow(){ adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb shell cat /sdcard/ui.xml > $OUT/last.xml; echo "DUMP_BYTES $(stat -c %s $OUT/last.xml)"; }
texts(){ tr '>' '\n' < $OUT/last.xml | grep -oE 'text="[^"]+"' | sed 's/text="//;s/"$//' | grep -v '^$' | head -40; }
tap_text(){
  local want="$1" b x y
  dumpnow >/dev/null
  b=$(tr '>' '\n' < $OUT/last.xml | grep -F "text=\"$want\"" | grep -oE 'bounds="\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"' | head -1 | grep -oE '[0-9]+' | tr '\n' ' ')
  if [ -z "$b" ]; then echo "NO_TEXT:$want"; return 1; fi
  set -- $b
  x=$(( ($1+$3)/2 )); y=$(( ($2+$4)/2 ))
  echo "TAP '$want' at $x,$y"
  adb shell input tap $x $y
  sleep 2
  return 0
}

adb shell am force-stop com.google.android.apps.nexuslauncher 2>/dev/null || true
sleep 2
echo "=== launch"
adb shell am start -n $PKG/com.deniscerri.ytdl.MainActivity
sleep 20
echo "=== focus at 20s"
adb shell dumpsys window | grep -E 'mCurrentFocus|mFocusedApp' | head -4
adb shell dumpsys activity activities | grep -E 'topResumedActivity|ResumedActivity' | head -3
echo "=== crash log"
adb logcat -d -b crash | grep -E "FATAL|AndroidRuntime" | tail -20
adb logcat -d | grep -E "FATAL EXCEPTION|$PKG.*AndroidRuntime" | tail -10
shot 01-first-launch
dumpnow; echo "--- texts"; texts

echo "=== walk the wizard"
for i in 1 2 3 4 5 6 7 8 9 10; do
  if tap_text "Wait"; then :; elif tap_text "Next"; then :; elif tap_text "Get started"; then :; elif tap_text "Allow"; then :; elif tap_text "Done"; then :; elif tap_text "Finish"; then :; else echo "NO_BUTTON at step $i"; break; fi
  dumpnow >/dev/null
  echo "--- after tap $i"; texts | head -12
  shot "30-wizard-$i"
done
sleep 2
shot 10-after-onboarding
dumpnow; echo "--- main texts"; texts

echo "=== send a direct mp4 to the app"
adb shell am start -a android.intent.action.SEND -t text/plain --es android.intent.extra.TEXT "https://download.samplelib.com/mp4/sample-5s.mp4" -n $PKG/com.deniscerri.ytdl.MainActivity
sleep 8
shot 40-share-dialog
dumpnow; echo "--- dialog texts"; texts
if tap_text "Download"; then :; elif tap_text "DOWNLOAD"; then :; else echo "NO_DOWNLOAD_BUTTON"; fi
sleep 25
shot 50-after-download
dumpnow; echo "--- after download texts"; texts
echo "=== downloads dir"
adb shell ls -l /sdcard/Download/ || true
adb shell find /sdcard -name '*.mp4' 2>/dev/null | head -10
echo "=== final focus"
adb shell dumpsys window | grep -E 'mCurrentFocus|mFocusedApp' | head -4
echo "=== final crash log"
adb logcat -d -b crash | grep -E "FATAL|AndroidRuntime" | tail -20
