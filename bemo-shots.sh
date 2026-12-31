#!/usr/bin/env bash
# Installs the published Bemo APK on the emulator and captures real screenshots of the Bemo UI.
# Runs as a standalone file because the emulator action executes its script line by line.
set +e
mkdir -p out
adb wait-for-device
adb shell 'while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 2; done'
adb shell settings put global window_animation_scale 0
adb shell settings put global transition_animation_scale 0
adb shell settings put global animator_duration_scale 0
adb shell settings put global hide_error_dialogs 1
adb shell wm dismiss-keyguard
adb shell input keyevent 82
adb shell svc power stayon true

shot() { adb exec-out screencap -p > "out/$1.png"; echo "SHOT $1"; }
dumpui() {
  OUT=$(adb shell uiautomator dump /sdcard/ui.xml 2>&1)
  echo "DUMP: $OUT"
  adb pull /sdcard/ui.xml /tmp/ui.xml 2>&1 | tail -1
  echo "DUMP_BYTES: $(wc -c < /tmp/ui.xml 2>/dev/null)"
}
texts() { dumpui; tr '<' '\n' < /tmp/ui.xml | grep -o 'text="[^"]*"' | grep -v 'text=""' | head -"${1:-24}"; }
tap() {
  WANT="$1"
  dumpui
  LINE=$(tr '<' '\n' < /tmp/ui.xml | grep -i -m1 "text=\"$WANT\"")
  if [ -z "$LINE" ]; then echo "NOTAP '$WANT'"; return 1; fi
  B=$(printf '%s' "$LINE" | grep -o 'bounds="\[[0-9]*,[0-9]*\]\[[0-9]*,[0-9]*\]"' | head -1)
  if [ -z "$B" ]; then echo "NOTAP-bounds '$WANT'"; return 1; fi
  N=$(printf '%s' "$B" | grep -o '[0-9][0-9]*' | tr '\n' ' ')
  set -- $N
  X=$(( ($1 + $3) / 2 ))
  Y=$(( ($2 + $4) / 2 ))
  adb shell input tap $X $Y
  echo "TAP '$WANT' at $X,$Y"
  sleep 2
  return 0
}

tapxy() { adb shell input tap "$1" "$2"; echo "TAPXY $1,$2 ($3)"; sleep 2; }

echo "=== install"
adb install -r bemo.apk 2>&1 | tail -2
adb shell pm list packages | grep -i bemo
adb logcat -c

echo "=== launch"
adb shell am start -n com.bemo.downloader/com.deniscerri.ytdl.MainActivity
sleep 4
echo "=== focus 4s after start"
adb shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus
echo "=== pid"
adb shell pidof com.bemo.downloader
echo "=== crash log"
adb logcat -d 2>/dev/null | grep -iE "AndroidRuntime|FATAL|com.bemo.downloader|Force finishing|Unable to start" | tail -40
sleep 8
shot 01-first-launch
echo "=== screen text after launch"
texts 20

tap "Get started" && { sleep 3; shot 02-get-started; }
tap "Next" && { sleep 2; shot 03-next; }
tap "Continue" && { sleep 2; shot 04-continue; }
tap "Allow" && { sleep 2; shot 05-allow; }
tap "Allow" && { sleep 2; shot 06-allow2; }
tap "Done" && { sleep 2; shot 07-done; }
tap "Skip" && { sleep 2; shot 08-skip; }
tap "Finish" && { sleep 2; shot 09-finish; }
sleep 3
shot 10-after-onboarding
echo "=== screen text after onboarding"
texts 24

tap "Downloads" && { sleep 2; shot 11-downloads; }
tap "Queue" && { sleep 2; shot 12-queue; }
tap "Home" && { sleep 2; shot 13-home; }
tap "More" && { sleep 2; shot 14-more; }
echo "=== screen text on More"
texts 24
tap "Cookies" && { sleep 3; shot 15-cookies; }
tap "Use cookies" && { sleep 2; shot 16-cookies-switch; }
tap "New cookie" && { sleep 3; shot 17-new-cookie-sheet; }
echo "=== screen text on Cookies"
texts 24

echo "=== coordinate pass on the bottom navigation (1080x2400)"
tapxy 135 2280 nav1
shot 20-nav1
tapxy 405 2280 nav2
shot 21-nav2
tapxy 675 2280 nav3
shot 22-nav3
tapxy 945 2280 nav4
shot 23-nav4

echo "=== final focus"
adb shell dumpsys window 2>/dev/null | grep -m1 mCurrentFocus
dumpui
cp /tmp/ui.xml out/final-ui.xml 2>/dev/null
ls -l out
echo DONE
