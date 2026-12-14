<img src="assets/icon.svg" width="64" height="64" alt="">

# ZipSwap

A menu bar app for every Claude Code and Codex account you have. It shows usage
and reset times for each one, switches between them in a click, and switches
automatically when the active account gets close to its limit.

Claude accounts go through [claude-swap](https://github.com/realiti4/claude-swap)
(`uv tool install 'claude-swap[menubar]==0.28.0'`); ZipSwap never touches Claude credentials itself.
Codex accounts are kept by ZipSwap: each saved account has its own folder under
`~/Library/Application Support/ZipSwap/Codex/<id>/auth.json`, switching copies
that file into `~/.codex/auth.json`, and usage, resets and credits come from
`codex app-server`.

## The panel

Click the menu bar item to open the panel. It follows the system's light or
dark appearance and shows every account as a card: its email, a status line,
then its Weekly limit, watched-model limits and Session last (a plan without a
Session limit says None there), then its free resets, which sit on the same line
on every card of a provider. The status line says when the Claude sign-in ends;
in its last three days it turns orange and offers **Renew**, which signs that
account in again in your browser. When a card's numbers are older than usual,
the right end of the same line says so in orange: "Paused to 19:00" when
Anthropic paused usage reads, or "Read 12m ago" when a read is late.

- The account in use has a green card and an **Active** badge. The account
  auto-switch moves to next has a purple card and a **Next** badge and sits
  beside it. When no account qualifies, a line above the cards says so.
- Codex reports its free resets, and **Use** spends one. Claude doesn't report
  them outside claude.ai, so enter each Claude account's Weekly and Fable reset
  counts and their last day in Settings; the row shows both ("1 Weekly · 2
  Fable"). **Use** asks in the row itself, first which kind when the account has
  both, then **Count** counts one off and **claude.ai** opens the page to claim it. A Claude
  account at its limit without a count gets a **Check** link to Settings >
  Usage on claude.ai instead; sign in there as that account.

Each card's status line ends with what its plan costs a month, and the bar at
the bottom adds up every plan that renews, hidden accounts included. Cancelled
plans stay out of the total; hover it to see what they come to. No provider reports what an account is billed, so enter
each price in Settings under Subscription. Until you do, a plan with a single
US list price uses it (Claude Ultra $200, Max $100, Pro $20); ChatGPT Pro and
Google AI Ultra come at several prices, so those cards stay blank and the total
marks them with an orange sign until you add them. A Claude card's plan chip
shows the plan Claude Code saved at sign-in, such as Ultra.

Click any amount to flip between left and used, and any reset to flip between a
countdown and a clock time; the ⋯ menu has the same two switches. **Next update
in …** counts down to the next refresh; click it or press ⌘R to refresh now.
The copy button puts a picture of the cards on the clipboard. Right-click
an account for Renew Sign-In, Skip in Auto-Switch and the rest.

The menu bar shows the active Claude account's tightest limit, and the active
Codex account's when it has 30% or less left and isn't used up. With several accounts, the mark
carries the account's initial. When the account in use reaches 90% and
auto-switch has nowhere to go, ZipSwap sends one notification for that limit
window.

## When Claude auto-switch can't read usage

claude-swap's engine switches when the active account crosses the line set in
Settings. It decides from Anthropic's usage API, which allows about 30 reads an
hour per account. Within 15 points of the line the engine reads every minute,
so a long session can run out of reads before the line; while that 429 lasts,
the engine keeps trusting the last reading and reports "below the line" even
after Claude Code has stopped. ZipSwap adds its own checks on every refresh:

- **Stopped readings.** When the active reading is more than six minutes old
  and within 15 points of the line, ZipSwap switches to the account with the
  most room. An account it leaves isn't chosen again until a newer reading
  shows room.
- **Claude Code's own report.** With **Switch When Claude Code Hits a Limit**
  on (Settings, needs the Claude integration), a usage-limit stop in a session
  on the default login switches at once. Sessions with their own
  `CLAUDE_CONFIG_DIR` are ignored, and so is a report contradicted by a fresh
  reading with room.
- **A stalled engine.** An engine that says nothing for 15 minutes is
  restarted; one that stops after repeated failures sends a notification, and
  an account past its line or at its limit for five minutes is still switched.
- **Nowhere to go.** When no other account has a recent reading with room,
  ZipSwap says so in a notification and in Settings instead of waiting silently.

Settings shows the engine's last decision under the Claude switch. Codex
auto-switch needs at least two saved Codex accounts.

The design follows [OpenUsage](https://github.com/robinebers/openusage) (MIT);
see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Build and install

```sh
brew install xcodegen          # once
scripts/build.sh --install     # builds and installs to ~/Applications
```

With the ZipLyne Developer ID in your keychain the build is signed with it;
without it the build is signed ad hoc, which runs fine locally but can't take
updates from the published releases.

ZipSwap registers itself as a login item on first launch (turn it off in the
panel's ⋯ menu or the dashboard). Reset times use Asia/Jerusalem, including DST,
and a 24-hour clock. Switching changes the default CLI profile; existing Orca
or terminal profiles may keep their own login.

Build output goes to `~/Assets/ZipSwap/temporary/build` (or `ZIPSWAP_BUILD_DIR`).
Installation stages and verifies the replacement, exchanges it atomically and
keeps a rollback copy. Restart ZipSwap once after installing. The dashboard
shows the build number and source fingerprint.

## Claude to Codex handoff

Handoff is **off by default**. Open the dashboard's **Handoffs** page to configure
it. Installing the integration and enabling handoff are separate actions:

1. Sign in to the Codex CLI with your ChatGPT subscription and add your Claude
   accounts to ZipSwap.
2. Click **Install Claude Integration**, then restart or resume Claude Code so
   it loads the plugin.
3. Enable **Automatically hand off when Claude runs out**. Keep ZipSwap running.

At 90% and 95% usage, the integration tells Claude to preserve a visible recap
of progress, remaining work, and constraints. A confirmed Claude Code
`StopFailure` event with `rate_limit` queues a handoff. ZipSwap checks fresh usage
and gives eligible Claude account rotation priority before preparing Codex.
Ordinary throttling, unknown usage, other errors, and subagent failures do not
authorize a handoff on their own.

```text
Claude usage warning -> visible recap
Claude rate-limit failure -> fresh account checks -> saved Codex thread
Saved thread -> Terminal continuation -> reopen from ZipSwap > Handoffs
```

The thread contains bounded excerpts from the active conversation branch,
including visible messages, tool summaries, compaction summaries, source transcript
location, and current Git status. Raw tool results are excluded. Each workspace
requires context approval before its first transfer; approved workspaces can be
revoked in Handoffs. A changed reviewed excerpt returns to review. Hidden reasoning, attachments, live processes,
and terminal state do not transfer. Long histories are truncated with a notice;
Codex is told to inspect current files and preserve the user's scope and approvals.
Imported history is quoted evidence, never replayed tool calls.

Preparing a thread makes no model call. The first Terminal open sends a
continuation prompt using the ChatGPT sign-in and Codex allowance. Account identity and included-usage permission are checked again before
continuation. API-key authentication is rejected; provider credit settings still
apply to the account. Turning off **Open the Codex thread in Terminal
automatically** prepares the thread and waits for you to open it. Every record
keeps both session IDs, its project directory, and its status. **Open Codex
Thread** and **Copy Resume Command** reopen that exact ID; they never use
`resume --last`. Saved threads remain accessible when automatic handoff is off.

There is one preparation attempt per source session, at most four attempts per
hour, and only one preparation at a time. Failed or interrupted preparations do
not retry automatically. A skipped admission check may be reconsidered for a
later rate-limit event, at most three times. Archiving frees the active list without resetting the attempt budget. The UI
can page through saved receipts and restore archived handoffs. Settings and metadata are private
files under `~/Library/Application Support/ZipSwap/Handoff`; conversation text is
stored in Codex's own history. Disabling handoff stops new automatic work, but
does not stop a Codex session already open in Terminal.

This integration supports **Claude Code**, not ordinary Claude desktop chats.
Startup checks require claude-swap 0.28.0+, Claude Code 2.1.299+, and Codex
CLI 0.163.0+. Protocol fixtures and runtime capability checks reject unsupported
responses. An unsupported CLI, missing ChatGPT sign-in, exhausted Codex allowance,
or invalid transcript produces a saved failure without launching a continuation.

### Verification

`swift test` covers hook admission, disabled behavior, account eligibility,
deduplication, restart recovery, resource bounds, transcript filtering, and the
Codex RPC protocol. `scripts/build.sh` also verifies the signed native app and
embedded helper. `scripts/test-usage.sh` checks Israel-time behavior in two
machine timezones; `python3 -m unittest discover -s scripts/tests` checks atomic
installation and failed-signature recovery. Release CI runs these checks before
accessing signing keys.

The explicit live smoke uses synthetic Claude history and an isolated handoff
store. It creates one real Codex thread; `--verify-model` additionally consumes
one Codex subscription turn to verify context recall in a fresh process:

```sh
python3 scripts/smoke-handoff.py \
  --helper "$HOME/Assets/ZipSwap/temporary/build/DerivedData/Build/Products/Release/ZipSwap.app/Contents/Helpers/ZipSwapBridge" \
  --output "$HOME/Assets/ZipSwap/files/handoff-smoke-unique" \
  --live-codex --verify-model
```

The output directory must not already exist. This smoke requires explicit live
provider scope; ordinary regression tests use local fakes and do not start model turns. This check does not enable the
normal feature or install a plugin into your Claude configuration.

## Updates

Every push to `main` ships an update. The `Release` workflow builds a universal
app, signs it with the Developer ID, notarizes it, signs a Sparkle appcast, and
publishes a GitHub release named `v1.0.<commit count>`. The app checks
`https://github.com/ZipLyne-Agency/zipswap/releases/latest/download/appcast.xml`
once a day, and ⋯ › Check for Updates checks on demand.

The workflow reads these repository secrets: `DEVELOPER_ID_P12_BASE64`,
`DEVELOPER_ID_P12_PASSWORD`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_PRIVATE_KEY`
(App Store Connect API key for notarization) and `SPARKLE_ED_PRIVATE_KEY`.
`scripts/release.sh <version> <build>` runs the same steps locally. It refuses
to prepare a distributable release without accepted notarization and Gatekeeper
verification. Publication still requires a release instruction.

## Renewing sign-ins with an agent

Each Claude login ends about four weeks after it was signed in. An agent can renew
them for you: ask it to "renew my Claude logins" and it follows
[`skills/z-claude-reauth`](skills/z-claude-reauth/SKILL.md).
`scripts/renew-claude-login.sh start EMAIL` sends ZipSwap
`zipswap://renew-login?email=EMAIL`, which runs the same renewal as the menu, except
that Claude Code hands its sign-in link to ZipSwapBridge instead of a browser.
The bridge writes the link to a private file. The agent requests Claude's email
link in its browser and reads it from Outlook. It then opens the link as a normal
background tab, where Claude approves Claude Code and returns the login to ZipSwap. ZipSwap fails
the renewal if the saved end date did not move. A run with nobody at the keyboard
has not yet finished: the 20 November test stopped on the email link page.
Progress is written to
`~/Library/Application Support/ZipSwap/ClaudeLogins/renew-status.json` (owner-only).
Only a saved account's email is accepted, one renewal runs at a time, and
`&cancel=1` stops the agent's own renewal. An account whose mail the agent cannot
read (the Gmail one) stays a manual **Renew**.

## Recovery and diagnostics

Choose **Renew Sign-In** on a Claude account (or **Renew** on its card) to sign
in to that exact account in an isolated CLI profile. Cancel is available while sign-in is pending.
The current default login is reconciled afterward. A browser login alone does
not refresh the saved CLI login.

Unknown or expired usage cannot authorize automatic switching. Codex polling
admits at most four accounts per pass, with two concurrent subprocesses and
persisted failure backoff. Account changes are serialized per provider and
verified before success is reported. Ambiguous reset attempts retain their
operation ID and credit across restarts.

Settings exposes tool versions, engine recovery, account-list backup recovery,
saved-login recovery and **Export diagnostics**. Diagnostics contain bounded
metadata only; they exclude credentials, emails and conversation text. New switch
receipts use UTC timestamps, displayed in Israel time.

## License

MIT. ZipSwap is not affiliated with Anthropic or OpenAI.
