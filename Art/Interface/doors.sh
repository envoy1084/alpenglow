#!/bin/zsh
# doors.sh  takes the pictures of the loading screen in the game: the dark boathouse, its doors from shut to ajar.
# Needs a build (make dev). LoadingView.ajar is where they end.
set -e
cd ${0:A:h:h:h}
work=$(mktemp -d); list=$work/list.txt
for i in {0..8}; do
    echo "$work/$i.png --room main --doors $((i * 0.3 / 8)) --lamps table=0 --hour 21.15 --weather clear --clouds .5 --cirrus .6 --mist .04 --after 26 --size 2200x1000 --scale 1 --frames 40" >> $list
done
${RUN:-} research/scratchpad/build/Dev.app/Contents/MacOS/Alpenglow --captures $list
for i in {0..8}; do
    sips -s format jpeg -s formatOptions 78 $work/$i.png --out App/Resources/Doors$i.jpg > /dev/null
done
rm -r $work
