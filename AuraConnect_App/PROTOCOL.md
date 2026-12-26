# Pad to app protocol (version 1)

The **phone is the server**. The ESP32 opens `ws://PHONE_IP:8765/device`
and sends one JSON object per text frame (4 KB at most).

## Pairing (within 10 seconds of connecting)

    ESP32 → {"type":"hello","device_id":"ESP32-S3","protocol":1,"code":"123456","width":1600,"height":1000}
    App   → {"type":"pair_ok","protocol":1}
    App   → {"type":"pair_error","reason":"bad_code"}      (or "locked")

`width` and `height` are optional; they set the shape of the page.
Five wrong codes lock pairing for one minute. The last paired pad wins.

## Writing

    {"type":"stroke_start","x":0.12,"y":0.40,"t_ms":5012,"pressure":0.5}
    {"type":"point","x":0.13,"y":0.41,"t_ms":5022}
    {"type":"stroke_end"}

`x`, `y`, `pressure` are 0 to 1, origin top left. `t_ms` is milliseconds
from any starting point, such as `millis()`. `pressure` is optional.

## Buttons on the pad (optional)

    {"type":"undo"} {"type":"redo"} {"type":"clear"}
    {"type":"page_next"} {"type":"page_prev"} {"type":"ping"}

The app replies `pong` to `ping`, `ack` after each stroke, and sends
`resume` / `pause` when a note is opened or closed.

## Finding the phone without typing its IP (optional)

Send the UDP broadcast `HWPAD_DISCOVER` to port 8766. The app answers
`HWPAD_HERE 8765` from its own address.
