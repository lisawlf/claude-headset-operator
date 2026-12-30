# Claude Headset Operator

Turn the call button on your USB headset into a voice button for Claude on the Mac. Dictate with [Wispr Flow](https://wisprflow.ai), then jump to Claude and back, without touching the keyboard.

![A headset and its call button: double-press to start dictating, press once while recording to stop and paste, press once otherwise to go to Claude or back again](docs/headset.svg)

| Call button | What it does |
|---|---|
| Double-press | Starts recording in Wispr Flow |
| Press once while recording | Stops, and Wispr Flow pastes the text at your cursor |
| Press once when not recording | Switches to Claude, or from Claude back to the app you were in |

The volume buttons keep working as usual.

## What you need

- A Mac with macOS 14 or later (tested on macOS 27.3)
- [Wispr Flow](https://wisprflow.ai) and the Claude desktop app
- A supported headset. **Only the wired Jabra Evolve 20 MS has been tested.** See [Other headsets](#other-headsets).
- Apple's command line tools. If you don't have them, run `xcode-select --install`.

## Get the headset

This project was made with the **Jabra Evolve 20 Mono, optimized for Microsoft Teams**: [see it on Amazon.de](https://www.amazon.de/dp/B0DX7CKDH3) (not an affiliate link).

Choose these options on the product page:

| Option | Choose |
|---|---|
| Style | Mono |
| Connection | USB-C + USB-A adapter |
| Configuration | Optimized for Microsoft Teams ("Optimiert für Microsoft Teams") |

Other versions, such as stereo or "all platforms", haven't been tested and may use different USB IDs. The code is set up for `0x0b0e` and `0x0302`. If yours has different IDs, see [Other headsets](#other-headsets).

## Install

```bash
git clone https://github.com/lisawlf/claude-headset-operator.git
cd claude-headset-operator
./install.sh
```

The helper starts right away and at every login. It waits in the background, so you can plug the headset in and out whenever you like. It needs no Accessibility permission and no admin password.

To remove it, run `./uninstall.sh`.

## Send messages by voice

Wispr Flow can press Enter for you. Turn on the **Press Enter** command in its experimental settings, then end your dictation with "press enter". The message is sent straight away, so leave the words out when you want to read it first.

## Good to know

- When the headset connects, its call light turns on for a moment. The Evolve 20 only reports a double-press after it has been in a call, so the helper briefly signals one. Wait about 5 seconds after plugging in before you use the button, and plug the headset in before you join a call, not during one.
- After a single press, wait about 4 seconds before pressing again. The Evolve 20 seems to miss presses during that time.
- The mute button isn't used. On the Evolve 20 it only sends a signal while the headset is in a call.
- The helper doesn't know about calls. If you also use the headset for calls, the call button will still trigger these actions.
- Switching back returns you to the app you came from, not to an exact window.

## Other headsets

The helper looks for one headset model by its USB IDs. To try another one:

1. Find its vendor and product ID in System Information, under USB.
2. Stop the installed helper with `./uninstall.sh` if you have it, then watch what the headset sends when you press the call button:

   ```bash
   swiftc Sources/main.swift -o /tmp/headset-test
   /tmp/headset-test --monitor --vendor 0x0b0e --product 0x1234
   ```

3. It should work if a single press shows `page=0x000b usage=0x20 value=1` and a double-press shows `page=0x000b usage=0x24 value=1`. Install it with the same IDs:

   ```bash
   ./install.sh --vendor 0x0b0e --product 0x1234
   ```

If it works with your headset, please open an issue with the model and IDs so it can be listed here.

To switch to a different app instead of Claude, add `--app` with its bundle ID, for example `./install.sh --app com.apple.Notes`.

## Privacy

The helper reads the headset's buttons, which app is in front, and whether Wispr Flow is using the microphone. It doesn't record audio, read your text or connect to the internet. Its log only lists button actions and is stored at `~/Library/Logs/claude-headset-operator.log`.

## License

[MIT](LICENSE)

This is an independent project. It is not affiliated with or endorsed by Anthropic, Wispr Flow or Jabra, and their names belong to their owners.
