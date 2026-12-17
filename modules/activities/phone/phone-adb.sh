#!/bin/bash
# phone-adb.sh state|answer|decline|hangup
# Call control + call state for the notch's phone activity, through wireless
# debugging (paired once with `adb pair`). KDE Connect can't do either: it only
# reports "ringing" and "missed".
#   state   -> "<0 idle|1 ringing|2 in call (highest over all SIMs)> <telecom call
#              states e.g. ACTIVE,RINGING or ->", or "none" without adb
#   answer  -> headset-button key (answers a ringing call), call key as fallback
#   decline / hangup -> end-call key
# Prints "nodevice" and exits 3 when no adb device is connected.
dev() { adb devices 2>/dev/null | awk 'NR>1 && $2=="device" {print $1}' | head -1; }
S=$(dev)
if [ -z "$S" ]; then
  # wireless debugging's port changes: find it again over mDNS
  P=$(timeout 4 adb mdns services 2>/dev/null | awk '/_adb-tls-connect/ {print $3; exit}')
  [ -n "$P" ] && timeout 5 adb connect "$P" >/dev/null 2>&1
  S=$(dev)
fi
if [ -z "$S" ]; then
  [ "$1" = state ] && echo none || echo nodevice
  exit 3
fi
sh() { timeout 6 adb -s "$S" shell "$@"; }
callstate() { sh 'dumpsys telephony.registry' 2>/dev/null | awk -F= '/mCallState=/ {v=$2+0; if (v>m) m=v} END {print m+0}'; }
# telecom's live calls: catches a call waiting (a 2nd call ringing during an
# active one keeps mCallState at 2, and KDE Connect sends nothing for it)
calls() { sh 'dumpsys telecom' 2>/dev/null | grep -o '\[Call id=[^,]*, state=[A-Z_]*' | sort -u | sed 's/.*state=//' | sort | uniq | paste -sd, -; }
case "$1" in
  # "<max mCallState> <telecom states, comma separated or ->"
  state) echo "$(callstate) $(calls | sed 's/^$/-/')" ;;
  answer)
    sh input keyevent KEYCODE_HEADSETHOOK
    sleep 1
    [ "$(callstate)" = 1 ] && sh input keyevent KEYCODE_CALL
    echo "answer sent (state now $(callstate))" ;;
  decline|hangup)
    sh input keyevent KEYCODE_ENDCALL
    echo "$1 sent (state now $(callstate))" ;;
  *) echo "usage: $0 state|answer|decline|hangup"; exit 2 ;;
esac
