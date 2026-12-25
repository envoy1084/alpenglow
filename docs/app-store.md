# Store texts and checklist

Everything a store page for Alpenglow needs. It is a Mac app, so the Mac App Store rules apply, not the iPhone ones. The limits come from Apple's pages on [app information](https://developer.apple.com/help/app-store-connect/reference/app-information/app-information), [version information](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information) and [screenshots](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications).

## Texts

**Name** (30 characters)

> Alpenglow

**Subtitle** (30)

> Kayak a real Swiss lake

**Promotional text** (170)

> First light on Lake Brienz. Paddle a whole day with Lena, or pick an hour and the weather and go alone. No score, no hurry.

**Keywords** (100, commas and no spaces)

> kayaking,paddle,alps,switzerland,brienz,nature,relax,calm,boat,mountain,water,realistic,scenic

**Description** (4000, plain text)

> Alpenglow is a quiet kayaking game on a real lake in the Swiss Alps.
>
> You sit in a sea kayak on Lake Brienz, between Bönigen, Iseltwald and the Giessbach falls. The mountains, the lake bed, the woods and the houses stand where the Swiss survey measured them.
>
> PADDLE WITH LENA
> She knows the lake. She takes you out at first light, tells you what happened on these shores, and points out what swims and flies by. New to it? Her short lesson has you paddling in five minutes.
>
> OR GO ALONE
> Choose a place on the carved map. Choose the hour, the season and the weather, from mist at dawn to rain in October. Then just go.
>
> A BOAT THAT FEELS LIKE ONE
> It floats, leans, drifts in the wind and turns on its edge. Every stroke pushes real water. You can turn over, roll up again, or swim and climb back in. If you would rather stay dry, switch that off.
>
> MAKE IT YOURS
> Pack the deck, choose the paddle, the clothes and the colours. What you carry changes how the boat sits and how it takes the wind.
>
> KEEP THE DAY
> Take photos on the water. Your trips and pictures hang on the boathouse wall.
>
> FOR EVERYONE
> Change every key, or play with one hand. Subtitles, sounds in words, larger words, strong contrast, colour filters, mono sound and less movement are all there. Controllers work too.
>
> No ads, no accounts, no purchases. It never connects to the internet.
>
> Needs Apple silicon and 16 GB of memory.
>
> Survey data © swisstopo.

**Copyright**: 2026 Vedant Chainani

## Answers

| Question | Answer |
| --- | --- |
| Bundle ID | `xyz.envoy1084.alpenglow` |
| Version, build | 1.0.0, 1. Every upload needs a higher build number. |
| Category | Games: Simulation, then Adventure. It must match `LSApplicationCategoryType` in `Info.plist`. |
| Privacy | Data not collected |
| Privacy policy URL | The public address of [privacy.md](privacy.md) |
| Support URL | The Issues page of the repository. Apple wants a way to contact you there. |
| Encryption | None. `ITSAppUsesNonExemptEncryption` is off. |
| Age rating | None of the listed content. The paddler can turn over and swim ashore, nobody gets hurt. |
| Accessibility labels | Captions, Larger Text, Sufficient Contrast, Differentiate Without Color, Reduced Motion. Check each against Apple's criteria before you claim it. |

## Pictures

- Icon: `App/AppIcon.icon`, made by `make icon`. Xcode's `actool` turns it into every size and look.
- Screenshots: 1 to 10, 2560 x 1600 or 2880 x 1800, PNG or JPEG without transparency. Take them with `--captures`. Good ones to start with: sunrise behind Lena, mist, Iseltwald, clear water at the bank, the boathouse, the carved map, the boat, the journal.
- Preview film: optional, 15 to 30 seconds, only from the game itself.

## Already in the app

- [x] Icon, name, version, category and copyright
- [x] Privacy manifest, `App/Resources/PrivacyInfo.xcprivacy`
- [x] Game Mode and controller support
- [x] A reason for the one permission it asks for, headphone movement

## Still needed

For a download from your own site without the "Open Anyway" steps:

- [ ] A paid Apple Developer account
- [ ] Sign with a Developer ID and the hardened runtime, then [notarise](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

For the Mac App Store, also:

- [ ] Turn on the App Sandbox. Saves and photos then need new places, or a permission.
- [ ] Check the licences again. The model that spoke Lena's lines allows personal, non-commercial use, so a paid app would need a new recording.
