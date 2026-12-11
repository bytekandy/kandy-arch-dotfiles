#!/usr/bin/env bash
# nmtui with a see-through background, so the kitty window keeps its background_opacity.
# newt paints solid colors by default; "default" as background leaves the terminal background alone.
# The names are the 16 terminal colors, so they follow the wallpaper theme like everything else.
export NEWT_COLORS='
root=white,default
roottext=white,default
window=white,default
border=white,default
shadow=white,default
title=red,default
button=white,default
actbutton=black,red
compactbutton=black,red
checkbox=white,default
actcheckbox=black,red
entry=white,default
disentry=gray,default
label=white,default
listbox=white,default
actlistbox=black,red
sellistbox=white,default
actsellistbox=black,red
textbox=white,default
acttextbox=black,red
helpline=white,default
emptyscale=white,default
fullscale=white,red
'
exec nmtui "$@"
