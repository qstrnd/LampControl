<p align="center"><img src="docs/images/icon.webp" width="96" alt=""></p>
<h1 align="center">Lamp Control</h1>
<p align="center">An unofficial iPhone app that controls Tuya / Smart Life Wi-Fi lamps<br>directly over your local network, without the cloud.</p>

<p align="center">
  <img src="docs/images/home.webp" width="31%" alt="Home screen with two rooms, their brightness and presets">
  <img src="docs/images/gradient.webp" width="31%" alt="A room with two lamps showing a gradient from orange to pink">
  <img src="docs/images/color-wheel.webp" width="31%" alt="Choosing a gradient's colors on the color wheel, in dark mode">
</p>

## Features

- **Rooms, not single lamps:** power, brightness and presets for a whole room, or everything off with one button.
- **Gradients, still or moving:** two or three colors along each lamp, the same on all lamps or different.
- **Surprise Me:** random colors that match a mood, such as relaxing, energizing or romantic.
- **Siri and Control Center:** "Set Living Room to Candle with Lamp Control", or your own commands.
- **Private:** talks only to your lamps. No account in the app, no tracking, and the lamps' keys stay in the Keychain.

[More about using the app](docs/guide.md)

## Get started

You need an iPhone with iOS 26 and lamps that already work in the Smart Life app.

1. Put [your own team and app ID](docs/development.md#run-it-on-your-iphone) into the project and run it with Xcode.
2. [Connect your lamps](docs/connect.md): a step-by-step guide without technical terms. An AI assistant can help you with
   [these instructions](docs/connect-with-ai.md).

Only tested with the Lanmonlily RGBICW floor lamp. Others may work if they use Tuya's protocol 3.5 and the same
[data points](docs/lamp-data-points.md).

## Development

SwiftUI and a separate Swift package for the protocol, without third-party dependencies.
[How it is built](docs/development.md)

## License

[MIT](LICENSE)

---

Lamp Control is an independent project. It is not made, supported or approved by Tuya or Smart Life, whose names belong
to their owners.
