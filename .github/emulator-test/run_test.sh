#!/usr/bin/env bash
# Runs on an emulator: checks that microG only takes an app for the Google app it declares to be
# once the user allowed it, and that the question reaches the user.
set -uo pipefail

DIR="build/emulator-test"
REPORT="$DIR/report"
RESULTS="$REPORT/RESULTS.txt"
UI=".github/emulator-test/ui.py"
GMS="app.revanced.android.gms"
CLAIM="com.example.spooftest"
NAME_ONLY="com.example.spooftest.youtube"
QUESTION="act as a Google app?"
FAILED=0

mkdir -p "$REPORT"
: > "$RESULTS"

note() { echo "$*" | tee -a "$RESULTS"; }

# check <name> <expected part> <actual>
check() {
    if [[ "$3" == *"$2"* ]]; then note "PASS  $1: $3"; else note "FAIL  $1: expected '$2', got: $3"; FAILED=1; fi
}

# probe <package>: starts the test app anew and prints what microG answered it
probe() {
    adb logcat -c
    adb shell am force-stop "$1"
    adb shell am start -W -n "$1/com.example.spooftest.MainActivity" >/dev/null 2>&1
    local line=""
    for _ in $(seq 1 20); do
        line="$(adb logcat -d -s SpoofTest:I | grep "$1 RESULT" | tail -1)"
        [ -n "$line" ] && break
        sleep 1
    done
    line="${line#*"$1 "}"
    echo "${line:-NO_RESULT}" | cut -c1-200
}

# snap <name>: saves the window dump and a screenshot
snap() {
    adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1
    adb exec-out cat /sdcard/ui.xml > "$REPORT/$1.xml" 2>/dev/null
    adb exec-out screencap -p > "$REPORT/$1.png" 2>/dev/null
}

question_shown() { python3 "$UI" has "$REPORT/$1.xml" "$QUESTION"; }

# open_settings: starts the settings of microG in a new process
open_settings() {
    adb shell am force-stop "$GMS"
    adb shell am start -W -n "$GMS/org.microg.gms.ui.MainSettingsActivity" >/dev/null 2>&1
    sleep 8
}

# answer <snap name> <button label> <package the question must be about>
answer() {
    snap "$1"
    if ! question_shown "$1"; then
        note "FAIL  $1: the question is not on screen"; FAILED=1
        python3 "$UI" texts "$REPORT/$1.xml" | head -20 | sed 's/^/        on screen: /' | tee -a "$RESULTS"
        return 1
    fi
    if python3 "$UI" has "$REPORT/$1.xml" "Package: $3"; then note "PASS  $1: the question names $3"; else note "FAIL  $1: the question does not name $3"; FAILED=1; fi
    local button
    button="$(python3 "$UI" button "$REPORT/$1.xml" "$2")" || { note "FAIL  $1: no button '$2'"; FAILED=1; return 1; }
    read -r x y enabled <<< "$button"
    if [ "$enabled" != "true" ]; then note "FAIL  $1: button '$2' is still disabled"; FAILED=1; return 1; fi
    adb shell input tap "$x" "$y"
    sleep 4
    note "INFO  $1: tapped '$2'"
}

SDK_INT="$(adb shell getprop ro.build.version.sdk | tr -d '\r')"
note "==== Android API $SDK_INT ===="

# ---- 0. The release this change is made for, to see what the change is about
note "---- 0. Official MicroG-RE 7.5.0, before the change"
if curl -sfL -o "$DIR/official.apk" "https://github.com/MorpheApp/MicroG-RE/releases/download/7.5.0/microg-7.5.0.apk" \
        && adb install -r "$DIR/official.apk" >/dev/null 2>&1; then
    adb install -r "$DIR/claim-key1.apk" >/dev/null
    adb install -r "$DIR/name-only.apk" >/dev/null
    note "INFO  7.5.0, app that declares to be YouTube: $(probe "$CLAIM")"
    note "INFO  7.5.0, app named *.youtube: $(probe "$NAME_ONLY")"
    adb uninstall "$CLAIM" >/dev/null
    adb uninstall "$NAME_ONLY" >/dev/null
    adb uninstall "$GMS" >/dev/null
else
    note "INFO  7.5.0 could not be installed on this emulator, skipped"
fi

# ---- 1. The build with the change
note "---- 1. Build with the change: an app that declares to be YouTube"
GMS_APK="$(find play-services-core/build/outputs/apk/default/debug -name '*.apk' | head -1)"
note "INFO  installing $GMS_APK"
adb install -r "$GMS_APK" >/dev/null || { note "FAIL  microG does not install"; exit 1; }
[ "$SDK_INT" -ge 33 ] && adb shell pm grant "$GMS" android.permission.POST_NOTIFICATIONS
adb install -r "$DIR/claim-key1.apk" >/dev/null

check "not allowed yet" "RESULT_DENIED" "$(probe "$CLAIM")"
sleep 5
snap 1-after-first-refusal
if question_shown 1-after-first-refusal; then note "INFO  the question came up at once"; AT_ONCE=1; else note "INFO  the question did not come up at once"; AT_ONCE=0; fi
if python3 "$UI" button "$REPORT/1-after-first-refusal.xml" "Allow" >/dev/null; then
    note "INFO  Allow button right after it came up: $(python3 "$UI" button "$REPORT/1-after-first-refusal.xml" "Allow")"
fi
note "INFO  notifications of microG that ask: $(adb shell dumpsys notification --noredact | grep -c "asks to act as a Google app")"

if [ "$AT_ONCE" = 0 ]; then
    open_settings
    snap 1-settings-opened
    if question_shown 1-settings-opened; then note "PASS  opening the settings brings the question up"; else note "FAIL  opening the settings does not bring the question up"; FAILED=1; fi
fi
sleep 3
answer 1-question Allow "$CLAIM"
check "allowed" "RESULT_OK" "$(probe "$CLAIM")"
sleep 3
snap 1-after-allow
if question_shown 1-after-allow; then note "FAIL  the question is asked again after Allow"; FAILED=1; else note "PASS  no question after Allow"; fi

# ---- 2. The same package name, signed with another key
note "---- 2. Another app under the allowed package name, signed with another key"
adb uninstall "$CLAIM" >/dev/null
adb install -r "$DIR/claim-key2.apk" >/dev/null
check "other key is not allowed" "RESULT_DENIED" "$(probe "$CLAIM")"
sleep 5
snap 2-after-refusal
if ! question_shown 2-after-refusal; then open_settings; fi
sleep 3
answer 2-question Deny "$CLAIM"
check "denied" "RESULT_DENIED" "$(probe "$CLAIM")"
open_settings
snap 2-settings-after-deny
if question_shown 2-settings-after-deny; then note "FAIL  the question is asked again after Deny"; FAILED=1; else note "PASS  no question after Deny"; fi

# ---- 3. The app that was allowed, installed again
note "---- 3. The allowed app again, after microG was stopped"
adb uninstall "$CLAIM" >/dev/null
adb install -r "$DIR/claim-key1.apk" >/dev/null
adb shell am force-stop "$GMS"
check "still allowed" "RESULT_OK" "$(probe "$CLAIM")"

# ---- 4. An app that declares nothing, named *.youtube
note "---- 4. An app that declares nothing, with a package name that ends in .youtube"
adb install -r "$DIR/name-only.apk" >/dev/null
check "name alone is not enough" "RESULT_DENIED" "$(probe "$NAME_ONLY")"
sleep 5
snap 4-after-refusal
if question_shown 4-after-refusal; then note "INFO  the question came up at once for the name-only app"; else note "INFO  no question on screen for the name-only app"; fi

# ---- 5. A touch right after the question comes back to the front
note "---- 5. A touch right after the question comes back to the front"
SECOND="com.example.spooftest.second"

# early_touch <x> <y>: puts the screen of another app over the question, takes it away and
# touches shortly after, which is what an app that wants a touch to land on Allow would do.
# Prints how many ms passed on the device from before the screen was taken away to the end of
# the touch.
early_touch() {
    adb shell am start -W -n "$CLAIM/com.example.spooftest.MainActivity" >/dev/null 2>&1
    sleep 4
    adb shell "s=\$(date +%s%N); am force-stop $CLAIM; sleep 0.3; input tap $1 $2; e=\$(date +%s%N); echo \$(( (e - s) / 1000000 ))" | tr -d '\r' | tail -1
}

adb install -r "$DIR/claim-second.apk" >/dev/null
check "second app is not allowed yet" "RESULT_DENIED" "$(probe "$SECOND")"
open_settings
sleep 3
snap 5-question
if question_shown 5-question && python3 "$UI" has "$REPORT/5-question.xml" "Package: $SECOND" \
        && allow="$(python3 "$UI" button "$REPORT/5-question.xml" "Allow")" \
        && deny="$(python3 "$UI" button "$REPORT/5-question.xml" "Deny")"; then
    read -r allow_x allow_y allow_enabled <<< "$allow"
    read -r deny_x deny_y _ <<< "$deny"
    note "INFO  Allow before another screen is put over the question: enabled=$allow_enabled"

    elapsed="$(early_touch "$allow_x" "$allow_y")"
    sleep 2
    snap 5-after-early-allow
    if question_shown 5-after-early-allow; then
        note "INFO  a touch on Allow that ended ${elapsed} ms after the other screen was taken away did nothing"
        # The control: Deny has no delay, so the same early touch on it must be taken. Without
        # it, a touch that never reached the question would pass for a touch that was refused.
        elapsed_deny="$(early_touch "$deny_x" "$deny_y")"
        sleep 2
        snap 5-after-early-deny
        if question_shown 5-after-early-deny; then
            note "INFO  inconclusive: the same early touch on Deny (${elapsed_deny} ms) did nothing either, so early touches do not reach the question here"
        elif [ "${elapsed:-9999}" -lt 1500 ]; then
            note "PASS  an early touch reaches the question (Deny after ${elapsed_deny} ms was taken), and Allow after ${elapsed} ms was not"
        else
            note "INFO  inconclusive: the touch on Allow only ended after ${elapsed} ms"
        fi
        check "second app is not allowed by the early touch" "RESULT_DENIED" "$(probe "$SECOND")"
    elif [ "${elapsed:-9999}" -lt 1400 ]; then
        note "FAIL  a touch on Allow that ended ${elapsed} ms after the other screen was taken away was taken"; FAILED=1
    else
        note "INFO  inconclusive: the touch on Allow only ended after ${elapsed} ms and was taken"
    fi
else
    note "FAIL  5-question: the question for $SECOND is not on screen"; FAILED=1
fi

# ---- 6. Crashes
note "---- 6. Crashes of microG during the run"
adb logcat -d > "$REPORT/logcat.txt" 2>/dev/null
adb logcat -d -b crash > "$REPORT/crash.txt" 2>/dev/null
if grep -q "$GMS" "$REPORT/crash.txt"; then
    note "FAIL  microG crashed:"; grep -m 30 -A 12 "FATAL EXCEPTION" "$REPORT/crash.txt" | tee -a "$RESULTS"; FAILED=1
else
    note "PASS  no crash of microG"
fi

note "==== $([ "$FAILED" = 0 ] && echo "ALL CHECKS PASSED" || echo "SOME CHECKS FAILED") on API $SDK_INT ===="
exit "$FAILED"
