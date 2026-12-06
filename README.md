# Skyglide

A portrait Flutter game for Android. Tilt the top of the phone up to climb and down to descend. Each gate adds one point, and flying through the gold feather collects it. Every ten points advances the level. Flight speed increases with every gate through the 16th. Gate openings narrow every four points through the 40th. The title screen also supports vertical drag controls.

**তিনটি ডাক (Three Calls)** follows a kingfisher searching for its three chicks: ঝিলিক, মেঘলা and the youngest, টুকু. Every dawn the chicks call twice, pause, then টুকু calls last. The opening starts with that morning in the valley, then the morning when no call comes. Far away at the Crown, the chicks call from a golden cage, and two giants sweep the parent back to the valley. The animated return crosses all 75 levels, with the sixteen regions marked along the route, and ends with the parent's vow at dusk. Skip the opening to begin immediately, or replay it from the book on the title screen. Tilt calibration begins after the opening.

After each of the first fourteen guardians, a memory of the chicks appears while the guardian falls. The next gate waits until the memory ends. A memory seen on an earlier flight appears only in the victory notice. The book on the title screen keeps every memory collected.

Defeating the fifteenth guardian at level 75 opens the nest. Two chicks fly out together. After a pause, টুকু calls last and comes out. After the reunion, continue the same flight into the repeating Crown course. The book also unlocks the reunion for replay. Both films have their own music, follow the sound setting, pause in the background and offer reduced motion when enabled on the device. Regenerate the story music and call cues with `python3 tool/story_audio.py`.

Moon Valley begins at level 8 (70 gates). Gates with glowing rims drift vertically. Three moon feathers charge a shield that absorbs contact with one gate.

Feathers also go into a balance saved on the phone across flights. After a crash, spend 50 feathers to continue at the same position, score and level. The gate that caused the crash is safe to pass on that continue. Starting a new flight is free.

Hold the playfield to boost up to 1.5× and release to return to cruise speed. In touch mode, drag immediately to steer at cruise speed, or hold briefly before dragging to boost. A second finger can boost independently. Fifteen courses unlock at levels 5, 10, and every fifth level through 75. The final course keeps remixing four-gate sequences.

At gate 40 and every 50 gates afterward, a guardian blocks the entrance to the next region. The story introduces 15 different bird guardians. Difficulty rises after every five fights. Ember Hornbill and Star Peacock guard the Crown. Defeat 6, 8 or 10 chicks to break the guardian's shield. Each chick earns one feather. Escaping chicks are replaced. The guardian approaches for a duel and calls in reinforcements. Watch the dashed warnings before its attacks. At half health it attacks faster. A win earns 10, 15 or 20 feathers and opens the next gate. After level 75, the full roster repeats at tier three with 10% of base health added each five-fight cycle. Only gates count toward the score.

The first time a guardian arrives, flight pauses for an illustrated Bengali field card about its real species, habitat, diet and identifying features. Tap **এবার উড়ি** to begin the encounter. Open **পাখির বই** on the title screen to revisit birds you have met, even if you lost the fight. The collection is saved on the device, and all cards work offline.

Steer with tilt or drag during fights. Fire eggs launch automatically. Tap **Ice** to freeze a target for 2.5 seconds, **Bolt** to chain through up to four chicks, or **Bomb** to clear nearby shots and hit an exposed boss for eight damage. Ice, Bolt and Bomb recharge in four, five and six seconds respectively. Each fight starts with three hearts. A charged Moon shield absorbs the first hit. Taking a hit gives 1.2 seconds of protection. A 50-feather continue restores three hearts and gives two seconds of protection while preserving boss health.

Run `flutter run` on a connected Android device. Build the arm64 APK with `flutter build apk --release --target-platform android-arm64`. Run the sensor, collision and gameplay tests with `flutter test`.

The generated game art is in [assets/flight](assets/flight) and the species portraits in [assets/birds](assets/birds). The [artwork manifest](artwork.json) contains the ImageGen prompts.
