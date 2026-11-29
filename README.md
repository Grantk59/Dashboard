# ULX-D Dash

A native iPhone/iPad dashboard that **finds Shure ULX-D receivers on your network by itself** and shows each mic live: name, transmitter type, battery, RF with A/B antenna diversity, audio level, frequency and warnings.

Works with ULXD4, ULXD4D and ULXD4Q. Each one is detected as a 1-, 2- or 4-channel receiver.

## Features

- **Auto-discovery:** sweeps the phone's Wi-Fi subnet for the ULX-D control port (TCP 2202) and confirms each hit with `GET DEVICE_ID`. It re-scans every 60 s (every 15 s while nothing has been found), so a receiver switched on mid-show appears without you doing anything.
- **Live meters:** RF and audio meters update 4× a second through the receiver's `METER_RATE` sampling. Battery, name and frequency changes are pushed by the receiver as they happen.
- **At-a-glance alerts:** a summary bar counts mics on, low batteries (under 1 h or 1 bar or less) and interference. Cards that need attention get a red outline.
- **Stays connected:** reconnects with backoff, and reconnects straight away when the app returns to the foreground. Receivers it has found are remembered between launches.
- **Stage-friendly:** dark UI, and a keep-screen-awake toggle (sun icon) that is on by default.
- **Manual add:** the **+** button adds a receiver by IP when it's on another VLAN or subnet.
- **Detail view:** tap a card to see every value in engineering units, plus the raw protocol values.

## Build & run

You need a Mac with Xcode 15 or newer. The app targets iOS 17+.

```sh
brew install xcodegen      # one time
xcodegen                   # creates ULXDDashboard.xcodeproj from project.yml
open ULXDDashboard.xcodeproj
```

In Xcode, pick your Team under *Signing & Capabilities*, choose your iPhone and press Run. If you'd rather not use XcodeGen, create a new iOS App project in Xcode, drag the `ULXDDashboard/` folder in, and add the `NSLocalNetworkUsageDescription` key to Info.plist.

On first launch iOS asks for **Local Network** access. Tap Allow. If you tap Don't Allow, turn it back on in *Settings › Privacy & Security › Local Network*.

## Network requirements

- The iPhone must be on the **same subnet** as the receivers. The sweep covers the phone's subnet, clamped to a /22 (1022 hosts).
- The receivers need an IP address. With DHCP, a router has to be on the network; otherwise give them static IPs from the front panel.
- Third-party control on TCP 2202 is on by default on ULX-D. Wireless Workbench can stay connected at the same time.

## Testing without hardware

`tools/mock_ulxd.py` is a mock ULX-D receiver that speaks the same protocol. Run it on a Mac on the same Wi-Fi and the app will discover it:

```sh
python3 tools/mock_ulxd.py --channels 4 --name "Mock Rack"
```

It simulates a ULXD4Q with live meters, slowly draining batteries and one transmitter switched off.

## How it's put together

| File | Role |
|---|---|
| `Networking/ULXDProtocol.swift` | Command strings, `< … >` framing, parser for `REP` / `SAMPLE` |
| `Networking/Discovery.swift` | Concurrent TCP sweep and ULX-D verification |
| `Networking/LocalNetwork.swift` | Reads the phone's Wi-Fi IP and netmask |
| `Models/Receiver.swift` | Persistent connection per receiver, reconnect, metering |
| `Models/ChannelStatus.swift` | Per-channel state and value conversions (RF dBm = raw − 128, audio dBFS = raw − 50, gain dB = raw − 18) |
| `Models/ReceiverStore.swift` | Receiver list, periodic auto-scan, persistence |
| `Views/` | SwiftUI dashboard |

### Why a subnet sweep instead of SLP?

Shure devices also announce themselves over SLP multicast, but receiving multicast on iOS requires Apple's restricted `com.apple.developer.networking.multicast` entitlement, which you have to apply for. A unicast TCP sweep needs only the standard Local Network permission and finds the same receivers in a few seconds.
