# DioRemote MVP (Flutter)

Starter source for the DioRemote Android vMix macro controller.

## Included
- Dark control UI with compact Preview / Program status panels
- Custom shortcut buttons (add/edit; long-press to edit; drag to reorder)
- Button action mapped to vMix HTTP API `Function` and optional `Input`
- LAN / Wi-Fi connection and USB tethering over the network interface
- Polls vMix API XML for Preview and Active input state
- Basic audio fader controls
- Local persistence of button layout

## Requirements
- Flutter SDK 3.3+
- Android Studio / Android SDK
- vMix running on a Windows PC with Web Controller / HTTP API enabled
- Android and PC on the same LAN, or Android USB tethering enabled

## Run
```bash
flutter pub get
flutter run
```

## vMix connection
In DioRemote, open the connection icon and enter the Windows PC IP and API port (default 8088).
For LAN, connect both devices to the same network.
For USB, enable **USB tethering** on Android, connect the cable, then use the PC's USB-network adapter IP.
This MVP does not implement ADB USB debugging or a native USB serial bridge.

## Important MVP notes
- vMix API access must be enabled in vMix settings and allowed through Windows Firewall.
- The Preview / Program panels currently display input identifiers from the vMix API, not live video frames. Live monitor video requires a separate supported preview-stream integration.
- Audio control uses vMix `SetVolume`; validate input identifiers and available API functions against the installed vMix version.
- The starter exposes the API Function field in the editor. Use only valid vMix API function names.
- Macro sequencing, profile import/export, dynamic live button-state feedback, and multi-PC management are planned next steps.
- Do not expose the vMix API port directly to the public internet. Use a trusted local network.
