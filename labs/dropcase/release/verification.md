# Dropcase · preflight evidence

Reviewed December 28, 2026. Recommendation is internal testing only. These checks concern local unsigned builds and the approved Supabase change. No website, app store or pricing changes were published.

| Area | Evidence | Remaining checks |
| --- | --- | --- |
| iOS | 9 iPhone 17 Pro UI tests passed during development. The final iPad Pro 11-inch run passed rotation with a placed letter, swipe outside the board, pause and resume, return home, privacy and canceling deletion. iPad mini A17 Pro and Pro 13-inch M5 also passed rotation and play. An unsigned iOS Release build compiled. | Recheck the signed archive and supported OS range. Complete physical performance, accessibility, purchase and provider tests. |
| iPhone Duo | Three outer-screen UI tests passed, covering gestures, navigation and rankings. | The installed 27.1 runtime rejects hinge reads and writes. The installed 27.2 runtime rejected creation of a Duo. Recheck inner display, fold during play and closing with a keyboard visible on compatible hardware or runtime. |
| Android | API 37 unsigned AAB, 11 unit tests, 0 release lint errors and 11 warnings. An isolated 16 KB foldable emulator preserved gameplay across folding and wide resizing. Both ABIs passed native alignment checks during development. [Release dependencies](android-dependencies.txt) and bundled runtime notices included. | Test signed store splits, Play Games, low-end ARM hardware, tablets, display cutouts and hinge positions. Lint warnings cover programmatic view constructors, accessibility click handling and text localization. |
| Rules and rendering | 60 web tests passed. All 70 native Swift daily rounds matched local server replay. The first clear and score timing checks passed at simulated 30, 60 and 120 Hz with reduced motion on and off. Both packaged apps contain matching dictionary data, cues, guide, ranking config, privacy notice and game licenses. | Simulated time steps do not measure physical FPS. Measure frame intervals and thermal behavior on hardware. Review new sound effects with haptics. |
| Production rankings | Supabase function v3 and score deletion migration applied. Guest smoke test rejected a mismatched score, accepted a valid Daily replay, returned a generated alias on all three boards, and accepted a duplicate retry without duplicating the visible row. Another guest's deletion left the test entry intact. Deletion by its owner left zero rows. Classic insert and retry also passed a rolled-back SQL check. | Test signed Apple and Google identity paths separately. The guest credential is installation-specific. Classic deals and live timing cannot be independently proven. Add abuse limits before scaling. |
| Security and privacy | Supabase health, performance and security scans completed. The only finding was [RLS enabled without policies](https://supabase.com/docs/guides/database/database-linter?lint=0008_rls_enabled_no_policy), intentional for a server-only table. Direct client access and direct client execution of deletion were denied by grant checks. | Review provider traffic, support procedures and backups. Publish the reviewed policy and add store URLs. |
| Content | 192,077 entries and 70 daily clues checked for completeness. A narrow scan identified 281 possible sensitive entries. Generated effects replace unverified audio. | Review the flagged entries and other sensitive terms, age ratings, licenses, trademarks and store terms with qualified reviewers. See the [release checklist](README.md). |

## Repeatable offline checks

From labs/dropcase with Node 24+, Swift, Python 3 and native SDKs installed, run the following commands. The ranking check mocks database requests and cannot post a live score.

```sh
node --test test/*.test.mjs
node supabase/prepare.mjs
node release/check-rankings.mjs
bash ios/Tools/check-rounds.sh
node tools/cues.mjs --check
node release/check-content.mjs
node release/sync-privacy.mjs --check
(cd android && ./gradlew :app:testDebugUnitTest :app:lintRelease :app:bundleRelease)
python3 release/check-bundles.py "$APP_PATH" android/app/build/outputs/bundle/release/app-release.aab
```

Set APP_PATH to the built iOS .app directory. After editorial changes to privacy.html, run node release/sync-privacy.mjs and rebuild both applications. Keep internal worksheets and build outputs off the public site.
