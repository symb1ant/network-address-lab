# Network Address Lab

A small Mac app for keeping track of the addresses on a home or small-office network. It shows
which addresses your devices use, which ones the router hands out, and which ones are free, so
you can give a new device a fixed address without clashing with anything.

![Network Address Lab: a device list beside a grid of the network's 254 addresses](docs/screenshot.png)

## What it does

- **Setup fills itself in**: on first launch the app reads which network your Mac is on, so you
  don't need to know what a /24 is. The router's DHCP range can be added later; until it is, no
  address is called free, because the router might give any of them out.
- **Your own device list**: name, address, MAC address and notes, saved on your Mac.
- **An address grid** of the whole network, .1 to .254. Each address shows whether it's on your
  list, inside the router's DHCP range, in use by something you haven't listed, or free. Rest
  the pointer on an address to see the details.
- **Next free address**, with a button to copy it.
- **Scan** the network to see what's answering. Devices are matched to your list by MAC address.
  A device that uses a private (changing) MAC address can be linked to your list by hand.
- **Warnings** for a device listed inside the DHCP range, an address answering with a different
  MAC address, and a device that has moved to another address. Most have a one-click fix.
- **Reserved in the router**: mark a device in the DHCP range whose address the router keeps for
  it, and it won't be warned about.
- **CSV export and import**. An import shows what it will add and change before it changes
  anything, and a bad row in the file is reported by its row number.

It works with one IPv4 network of 254 addresses (a /24), which is what most home networks use.

## Download

Download `Network-Address-Lab-macOS.zip` from the
[latest release](https://github.com/symb1ant/network-address-lab/releases/latest), unzip it and
drag **Network Address Lab** into Applications. It is signed and notarised by Apple. It needs
macOS 14 or newer.

The first time you scan, macOS asks whether the app may find devices on your local network.
Click **Allow**. If you said no, turn it on in System Settings > Privacy & Security > Local Network.

## Privacy

Everything stays on your Mac. The app has no account, no analytics and no internet access. Your
list is kept in `~/Library/Application Support/Network Address Lab/`, with the last scan beside it.

A scan sends one small UDP packet to each address on your network (port 9, the "discard"
port, which nothing needs to answer), then reads which devices replied from the Mac's own
address table. It doesn't scan ports or connect to any device.

## CSV files

Exports have the columns `name,address,mac,notes,reserved`. To import, only `name` is required,
plus an address or a MAC address for each row. Columns can be in any order, other columns are
ignored, and an address can be written in full or as just its last number. A device in the file
replaces the one on your list with the same MAC address; devices not in the file are kept.

## Building from source

You need Xcode 26 or newer and [XcodeGen](https://github.com/yonaskolb/XcodeGen)
(`brew install xcodegen`).

```sh
xcodegen generate             # makes NetworkAddressLab.xcodeproj from project.yml
open NetworkAddressLab.xcodeproj
Tools/check.sh                # every test, plus a check that no real addresses are in the repository
Tools/build-release.sh        # a Release build for this Mac (see the script for signing options)
```

The logic is in a Swift package, `Packages/AddressKit`: addresses, the device list, warnings and
CSV in `AddressKit`, and the scanner in `AddressScan`. The app is SwiftUI.

Examples and tests use only documentation addresses (192.0.2.0/24) and MAC addresses
(00:00:5e:00:53:xx), never real ones.

## Licence

Network Address Lab is free software, under the GNU General Public License v3 or later: see
[LICENSE](LICENSE). It is provided as is, with no warranty and no support.
