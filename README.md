# ESCA Sound Monitor — the application

Switch anomalous sound detection on, and watch what it hears.

A Wayland client of `libesca-ui`, talking to `esca-anomalyd` over D-Bus.

## One verdict is a coin flip; the strip is the evidence

The banner says NORMAL or ABNORMAL, and the whole screen turns dark red
when it is the latter. Underneath, a strip of recent scores with the
threshold drawn across it as a dotted line.

The strip matters more than the banner. A score sitting near the threshold
will cross it at random, so a single ABNORMAL means very little; a column
of bars climbing past the line over half a minute means something. Showing
only the current verdict would invite people to act on noise.

Scores are plotted around the threshold rather than from zero, because the
interesting range is a narrow band either side of it and a plot from zero
would be a flat line.

## Off is a real state

Detection is switched on and off here, not left running. It costs a round
trip to the server every two seconds, and a machine that is switched off
should not generate alerts about its own silence.

The switch starts in whatever state the service is actually in, not off:
`esca-anomalyd` may already be running from a previous session, and a
toggle that lies about what it controls is worse than no toggle.

## NO SIGNAL is not NORMAL

A verdict is expected about every two seconds. If fifteen pass without
one, the banner says **NO SIGNAL** rather than continuing to show the last
verdict as though it were current. The most dangerous failure for this
kind of display is quietly showing stale good news.

## Layout

    src/main.cpp        the loop, the drawing, the D-Bus calls
    data/appinfo.json   what esca-appmanager reads to launch this

Launch: `esca-appctl launch vn.sparc.esca.monitor`, or by hand with
`XDG_RUNTIME_DIR=/run WAYLAND_DISPLAY=wayland-0 esca-monitor`.
`--scale N` makes everything larger on a small panel.
