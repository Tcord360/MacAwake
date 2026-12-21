# Keep Awake (MacMod's tool)

A tool for [MacMod's](https://github.com/Tcord360/MacMods) that stops your Mac from going to sleep.

- **Keep Awake for 15 Minutes**, **30 Minutes**, **1 Hour** or **Until Turned Off**, from its submenu in the MacMod's menu or from its page in Settings. Picking a time again starts the clock over.
- **Coffee mug in the menu bar** (on by default, toggle in Settings): click it for a small Liquid Glass menu with 15 min, 30 min, 1 hour, until turned off and Turn Off. It fills while the Mac is kept awake.
- **Keep Display On** (on by default): turn it off to let the screen sleep and lock as usual while downloads, renders and other work keep running.
- **Turn off when the battery runs low** (on by default, below 10%), so a forgotten Keep Awake doesn't drain a laptop.

It uses a macOS power assertion, the same thing `caffeinate` does, and lets go of it when the time is up, when you turn it off or when the tool is switched off. Closing a laptop's lid still puts it to sleep unless an external display is connected.

## Building

`macmod/build_module.sh` builds `build/macmod/KeepAwake.macmod.zip` and `module.json`. On every push to `main`, GitHub Actions builds it and publishes both to the `macmod` release, where MacMod's picks it up.
