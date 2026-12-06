#!/bin/bash

# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title Add Finder Selection to Ledge
# @raycast.mode silent

# Optional parameters:
# @raycast.icon ./ledge.png
# @raycast.packageName Ledge

# Lấy các mục đang chọn trong Finder (lần đầu macOS hỏi quyền điều khiển Finder).
paths=$(osascript -e 'tell application "Finder" to set sel to selection as alias list' -e 'set out to ""' -e 'repeat with f in sel' -e 'set out to out & POSIX path of f & tab' -e 'end repeat' -e 'return out')
if [ -z "$paths" ]; then echo "Select files in Finder first"; exit 1; fi
url=$(osascript -l JavaScript -e 'function run(argv){return "ledge://add?" + argv[0].split("\t").filter(p=>p).map(p=>"path="+encodeURIComponent(p)).join("&")}' "$paths")
open "$url"
