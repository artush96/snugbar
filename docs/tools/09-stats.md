# Tool 9: Stats (like iStat Menus)

**Job:** see at a glance why the Mac is slow, hot or offline.

| | iStat Menus | Stats |
|---|---|---|
| For | Best look, sensors, fans, alerts, weather | Free, MIT, modular |
| Against | Paid, new price for big versions | Sensors and Bluetooth cost energy; fan control given up |

## What we build
1. In the menu bar, chosen freely: processor, memory pressure, network, disk space, battery, temperature.
2. A click opens cards with the last minutes and the five busiest apps.
3. Alerts: processor over 90 % for 5 minutes, disk nearly full, battery at 80 %.
4. The same cards later in the notch and Dock.

Left out: fan control (needs a permanent administrator helper and can damage a Mac), weather, clocks.

## Settings
| Setting | Start value |
|---|---|
| Shown in the menu bar | Processor, memory, network |
| Look | Number, small graph, or both |
| Update every | 2 seconds; 5 on battery |
| Alerts | Off |
| Temperature | Off, marked "may stop working after a macOS update" |

## How it works
- `host_processor_info` and `host_statistics64`: 0.008 ms per reading on this Mac. Network counters, `IOPowerSources`,
  volume space. No permission.
- One shared timer for all numbers, with room for macOS to group wake-ups. It stops when the screen sleeps, and when neither the
  menu bar item nor a card is visible.
- Busiest apps are read only while the card is open: this is the expensive part.
- Temperatures use a private interface: loaded with `dlopen`, missing values are hidden.
- No history on disk. **Off:** no timer, no menu bar item.

## Steps
1. `Rates` in the core: differences, counters that restart, units. 2. Reader. 3. Menu bar item. 4. Cards. 5. Alerts. 6. Temperature.

## Tests
Counter restart, sleep gap, a network adapter that vanishes. Measure 10 minutes: under 0.5 % processor, no growing memory.

## Hands-on check
- [ ] Numbers agree with Activity Monitor
- [ ] Nothing jumps sideways in the menu bar when numbers change
- [ ] Its own cost in Activity Monitor is within the budget

## State, 2026-12-25
Built: steps 1 to 5. Network counts Wi-Fi and cables only, because a VPN would count the same bytes twice.
Programs of the system refuse to be measured without administrator rights, so they are missing in "Busiest programs".
Not built: temperature, memory pressure (it shows the used share), the 10 minute measurement.
Measured on an M2, on battery: 23 ms of processor time for each update, of which 1 ms is ours. The rest is macOS showing the new
picture. So every 5 seconds costs about 0.45 %, inside the budget, and is the default. Every 2 seconds would cost about 1.2 %
(calculated, not measured). Memory about 21 MB for the whole app.
Not tested by hand: agreement with Activity Monitor.
Found on the way: the battery reader, shared with Keep awake, left one system port behind each time it was ended. Fixed, with a test.

### Changed 2026-12-25: quit a program
Each busy program has a button to quit it, after a question. Force quit is a separate choice. Programs of other users, `loginwindow` and
Snugbar itself can't be ended. The start time is compared first, because macOS gives numbers of ended programs to new ones.
