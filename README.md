# ESCA Sound Monitor — the application

Switch anomalous sound detection on, and watch what it hears.

A Flutter application, talking to `esca-anomalyd` over D-Bus.

## One verdict is a coin flip; the strip is the evidence

The verdict reads **Bình thường** or **Bất thường** (normal, abnormal), and the
whole screen leans red while it is the latter. Underneath, a strip of recent scores with the
threshold drawn across it as a dotted line.

The strip matters more than the banner. A score sitting near the threshold
will cross it at random, so a single abnormal verdict means very little; a column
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

## No signal is not normal

A verdict is expected about every two seconds. If fifteen pass without
one, the verdict reads **Mất tín hiệu** (no signal) rather than continuing to show the last
verdict as though it were current. The most dangerous failure for this
kind of display is quietly showing stale good news.

## Layout

    lib/anomaly.dart         the service over D-Bus, and the screen's state
    lib/monitor_screen.dart  verdict, history chart, recent alarms
    lib/kit/                 the shared ESCA look
    data/appinfo.json        what esca-appmanager reads to launch this

Launch: `esca-appctl launch vn.sparc.esca.monitor`, or press its tile in
ESCA Home. Leaving the screen does not switch detection off; the power
button does.

## Building and testing on the development host

    flutter pub get
    flutter analyze
    flutter test

The tests drive the screen against a fake service, so they need neither the
board nor the bus. `pubspec.lock` is committed: the Yocto build resolves the
same package versions the tests ran against.

On the board the bundle is built by its recipe in `meta-sparc-esca`
(`esca-flutter-app.inc`), run by `ivi-homescreen` inside the Weston session,
and started by `esca-appmanagerd` through the launcher in `/usr/bin`.

`lib/kit/` is the shared ESCA look, copied identically into every
application. Change one copy, copy it to the others.
