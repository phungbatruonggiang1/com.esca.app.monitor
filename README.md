# ESCA Anomaly Detection

Listens to a machine and says whether it sounds normal (design board 6).
esca-anomalyd cuts the microphone into segments and scores each against the
machine's normal sound; this application shows the verdict, the history,
the events with their audio, and teaches the model. Replaces the Raspberry
Pi Sound Monitor, which stays on the `flutter` branch.

| Tab | Shows |
|---|---|
| Now | The verdict, score and threshold (Anomaly1 `AnomalyEvent`), the last 10 minutes, listening on or off (`Start`, `Stop`), events today, the model and where it runs (`GetStatus`) |
| History | The highest score of each minute over 24 h, 7 or 30 days |
| Events | Each event esca-anomalyd kept with its clip; play it, mark it real (with a cause) or a false alarm; the answer and the clip go to the AI server |
| Teach | Recording the machine running normally, per mode, a minute at a time (`esca-audioctl record`); uploading to the AI server for training |
| Settings | What esca-anomalyd is set to (anomaly.conf) |

Events come from esca-anomalyd's evidence directory (`manifest.jsonl` and
`event-NNNNNN.wav`); their times are on the monotonic clock, so the wall
time is taken from when the clip was written. Reviews, the per-minute score
log and recordings waiting to be uploaded are kept in
`$XDG_DATA_HOME/esca/anomaly/`. The AI server is `ESCA_AI_SERVER`
(`http://127.0.0.1:8099` by default, esca-aiserverd on the board).

## Building and testing on the development host

    flutter pub get
    flutter analyze
    flutter test
    test/integration.sh <esca-aiserverd build dir>   # uploads to a real AI server

`test_screenshots/` renders every tab in both themes.
