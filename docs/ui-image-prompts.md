# Vinostoria UIイメージ画像生成プロンプト（GPT Image 用）

使い方: ChatGPT（GPT Image）にブランド画像3点（アイコン／ワードマーク／キービジュアル）を添付し、まず①共通スタイルを貼り、続けて画面ごとのプロンプトを同じ会話で1つずつ送る。全画面で同じサンプルワイン（ルイ・ジャド ブルゴーニュ ピノ・ノワール 2021。ワイン名は生産者＋銘柄で、ピノ・ノワールは品種名として属性にだけ出す）を使うこと。

---

## ① 共通スタイル（最初に貼る）

```
Use the three attached images as the brand reference for my iOS app "Vinostoria" — a wine storytelling app. The attachments are: the app icon (antique-gold wine-label frame with an ivory serif "V" entwined with a vine leaf, on deep burgundy), the wordmark ("Vinostoria" in ivory serif), and the key visual (a wine bottle whose label unfolds like storybook pages into a vineyard landscape with sun and rain). Generate high-fidelity iOS app UI screen designs, one screen per request, portrait iPhone format, full-screen app UI only (no phone frame mockup, no hands, no presentation background).

Brand and concept:
- The app's single user journey: the user scans a wine bottle, flips through story cards about that bottle (grape → land → maker → glass), drinks it while noticing one attention point, then records it with a 5-star rating (the only required field) plus optional slider ratings. Records accumulate, past bottles connect, and a world wine map gradually fills with color.
- The center of the app is "the one bottle I drank" — never other people's ratings, rankings, or prices. Do not show ratings from other users, review counts, or price tags anywhere. The only stars in the app are the user's own 5-star rating on the record screen.
- Avoid an AI-generated look: no gradient-gold oversized pill buttons, no decorative icon for every row, no ornamental dividers or patterns. Use flat colors and controls that look like real native iOS (SwiftUI) components — restrained, believable, buildable. Gold is flat and used in small accents only.
- Design language: iOS 26 "Liquid Glass" — translucent glass material ONLY on the floating control layer (tab bar, buttons, sheets, chips), refracting the content behind it. The content layer itself is never glassy: it is bottle photography, calm solid surfaces, and story cards styled like wine labels and book pages.
- Color palette taken from the icon: deep burgundy-brown (#2E100B) backgrounds, warm ivory (#F3EBD9) text and card surfaces, antique gold (#C6A15B) used sparingly for accents, progress, and the scan button.
- Typography: elegant classical serif (like the wordmark) for wine names and headings; clean modern sans-serif for body and UI labels. Cards are styled like wine labels (caption plates) and storybook pages.
- UI text is Japanese. Use exactly the labels I specify in each screen prompt, spelled correctly. Keep the amount of text small on every screen.
- The bottom tab bar has five elements — house icon (home), globe icon, a central gold scan button, book icon, person icon (My Page, far right) — ICONS ONLY, with no text labels under the icons. The icons must read instantly on their own. There is no My Page icon at the top right of any screen; My Page lives only in the tab bar.
- Use the same sample wine on every screen for continuity: a red wine bottle, label text "Louis Jadot / Bourgogne Pinot Noir 2021". The wine's name is the producer + wine name: "ルイ・ジャド ブルゴーニュ". The grape "ピノ・ノワール" is an attribute shown in sub-lines (region / grape / vintage), never as the wine's name — a grape variety is not a wine's name.
- Mood: quiet, warm, like an old winery library. Friendly for beginners — no intimidating jargon, no clutter, generous margins.
```

## ② ストーリーカード（グラス）— 一番大事な画面

```
Generate the story card screen — the heart of the app. Background: deep burgundy-brown (#2E100B). The upper third shows a photograph of the sample wine bottle standing on a dark wooden table in warm candlelight. Below it, one large ivory story card styled like a wine label crossed with a storybook page, with softly rounded corners and a thin antique-gold border, containing in dark-brown Japanese text:
- A small gold top row: "ストーリー" on the left and progress "4 / 4" on the right.
- A serif heading: "グラス".
- A short body text: "冷涼な土地でゆっくり熟したぶどうは、酸が残ります。だから一口目がすっきり感じるのです。"
- A highlighted discovery box with a thin gold border: "発見 3: この味のすっきり感は、冷涼な気候の証拠".
- The most prominent element, a gold-accented line: "飲む前の注目ポイント: 最初の一口は、酸の立ち方に注目".
- A small, quiet source line at the bottom of the card: "出典: ブルゴーニュワイン委員会".
Bottom: a floating Liquid Glass tab bar is NOT shown on this screen; instead a row with a quiet text button "戻る" and a prominent glass button "飲んでみる" with a gold arrow. The next card peeks in slightly from the right edge, suggesting swipe-to-flip cards.
```

## ③ ホーム（ダッシュボード型、2026-11-27 採用）

```
Generate the home dashboard screen. Top: the attached key visual as a wide banner (the wine bottle whose label unfolds into a vineyard landscape), with the Vinostoria icon and wordmark centered over its upper part. Below on the deep burgundy-brown (#2E100B) background:
- One large ivory card for the latest bottle: a tall narrow bottle photo on the left; on the right the wine name in dark-brown serif "ルイ・ジャド ブルゴーニュ", a caption "ブルゴーニュ / ピノ・ノワール種 / 2021", a small line "ストーリー 2 / 4" (progress as numbers only — never a progress bar), and a burgundy button "ストーリーを読む".
- One wide dark glass button with a scan-frame icon: "新しいワインをスキャン".
- Two smaller ivory cards side by side: "最近の一杯" with a small open-book illustration, and "広がるワインの世界" with a small world map illustration whose France is colored gold.
- Below, the start of the collection list: a small ivory caption "飲んだワイン 12本" and the top of the next bottle record card.
Wine names are producer + wine name, never a grape variety alone. No prices, no other users' ratings. Bottom: a floating Liquid Glass tab bar with icons only and no text labels — a house icon (selected), a globe icon, a central gold scan button (camera icon), a book icon, and a person icon (My Page) at the far right.
```

## ④ スキャン画面

```
Generate the scan screen: a live camera view of a wine bottle standing on a restaurant table in warm, dim light fills the screen. Centered over the bottle, a tall thin antique-gold viewfinder frame with softly rounded corners shaped to fit a wine bottle, echoing the wine-label frame of the app icon. Top: a small floating glass pill with the text "ボトル全体を枠に合わせてください". Below the frame, two small glass mode chips: "ボトル" (selected, gold) and "ラベル". Bottom center: one large floating Liquid Glass circular shutter button with a gold ring. A small glass button at the bottom left labeled "ライブラリ". There is no search button anywhere on this screen — scanning the bottle in front of you is the only way in. Everything else is the camera image — minimal, quiet, focused.
```

## ⑤ かんたん記録（2026-11-27 改定版。Apple ヘルスケアの気分記録スクリーンショットも一緒に添付して渡すこと）

```
Generate the record screen, premium and native-looking like a real shipping iOS app — use the attached Apple Health "State of Mind" screenshot only as a reference for the slider style, not for its colors or layout. Restrained, but with real material depth: subtle shadows, a faint warm vignette over the deep burgundy-brown (#2E100B) background, and controls grouped on a very slightly lighter burgundy panel with a hairline ivory border at low opacity. Do not include a phone status bar.
- Top: a small photo of the sample wine bottle next to its name in ivory serif "ルイ・ジャド ブルゴーニュ" and a small caption "ピノ・ノワール種 / 2021". No headline sentence below it. Only the wine name is serif — all UI labels below are clean sans-serif.
- First and only required section: a small ivory sans-serif label "評価" and one row of five SF Symbols-style stars, four filled in antique gold with a soft shadow and one thin outline — a personal 5-star rating, sized like a real app control, not stickers.
- A quiet section header in small muted ivory: "任意".
- Three slider rows in the Apple Health style: each has a small ivory sans-serif label, a rounded track whose filled portion left of the knob is antique gold and the rest a darker muted brown, a white round knob with a soft drop shadow, and small end labels: "重さ" with ends "軽い" / "重い", knob slightly left of center; "口あたり" with ends "すっきり" / "まろやか", knob at center; "酸味" with ends "弱い" / "強い", knob slightly right of center.
- One simple single-line text field with placeholder "メモ（任意）", subtle inner shadow and hairline border.
- Bottom: one antique-gold button "保存する" with burgundy text at normal iOS height (about 50pt), corner radius 14, with a subtle glass sheen and soft shadow — tactile and premium, not a flat sticker.
No chips, no pill-shaped answer buttons, no decorative icons, no ornamental dividers, no question about any attention point. Calm, expensive-feeling, and buildable in SwiftUI.
```

## ⑥ ワイン世界地図（看板機能）

```
Generate the world wine map screen on a deep burgundy-brown (#2E100B) background. Heading in ivory serif: "ワイン世界地図" with a small caption "飲んだ産地が、色づいていく". The main area is an elegant simplified world map drawn in thin ivory lines on the burgundy background, like an antique atlas. Only the regions the user has drunk are filled: France in antique gold, Italy in a muted vine green, Chile in a soft terracotta — all other countries remain outline only. A small gold pin and label "ブルゴーニュ" marks France. Below the map, one ivory card: "新しく色づいた産地: ブルゴーニュ" with a line "ルイ・ジャド ブルゴーニュで解放されました". Bottom: the same floating Liquid Glass tab bar as the collection screen — icons only, no text labels: house icon, globe icon (selected), a central gold scan button the same visual weight as the other screens (flat gold, not a large glowing gradient orb), book icon, and a person icon (My Page) at the far right. Keep header ornaments to one small divider so the map gets the space. Add a small quiet line under the caption: "3か国 ・ 4産地" (progress as numbers only). No prices, no rankings, the mood of a travel atlas being filled in by drinking.
```

## ⑦ オンボーディング（任意）

```
Generate an onboarding screen using the attached key visual as the full-screen background image (the wine bottle whose label unfolds into a vineyard storybook landscape), darkened slightly toward the bottom. Centered near the bottom, a floating Liquid Glass panel containing: the Vinostoria wordmark in ivory serif, the Japanese headline "その一杯には、まだ知らない物語がある。" in ivory, a smaller line "Every wine has a story worth discovering.", and one prominent gold button "まずはスキャンしてみる". Quiet, cinematic, luxurious — like the cover of a storybook about wine.
```
