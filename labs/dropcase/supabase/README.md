# Dropcase rankings

[Dropcase on Supabase](https://supabase.com/dashboard/project/xuptlvhbsvaosjsxtsbn) is the dedicated US West project in StealeLLC. The schema and rankings function are live. Game releases are separate.

## Play and scoring

Open Rankings from the splash screen. A round with a positive score unlocks Post score on the final screen. The server generates public aliases from an allowlist and the player hash. Aliases can repeat. Submitted tag text is ignored, including from earlier clients. Only rank, alias, score and a per-request ownership flag are returned. Each board shows the top 50 best scores from distinct identities, plus the viewer's own rank. The earlier post wins a tie. Today groups rounds by their UTC start date. Yesterday's rounds can still be submitted today.

Daily Challenge shows a definition and letter count. Players get identical four-choice pieces on each turn. The opening includes a solution, and subsequent pieces use a shared deck starting at the UTC day number multiplied by 37 modulo the deck length. Board-dependent rescue faces are disabled. Retries within the same UTC day repeat the deal. The Daily tab only includes today's challenge runs. Today and All time include both modes. The challenge flag records mode and the daily flag records a successful mystery solve.

Run `node tools/daily.mjs` only when deliberately rebuilding the shared openings, clues and deck. Ship the resulting assets/ranking.json with every client and the rankings function together.

All clients and the server use the UTC day number modulo the length of the 70-word list in assets/ranking.json. The first matching word per round earns double its normal points including crossing and chain effects. Other words in the wave and the 5,000-point empty-board bonus remain unchanged. Changing the rotation requires coordinating client releases and the function.

## Identity setup

Dropcase starts platform authentication on launch. Rankings shows the active identity and offers a manual retry. Use guest keeps subsequent rankings on the guest profile until the player reconnects. Platform authentication can complete without showing a prompt.

A guest ID belongs to one installation or browser profile. Clearing local data loses access to that guest identity. Apple, Google and guests have separate records. Connecting before posting uses the selected platform identity. Previously posted scores stay with their original identity.

- **iOS** Enable Game Center for co.steale.dropacase in the Apple developer account and App Store Connect. Sign with the matching team and a profile that includes the Game Center entitlement. Test Game Center on a signed device, then post and verify that the same player sees their rank on a second device. See [GameKit authentication](https://developer.apple.com/documentation/gamekit/authenticating-a-player) and [identity verification](https://developer.apple.com/documentation/gamekit/gklocalplayer/fetchitems%28foridentityverificationsignature%3A%29?language=objc).
- **Android** Configure Play Games Services for co.steale.dropcase. Add Android credentials for the signing certificate of each test or release build, a game server OAuth web client, and test accounts. Set dropcaseGamesId to the numeric Games project ID and dropcaseWebClient to the web client ID in ~/.gradle/gradle.properties. Set PLAY_CLIENT_ID to that same web client ID and PLAY_CLIENT_SECRET to its secret in the Dropcase Supabase Edge Function secrets panel. Keep the secret out of the clients and Git. Rebuild, connect with a tester, post and verify rank on another device. See [Play Games sign-in](https://developer.android.com/games/pgs/android/android-signin).

## Backend maintenance

Run these commands from labs/dropcase. Apply records.sql, challenge.sql and delete-scores.sql in that order only once to an empty project. For a different project, update the URL and publishable key in assets/ranking.json. The generated modules bundle the web scoring rules. The function retains the original dictionary for older clients. Clients with the filtered dictionary submit word set 2, which removes the entries listed in restricted-words.mjs. Verify the replay word set matches the client before deployment.

```sh
node --test test/*.test.mjs
node supabase/prepare.mjs
node release/check-rankings.mjs
supabase functions deploy rankings --project-ref xuptlvhbsvaosjsxtsbn --no-verify-jwt
```

JWT checks are disabled for guest access. The publishable key is public. The function checks the guest UUID or provider proof and replays placements and clear markers before calling a service-role-only RPC. The database stores a hashed identity, round ID, generated alias, score, word count, day, bonus flag and timestamp. Direct table access is closed to clients. Posting the same round for the same identity twice is idempotent.

## Before a competitive release

The replay validates placements, words, cascades and totals. Daily submissions also verify each chosen face against the shared deck. Classic deals are random and unverified. Neither mode verifies real-time player input. Guest IDs can be regenerated. Add a server-issued round seed, verification of Classic deals and extension windows, per-player and network rate limits, and short-lived provider proof replay protection before offering prizes.

## Score deletion

Keep ranking records until a player requests deletion. The client confirms the active identity and sends `deleteScores: true` and its usual guest or provider proof, without a round. The function derives the identity and calls the restricted delete RPC. Verify HTTP 200, an empty array and the response header `X-Dropcase-Deleted: 1` before showing success. Refresh the board separately. This affects all modes for that identity only. Local play history and other identities are unaffected.

Direct reads and writes by anonymous and authenticated API roles are denied. The [RLS enabled with no policy notice](https://supabase.com/docs/guides/database/database-linter?lint=0008_rls_enabled_no_policy) is expected for this private table. Keep that protection. Guest IDs function as credentials. Never include proofs or guest IDs in diagnostic output or ask players to send them. A public alias cannot prove ownership. See the privacy worksheet for manual support.
