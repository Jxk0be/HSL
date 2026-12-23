#!/bin/sh
# Contact sheet of a guide's video: sh sheet.sh report-scores [seconds between pictures]
ffmpeg -v error -y -i "../../apps/web/public/guides/$1.mp4" -vf "fps=1/${2:-1.5},scale=640:-2,tile=4x5" "out/sheet.$1.%d.png"
