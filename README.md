# Buckshot Roulette - One-Screen Multiplayer

[Русская версия](README.ru.md)

Local multiplayer mod for Buckshot Roulette (2-4 players on one screen). The game runs on a single PC or TV while players control their turns from phones in the browser - no phone app needed.

**Requirement:** the PC and all phones must be on the same local network (Wi-Fi / LAN).

![Selecting items on the phone controller](docs/screenshot-items.jpg)

![Choosing a target to shoot on the phone controller](docs/screenshot-target.jpg)

## How it works

- Adds a local multiplayer lobby with a QR code and IP switcher.
- Players join from their phones via browser and control items, aiming, shooting, Adrenaline steals, and Jammer targets.
- Private info stays private: Magnifying Glass hides the chamber on the shared screen behind an image from `censor_images/` and sends the shell type only to the active player's phone. Burner Phone also sends its hint directly to the phone.
- Languages: follows the game's language (EN, RU, UK, DE, ES, FR, PT, PL; fallback to EN).

## Installation

Requires an installed copy of Buckshot Roulette (Windows).

1. Download the `.zip` archive from **Releases**.
2. Extract `override.cfg` and `one-screen-multiplayer/` into the folder containing `Buckshot Roulette.exe`.
3. Launch `Buckshot Roulette.exe` directly (for the Steam version, run the `.exe` directly rather than through Steam).
4. In the main menu, open **ONE-SCREEN MULTIPLAYER**.
5. Connect all phones to the same Wi-Fi / LAN as the PC and scan the QR code in the lobby.

### If phones cannot open the page

- Run `one-screen-multiplayer/open_firewall_ports.bat` as Administrator to allow TCP ports `8080` and `8081` in Windows Firewall.
- If the PC has multiple network adapters (VPN, Docker, VirtualBox, etc.), click **SWITCH IP** in the lobby until your local Wi-Fi IP appears.

## Custom censor images

When someone uses the Magnifying Glass, the chamber on the shared screen is covered by a random image from `one-screen-multiplayer/censor_images/`. You can add or replace `.png` / `.jpg` files there.

## Rebuilding patches

Modified game script hooks live in `one-screen-multiplayer/patches/` and are packed into `one-screen-multiplayer.pck`. After editing `patches/`, rebuild with:

```bash
python one-screen-multiplayer/build_pck.py
```

## Uninstall

Delete `override.cfg` and `one-screen-multiplayer/` from the game directory. Original game files are not modified.

## License

Unofficial fan mod, not affiliated with Mike Klubnika or Critical Reflex. Requires the original game. Mod code is under the [MIT License](LICENSE).
