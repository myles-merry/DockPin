<div align="center">

# 📌 DockPin

**Your Dock. One screen. No more wandering.**

A tiny macOS menu bar app that pins the Dock to the display *you* choose and stops it jumping to whichever monitor your cursor happens to brush past.

![macOS](https://img.shields.io/badge/macOS-13%2B-000000?style=for-the-badge&logo=apple&logoColor=white)
![Swift](https://img.shields.io/badge/Swift-5-F05138?style=for-the-badge&logo=swift&logoColor=white)
![Size](https://img.shields.io/badge/source-1%20file-6E56CF?style=for-the-badge)
![No Xcode](https://img.shields.io/badge/Xcode-not%20required-2EA043?style=for-the-badge)
![License](https://img.shields.io/badge/license-MIT-blue?style=for-the-badge)

</div>

---

## 😤 The problem

On a multi-monitor Mac, the Dock moves to whichever screen you push your cursor against the bottom of. Drag a window down, aim for a button near the bottom of your second monitor, and *whoosh*: the Dock has moved again.

macOS has no setting to stop this unless you turn off "Displays have separate Spaces", which also costs you the menu bar on every screen.

## ✨ The fix

DockPin lives in your menu bar and quietly guards the Dock edge of every screen **except** the one you picked.

| | |
|---|---|
| 🎯 **Pick a display** | Choose from the menu bar and it's done. Remembered across reboots and re-plugging. |
| 🧭 **Any Dock position** | Works whether your Dock is on the bottom, left or right. |
| 🖥️ **Monitor-aware** | Only real screen edges are guarded, so moving between stacked or side-by-side monitors still works. |
| ⏸️ **Pause anytime** | Switch it off from the menu without quitting. |
| 🚀 **Launch at login** | One click, using macOS's own login items. |
| 🪶 **Featherweight** | One Swift file, no dependencies, no Dock icon, no background services. |

## ⚙️ How it works

```
   Your chosen display               Any other display
 ┌───────────────────────┐        ┌───────────────────────┐
 │                       │        │                       │
 │                       │        │                       │
 │                       │        │      cursor stops     │
 │                       │        │      2 px short ↓     │
 │ ▔▔▔▔▔▔ Dock ▔▔▔▔▔▔▔▔▔ │        │ ┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄ │
 └───────────────────────┘        └───────────────────────┘
       Dock lives here             Dock can never be summoned
```

The Dock only switches screens when you push the cursor *into* its edge. DockPin uses a Quartz event tap to hold the cursor two pixels back from that edge on every other display, and cancels the "push". The Dock never gets the signal, so it stays where you put it.

## 📦 Install

You need **macOS 13 Ventura or later** and Apple's **Command Line Tools**. Full Xcode isn't needed.

```bash
xcode-select --install            # skip if you already have them

git clone https://github.com/myles-merry/DockPin.git
cd DockPin
bash build.sh --install           # builds, copies to /Applications, launches
```

Prefer to build without installing? Run `bash build.sh` and you'll get `DockPin.app` in the project folder.

## 🔐 First launch

DockPin needs **Accessibility** access to manage the cursor.

1. macOS will prompt you. If it doesn't, open **System Settings → Privacy & Security → Accessibility**.
2. Turn on **DockPin**. It starts working within a couple of seconds, with no relaunch needed.
3. Click the 📌 menu bar icon and choose your display under **Keep the Dock on**.
4. Optional: tick **Launch at Login**.

> **Dock already on the wrong screen?** Push the cursor to the bottom of your chosen display once to bring it home. After that it stays there.

## 🧰 Menu

```
Dock locked to LG UltraFine
─────────────────────────────
Keep the Dock on:
    ✓ LG UltraFine
      Built-in Retina Display (main)
─────────────────────────────
✓ Enabled
✓ Launch at Login
─────────────────────────────
Quit DockPin                ⌘Q
```

The icon dims when DockPin is paused, is waiting for permission, or can't find your chosen display. If your chosen monitor is unplugged, DockPin steps aside until it's back.

## 🩺 Troubleshooting

<details>
<summary><b>It stopped working after I rebuilt it</b></summary>

DockPin is ad-hoc signed, so every build has a new signature and macOS treats it as a different app. In **Accessibility** settings, remove DockPin with the **–** button, then add it again (or toggle it off and on).
</details>

<details>
<summary><b>I can't click the very bottom of my other screen</b></summary>

That's the 2 px guard zone doing its job. If something there needs a click, untick **Enabled** for a moment. You can change the zone size with `margin` in `Sources/main.swift`.
</details>

<details>
<summary><b>"Launch at Login" shows an error</b></summary>

macOS only allows login items for apps in `/Applications`. Install with `bash build.sh --install`.
</details>

<details>
<summary><b>The menu says "Needs Accessibility permission" but I've granted it</b></summary>

Use **Open Accessibility Settings…** from the menu, make sure the toggle is on, and give it a few seconds. If it's still stuck, quit and relaunch DockPin.
</details>

## 🗂️ Project layout

```
DockPin/
├── Sources/main.swift   # the whole app: event tap + menu bar UI
├── Info.plist           # bundle info (menu bar only, macOS 13+)
└── build.sh             # swiftc → .app → ad-hoc codesign → (optional) install
```

## 🗺️ Ideas

- [ ] Per-display guard size
- [ ] Global hotkey to toggle
- [ ] Notarised release build

## 📄 Licence

MIT. Do what you like with it. See [LICENSE](LICENSE).

---

<div align="center">
<sub>Made with ☕ and mild Dock-related frustration in Kent.</sub>
</div>
