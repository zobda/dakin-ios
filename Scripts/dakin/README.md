# Dakin changes on top of Session

Dakin is built on [Session iOS](https://github.com/session-foundation/session-ios) (GPLv3).
These scripts keep Dakin's changes small so Session's updates still merge cleanly.

| Script | What it does | When |
|---|---|---|
| `strings.py` | Keeps Arabic and English in the string catalogues, renames Session to Dakin (credits to the Session Technology Foundation stay), sets Dakin's own wording. | Every CI build, before `xcodebuild`. Not committed, so the catalogues stay as Session ships them. |
| `brand.js` | Draws the DAKIN wordmark, the D mark and the app icon into Session's existing asset names (`SessionHeading`, `SessionGreen64`, `SessionGreen32`, `AppIcon`). | By hand after a brand change, then commit the images. Needs Playwright with Chromium. |
