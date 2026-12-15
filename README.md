<div align="center">

<a href="https://ajb93.github.io/earshare/"><img src="docs/images/banner.png" alt="Earshare: one Mac, two pairs of headphones, the same movie"></a>

<br>

### Watch a movie together on one Mac, each with your own headphones and your own volume.

[**⬇ Download for Mac**](https://github.com/AJB93/earshare/releases/latest/download/Earshare.dmg) · [Website](https://ajb93.github.io/earshare/) · [Install guide](#install)

![Apple silicon only](https://img.shields.io/badge/Apple%20silicon-only-12383F?style=flat-square&logo=apple&logoColor=white)
![macOS 14 or later](https://img.shields.io/badge/macOS-14%2B-FFC759?style=flat-square)
![Free](https://img.shields.io/badge/price-free-D3132F?style=flat-square)
[![MIT licence](https://img.shields.io/badge/licence-MIT-0F5D4A?style=flat-square)](LICENSE)

</div>

## Stop sharing earbuds

A Mac normally plays sound to one pair of headphones. Earshare plays it to two or more at once, so you can watch together on a train, in bed, or next to a sleeping baby.

1. **Tick who's listening.** Paired headphones that aren't connected yet are connected for you.
2. **Press Share sound.**
3. **Press play** in whatever you're watching.

<p align="center">
  <img src="docs/images/pick.png" width="45%" alt="Choosing two pairs of headphones in Earshare">
  &nbsp;
  <img src="docs/images/sharing.png" width="45%" alt="Earshare sharing sound, with a volume slider for each person">
</p>

- 🎧 **Mix any brands.** Bose, Sony, AirPods, or anything else that pairs with your Mac. Wired headphones and speakers can join in too.
- 🎚️ **Your own volume.** A slider for each person, in the app or the menu bar.
- 💔 **Dropouts don't end the film.** If one pair disconnects and macOS pauses the movie, Earshare presses play again for whoever's left.
- 🔒 **Private.** No account, no tracking, and it never goes online.

## Doesn't my Mac do this already?

Sort of. The tool is there, but it was made for audio engineers. Earshare uses the same Apple sound system underneath and does the fiddly parts for you.

| | macOS on its own | Earshare |
|---|---|---|
| **Setting it up** | Open Audio MIDI Setup, create a Multi-Output Device, tick each output, choose a primary device, turn on drift correction, then pick it as your sound output | Tick who's listening, press **Share sound** |
| **Headphones not connected yet** | Connect each pair yourself first | Connects them for you, if they've been paired before |
| **Volume** | One device at a time in Audio MIDI Setup | A slider for each person, side by side |
| **Someone drops out** | macOS pauses the movie for everyone | Presses play again about a second later |
| **When the movie's over** | Switch your output back yourself | Stop or quit, and your old output comes back |

Apple's [Share Audio](https://support.apple.com/guide/airpods/share-audio-on-iphone-or-ipad-dev3786f35c8/web) on iPhone, iPad and Apple TV 4K is made for AirPods and some Beats headphones. Earshare is for your Mac, with any brand.

## Install

You need a Mac with **Apple silicon** (M1 or later) and **macOS 14 or later**. Intel Macs aren't supported.

1. [Download **Earshare.dmg**](https://github.com/AJB93/earshare/releases/latest/download/Earshare.dmg), open it, and drag Earshare onto Applications.
2. Open Earshare. Your Mac blocks it the first time, because Apple hasn't checked it (it isn't notarised). Close the warning.
3. Go to **System Settings › Privacy & Security**, scroll down and click **Open Anyway**. You only do this once.
4. Say yes when it asks to use Bluetooth. That's how it finds and connects your headphones.

Rather not trust a stranger's download? The whole app is under 900 lines of Swift: read it, then [build it yourself](#build-it-yourself).

## Questions

**Why don't my volume keys work?**
macOS turns them off while sound goes to several outputs. Use the sliders in Earshare.

**Can more than two people listen?**
You can tick as many as you like. It's been tested with two Bluetooth pairs at once; beyond that, it depends on your Mac's Bluetooth.

**My headphones aren't in the list.**
Pair them with your Mac first. **Pair new headphones…** in Earshare opens the right settings.

**It couldn't reach my headphones.**
Make sure they're switched on, nearby and not connected to a phone.

**What has it been tested on?**
macOS 26, with Bose QC45 and Sony WF-1000XM5 headphones. Pressing play again after a dropout has been tested in Safari. If something's off on your setup, [open an issue](https://github.com/AJB93/earshare/issues).

## Build it yourself

You need Xcode or its command line tools, with Swift 5.9 or later.

```bash
git clone https://github.com/AJB93/earshare.git
cd earshare
./build.sh --install
```

| Command | What it does |
|---|---|
| `./build.sh` | Builds `build/Earshare.app` |
| `./build.sh --install` | Builds it and moves it to `/Applications` (quit Earshare first) |
| `./build.sh --dmg` | Makes `release/Earshare.dmg` |
| `swift run selftest` | Checks the audio engine on two real outputs, using silence. Add `bluetooth` to use connected headphones |

<details>
<summary><strong>How it works</strong></summary>

<br>

- **One sound, several outputs.** Earshare creates a stacked Core Audio aggregate device, makes it the default output, and turns on drift correction so the outputs stay together.
- **Dropouts are left to Core Audio.** Rebuilding the device whenever someone left made everyone else stutter, so Earshare only steps in for someone new.
- **Muted speakers keep time.** When everyone is on Bluetooth, the built-in speakers join in, muted, as a steady clock. Their settings are restored afterwards.
- **Pressing play again** uses Apple's private MediaRemote framework, because macOS has no public way to do it. If a future macOS removes it, Earshare carries on without that feature. See [`Playback.swift`](Sources/EarshareCore/Playback.swift).

</details>

## Merry Christmas 🎁

<p align="center"><a href="docs/images/christmas-poster.png"><img src="docs/images/christmas-poster.png" width="520" alt="Earshare Christmas poster: a gift-wrapped grid of illustrated people wearing headphones around the Earshare app"></a></p>

<p align="center">If Earshare saves your film night, give it a ⭐ so other people can find it.</p>

## Licence

[MIT](LICENSE) © 2026 Adam Broadbent. Earshare isn't affiliated with Apple, Bose or Sony.
