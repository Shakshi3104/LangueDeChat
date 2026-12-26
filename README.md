# LangueDeChat

<p align="center">
    <img src="materials/icon.png" height=64 />
</p>

LangueDeChat is the app for tracking Japanese parcels — **Japan Post (日本郵便)**, **Yamato Transport (クロネコヤマト)** and **Sagawa Express (佐川急便)** — on a single screen.

The name comes from Kuroneko Yamato: *kuroneko* is a black cat, and *langue de chat* is French for "cat's tongue" (猫の舌). The icon is a nod to the Yokumoku **Cigare**.

![LangueDeChat screenshots](materials/langue-de-chat.png)

## Features

- **One list**: parcels from all three carriers, filtered by All / In Progress / Delivered
- **Detail**: a timeline of events, the ETA, and your own nickname, notes and order link
- **Live Activity**: follow a delivery on the Lock Screen, in the Dynamic Island and on Apple Watch
- **Notifications** when a parcel's status changes
- **Share sheet**: add a parcel from a tracking email or page
- All data stays on-device via SwiftData

Amazon deliveries are not supported, because Amazon has no public tracking page.

## Requirements

- Xcode 26.5+
- iOS 26.5+

## Swift Package Dependencies

- [TsuiseKit](https://github.com/Shakshi3104/TsuiseKit)
