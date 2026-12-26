# Lettrix rankings

[Lettrix on Supabase](https://supabase.com/dashboard/project/xuptlvhbsvaosjsxtsbn) is the dedicated US West project in StealeLLC. The schema and rankings function are live. Game releases are separate.

## Play and scoring

Open Rankings from the splash screen. A round with a positive score unlocks Post score on the final screen. Tags are public, can repeat, and use 1–12 uppercase letters, digits or underscores. Each board shows the top 50 best scores from distinct identities, plus the viewer's own rank. The earlier post wins a tie. Today groups rounds by their UTC start date. Yesterday's rounds can still be submitted today.

Daily Challenge shows a definition and letter count. Players get identical four-choice pieces on each turn. The opening includes a solution, and subsequent pieces use a shared deck starting at the UTC day number multiplied by 37 modulo the deck length. Board-dependent rescue faces are disabled. Retries within the same UTC day repeat the deal. The Daily tab only includes today's challenge runs. Today and All time include both modes. The challenge flag records mode and the daily flag records a successful mystery solve.

Run `node tools/daily.mjs` only when deliberately rebuilding the shared openings, clues and deck. Ship the resulting assets/ranking.json with every client and the rankings function together.

All clients and the server use the UTC day number modulo the length of the 70-word list in assets/ranking.json. The first matching word per round earns double its normal points including crossing and chain effects. Other words in the wave and the 5,000-point empty-board bonus remain unchanged. Changing the rotation requires coordinating client releases and the function.

## Identity setup

A guest ID belongs to one installation or browser profile. Clearing local data loses access to that guest identity. Apple, Google and guests have separate records. Connecting before posting uses the selected platform identity. Previously posted scores stay with their original identity.

- **iOS** Enable Game Center for com.fabiosasso.lettrix in the Apple developer account and App Store Connect. Sign with the matching team and a profile that includes the Game Center entitlement. Test Game Center on a signed device, then post and verify that the same player sees their rank on a second device. See [GameKit authentication](https://developer.apple.com/documentation/gamekit/authenticating-a-player) and [identity verification](https://developer.apple.com/documentation/gamekit/gklocalplayer/fetchitems%28foridentityverificationsignature%3A%29?language=objc).
- **Android** Configure Play Games Services for com.fabiosasso.lettrix. Add Android credentials for the signing certificate of each test or release build, a game server OAuth web client, and test accounts. Set lettrixGamesId to the numeric Games project ID and lettrixWebClient to the web client ID in ~/.gradle/gradle.properties. Set PLAY_CLIENT_ID to that same web client ID and PLAY_CLIENT_SECRET to its secret in the Lettrix Supabase Edge Function secrets panel. Keep the secret out of the clients and Git. Rebuild, connect with a tester, post and verify rank on another device. See [Play Games sign-in](https://developer.android.com/games/pgs/android/android-signin).

## Backend maintenance

Run these commands from labs/lettrix. Apply records.sql followed by challenge.sql only once to an empty project. For a different project, update the URL and publishable key in assets/ranking.json. The generated modules bundle the exact web scoring rules and dictionary for the function.

```sh
node --test test/*.test.mjs
node supabase/prepare.mjs
supabase functions deploy rankings --project-ref xuptlvhbsvaosjsxtsbn --no-verify-jwt
```

JWT checks are disabled for guest access. The publishable key is public. The function checks the guest UUID or provider proof and replays placements and clear markers before calling a service-role-only RPC. The database stores a hashed identity, round ID, public tag, score, word count, day, bonus flag and timestamp. Direct table access is closed to clients. Posting the same round for the same identity twice is idempotent.

## Before a competitive release

The replay validates placements, words, cascades and totals. Daily submissions also verify each chosen face against the shared deck. Classic deals are random and unverified. Neither mode verifies real-time player input. Guest IDs can be regenerated. Add a server-issued round seed, verification of Classic deals and extension windows, per-player and network rate limits, short-lived provider proof replay protection, and tag moderation before offering prizes.
