# The 4.0 App Store screenshots

Everything that makes the screenshot sets of AiGoodbye 4.0: iPhone 6.9
inch (1320 x 2868), iPad 13 inch (2064 x 2752) and Mac (2880 x 1800),
eight, eight and seven pictures in each of the 13 store languages. The
screens are real screens of a Debug build showing the sample content of
`DemoContent` (launched with `AIG_DEMO=1`; none of it exists in a Release
build).

| File | What it does |
| --- | --- |
| `demo_scenes/<language>.json`, `demo_scenes_gen.py` | The sample texts of the 4.0 scenes in 13 languages, and the generator of `Services/DemoContentScenes.swift`. |
| `floor_plan.py` | Draws the picture attached in the documents chat. |
| `shots400.sh` | Takes the iPhone or iPad screens in every language (`simctl`, no UI test). |
| `macshots400.sh`, `mac_windows.swift` | Takes the Mac windows from the isolated trial copy (`ci_scripts/mac-trial.sh`), with `screencapture -l`. |
| `mac_render.py`, `mac_title.swift` | For a Mac whose screen is locked (`RENDER=1 macshots400.sh`): the app draws its window itself and these add what AppKit draws, checked against a real picture pixel by pixel. |
| `captions400.json` | The headlines per store locale. |
| `compose400.py`, `compose400_mac.py` | Put a screen under its headline on the house canvas, at the store's sizes. |
| `finish400.py` | Contact sheets and `MANIFEST.json`; checks sizes, sRGB and that no picture has an alpha channel. |
| `site_images.py` | `docs/shot-1.jpg` to `shot-5.jpg` and `docs/og-image.png` from the English set. |

## A full run

```
APP=<derived data>/Build/Products/Debug-iphonesimulator/AIGoodbye.app
ALL="en-US de-DE fr-FR es-ES it pt-BR ru uk el ja ko zh-Hans zh-Hant"
./shots400.sh <iPhone simulator> iphone /tmp/raw/iphone "$APP" ${=ALL}
./shots400.sh <iPad 13 simulator> ipad /tmp/raw/ipad "$APP" ${=ALL}
./macshots400.sh <mac derived data>/Build/Products /tmp/raw/mac ${=ALL}
python3 compose400.py iphone69 /tmp/raw/iphone <out>/shots
python3 compose400.py ipad13 /tmp/raw/ipad <out>/shots
python3 compose400.py mac /tmp/raw/mac <out>/shots
python3 finish400.py <out>
python3 site_images.py <out>/shots <repo>/docs
```

The Mac pictures need an unlocked screen and a terminal that may record
it. On a locked screen, `RENDER=1 ./macshots400.sh ... <raw>/mac-render`
followed by `python3 mac_render.py <raw>/mac-render <raw>/mac <locale ...>`
gives pictures of the same size and look (they need the real pictures
`<raw>/mac/en-US/01.png`, `05.png` and `07.png` for the window buttons).
The trial copy runs under the identifier
`com.aigoodbye.AIGoodbye.mactrial.shots` in `/tmp/aig-mac-trial-shots`;
its stored data is removed before each language. Never run a Mac build
with the app's real identifier (see `mac-trial.sh`).

Russian, Ukrainian and Greek: Apple Intelligence does not speak them and
the model list says so, so there Qwen3.5 Vision 2B answers. The Simulator
gets it lent from the Mac's disk (`SMALL_MODELS=<folder>` with
`mlx-community/Qwen3.5-2B-4bit` in it), the Mac copy selects it.

The iPhone Simulator now and then puts a black capsule (the Dynamic
Island with something in it) into a picture. `finish400.py` does not see
that; look at the top of the raw pictures, or check the pixel at
(603, 95), and take the scene again (`ONLY=02 ./shots400.sh ...`).

## What is staged

- The Simulator has no microphone: the voice screen shows a finished turn
  (`AIG_DEMO_VOICE=1`).
- Two devices cannot be paired in a Simulator: the model list shows a
  sample paired Mac as connected (`AIG_DEMO_MAC=1`).
- The chats, the project, the notes, the recording and the lease are
  sample content written at launch; the names are invented.
