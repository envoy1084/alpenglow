#!/bin/zsh
# doors.sh  takes the pictures of the loading screen in the game: the boathouse at dusk, its lamps coming on one after
# the other and its doors from shut to ajar. Needs a build (make dev). LoadingView.ajar and .lamps are where they end.
set -e
cd ${0:A:h:h:h}
work=$(mktemp -d); list=$work/list.txt
lamps=(.45,0,0,0 .7,0,0,0 1,0,0,0 1,0,.25,0 1,0,.5,0 1,0,.5,.25 1,0,.5,.5 1,.18,.5,.5 1,.35,.5,.5)
for i in {0..8}; do
    parts=(${(s:,:)lamps[i+1]})
    lit=table=$parts[1],boat=$parts[2],wall=$parts[3],bench=$parts[4]
    echo "$work/$i.png --room main --doors $((i * 0.3 / 8)) --lamps $lit --hour 21.15 --weather clear --clouds .5 --cirrus .6 --mist .04 --after 26 --size 2200x1000 --scale 1 --frames 40" >> $list
done
${RUN:-} research/scratchpad/build/Dev.app/Contents/MacOS/Alpenglow --captures $list
for i in {0..8}; do
    sips -s format jpeg -s formatOptions 78 $work/$i.png --out App/Resources/Doors$i.jpg > /dev/null
done
rm -r $work
