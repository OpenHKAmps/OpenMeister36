# Connecting a GrandMeister 36

**Beta limitation.** No hardware path is physically verified on a GM36. To practice without an amp, open **Global Settings → MIDI connection**, type `simsim` and press Enter outside a text field. Choose **Simulator**, then **AMP**. The simulator uses synthetic presets and produces no sound.

## Wired setup

1. Use a bidirectional interface that passes long SysEx reports. Connect the interface **OUT** to the amp **MIDI IN** and the amp **MIDI OUT/THRU** to the interface **IN**. Verify the actual model and cable labels. Avoid software MIDI Thru loops.
2. Choose **Connect amp** above the editor or open **MIDI connection** in settings. If prompted, select the input from the amp and output to the amp. A single eligible duplex interface can open directly. Connecting can issue read requests. Verify the route before connecting.
3. Look for **GM36 connected** after requested panel and settings reports. An open interface alone does not prove communication. Firmware is requested separately and may be unknown even when connected. An unnumbered edit buffer describes the current tone without establishing the active bank or preset. A stored bank can differ from that tone.
4. To monitor, leave Live off and avoid PRESET and A–D, mute, pedal sends, audition, power, settings changes and transfers. Use the [preset list and Preview](editor.md#browse-banks-and-presets) for local browsing. Before considering writes, check the amp's physical Store light, stop other controllers and review [command limits](commands.md). A backup needs two matching 128-slot reads. Preserve the original SysEx export.

For Live edits, select the same wired duplex interface for both directions and choose **Read current tone** if prompted. Check **APP MIDI channel** against the amp’s receive channel. **APP Omni mode** only broadens reception. It cannot fix an outgoing mismatch. See [settings](settings.md) before switching Live on.

If the panel never arrives, check both cable directions and the selected ports. Close competing MIDI clients. A footswitch can work on one cable even if the return path or SysEx is blocked. If short reports work but a bank fails, check whether the interface handles complete 4,108-byte reports. After reconnection, verify the route again and read fresh state. Disconnect to stop retries. See [device controls and recovery](device-controls.md) for the difference between Preview, Recall and Audition.

## Browser messages

Use desktop Chrome on HTTPS or localhost. The editor retains its desktop layout on the web. Scroll or adjust browser zoom to reach all controls. Directly opening `index.html` does not provide the hosted app environment. Browser profile, site and port determine storage. Export libraries before clearing site data.

| Symptom | What to do |
| --- | --- |
| Already open in another tab | Save in the existing tab and close it if you want the waiting tab to take over. |
| Secure connection required | Serve the app over HTTPS or localhost. |
| Can’t check for another tab | Check the secure origin and Web Locks availability. |
| Couldn’t load the editor | Check the local server or connection, then retry. Keep site data intact. |
| Can’t open your library | Check site storage permissions, close other tabs using the database and retry. Avoid clearing IndexedDB. |
| MIDI blocked or unavailable | Allow MIDI including SysEx for this site. If unavailable, use APP offline or a native build. |
| Ports listed but no amp reply | Check the wiring and device. Permission to a MIDI interface cannot verify its attached amplifier. |

## Wireless and external controllers

On native hosts select a WMI-1 on an already configured network. Confirm the host independently. Discovery announcements are unauthenticated. Avoid competing TCP clients. The direct link can request settings every five seconds while idle to keep traffic moving. The browser cannot use this direct UDP/TCP connection. A bridge presented by the operating system as MIDI still depends on its driver, SysEx support and browser permissions. Keep wireless and split-port routes for monitoring. A port label cannot certify a physical cable.

The [WMI-1 manual 1.0](https://hughes-and-kettner.com/?jet_download=a557e92fee3f850c571b2e31635fbf419291da76) describes MIDI wiring, direct access point mode and home networks. Its recorded SHA-256 is `d3c3dfdf2fbbc7d5e124fc31c6c2b61e3d7b61fc818023e7d9c7c5714be0a35e`. The manual does not specify the entire wire format. A [third-party hardware report](https://github.com/markovcd/HughAndKettle/blob/300fe04267a3da2146e0241004d6a82a0c2841a8/docs/wmi-1.md) describes WiFly announcements on UDP 48437 or 55555 and TCP port 1470 on one unit. Other units and networks can differ. See [notices](source-audit.md).

The FSM-432 groups the 128 presets into 32 banks of A–D. Bank 32 covers 125–128. Use the [input filter](settings.md) to match incoming channel events. An expression pedal can send soft volume (CC7) or soft gain (CC20) through a compatible controller. Direct channel Volume and Gain use CC57 and CC56. The pedal curves and simultaneous traffic remain unverified. If the physical Store light is armed, an external Program Change can overwrite a preset.

See [session behavior](gm36-session.md) and [verification](verification.md).
