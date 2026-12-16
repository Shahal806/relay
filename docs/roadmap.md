Read the [Relay brief](https://chatgpt.com/space/page_64c1978e7c0881918e0f0417aed38685) alongside this roadmap. The milestones below are proposed engineering decisions for review. No build or release has started.

**Goal.** An Android user can send original photos and a folder to a Windows or Linux user who opens a link, chooses the files to keep and resumes after losing the connection.

**Architecture.** One Flutter client serves installed apps and browsers. Cloudflare pairs devices. WebRTC carries the data directly or through Turnix Free. Each endpoint owns its trust decisions, selected files and recovery data.

**Technology.** Dart and Flutter, flutter_webrtc, a TypeScript Worker with Durable Objects, GitHub Actions and GitHub Releases.

# Delivery sequence

| Stage | Depends on | Evidence needed to move on |
| --- | --- | --- |
| 1. Compatibility | Test devices and free services | An Android phone and browser exchange identical bytes over both routes. |
| 2. Pairing and privacy | 1 | Two devices verify each other. A third cannot join. |
| 3. Approval and files | 2 | Only approved files arrive and existing files stay safe. |
| 4. Recovery | 3 | Resume survives network loss and reopening where storage allows. |
| 5. Device features | 2 and 3 | All five connection methods, trust controls and sharing tools work. |
| 6. Release candidate | 4 and 5 | Tested builds pass the platform matrix and quota tests. |
| 7. Public launch | 6 | Downloads and web app work from a clean device. |

# Global constraints

- Ship Windows, Linux, Android and web together. Keep macOS, iPhone and iPad apps for the next stage. Exclude screen sharing.

- Keep use account-free. Both peers must be present to transfer. Never upload file contents to the pairing service.

- No paid overages. Separate pairing quotas from the shared 10 GB monthly forwarding allowance. Never meter direct file bytes against that allowance.

- Publish Relay under MPL 2.0. Keep the Orbit repository and its releases separate.

# Review focus

- A copied invitation or a familiar device name must never grant automatic approval. Test in stage 2.

- A declined file must send no file bytes. Test in stage 3.

- Two filenames that map to the same destination must never silently overwrite each other. Test in stage 3.

- A changed source or missing partial file must never produce a false success. Test in stage 4.

- Shared quota exhaustion must preserve recoverable progress. Test in stage 6.

# How to use this plan

After approval, use the Superpowers executing-plans workflow. For each task, write its named test first, run it and confirm that it fails for the expected reason. Implement the smallest passing change, rerun the test and commit only its files. Keep integration evidence with the commit and record any unsupported capability.

Proposed paths are relative to a new Relay repository. Run Dart tests from the root with `flutter test test/<name>_test.dart`. Run Worker tests from `worker/` with `npm test -- --run test/<name>.test.ts`. Each named case must pass without skips on its target. Tests requiring two devices also need a recorded run on actual devices.

### Task 1: Prove the transfer path

- [ ] **Pin the toolchain.** Create `pubspec.yaml`, the Flutter platform projects, `worker/package.json` and lockfiles. Record the tested Flutter, Dart, Node and plugin versions in `docs/build.md`. Run `flutter doctor -v` on each build host and a clean dependency install. Require a working toolchain for that host’s targets.

- [ ] **Define the shared protocol.** In `lib/transfer/protocol.dart` and `docs/protocol.md`, specify version, transfer ID, item ID, relative path, size, media type and SHA-256 digest. Use a versioned control envelope and binary chunks with item ID and offset. In `test/protocol_test.dart`, round-trip an empty file and a Unicode filename. Reject an unknown version before opening a destination.

- [ ] **Prove interoperability.** In `lib/transport/channel.dart`, expose `connect(Session session, RoutePolicy policy) → Future<PeerChannel>`. Start with an ordered reliable channel, bounded buffering and 16 KiB payloads, lowering the size if peer limits require it. Use temporary test signaling on controlled devices. In `integration_test/route_test.dart`, send a 32 MiB fixture both ways between Android and a browser. Compare byte counts and SHA-256 digests.

- [ ] **Prove both routes.** Repeat on the same network and with a forced TURN route using short-lived credentials. Verify the selected route in connection statistics. Break the connection halfway and reconnect. Record memory use and successful retransmission before building the full interface. Keep credentials out of fixtures and logs.

**Stop condition.** If the plugin cannot deliver intact bytes on both routes, isolate the failure in the transport adapter. Resolve it or return for a design decision before building dependent features.

### Task 2: Pair two verified devices

- [ ] **Create the session service.** In `worker/src/index.ts`, `worker/src/room.ts` and `worker/wrangler.jsonc`, define `POST /sessions` and a WebSocket room for two peers. Start with single-use invitations that expire after five minutes. Limit attempts and concurrent rooms. Exchange only connection data. In `worker/test/room.test.ts`, reject expired codes, replay, a third peer and repeated guesses. Expire abandoned rooms.

- [ ] **Protect forwarding credentials.** In `worker/src/turn.ts`, issue temporary credentials only for admitted sessions that need fallback. Keep the provider key in a Worker secret. In `worker/test/turn.test.ts`, simulate a provider rejection and a timeout. Both must leave direct pairing usable. Never expose the master key in the client bundle or logs.

- [ ] **Verify identity.** In `lib/pairing/identity.dart` and `lib/pairing/invite.dart`, bind a device key to the negotiated session through a reviewed authentication protocol. Use QR or link secrets and an independently compared short phrase for manual or nearby pairing. Store private keys in platform-protected storage where available. Test mismatched fingerprints, replay and a changed key in `test/identity_test.dart`. Require fresh approval on mismatch.

- [ ] **Build the first interaction.** In `lib/main.dart` and `lib/pairing/connect_view.dart`, offer Send and Receive, scan, type a code or open an invitation. Give clear waiting, connected, denied and expired states. In `test/connect_view_test.dart`, deny camera access and complete pairing by code. Verify keyboard navigation and screen-reader labels.

### Task 3: Deliver only selected files

- [ ] **Enforce the recipient’s choice.** In `lib/transfer/offer.dart`, define `approve(Offer offer, Set<String> itemIds) → Approval`. Show device status, paths, types, sizes, selected total and free space when known in `lib/transfer/review_view.dart`. In `test/offer_test.dart`, select a 2 MiB file from a 10 MiB offer. Assert a 2 MiB selection and no chunks for the other 8 MiB. Decline and block must send zero payload bytes.

- [ ] **Save safely.** Define `openDestination(Item item) → Future<ChunkSink>` in `lib/storage/destination.dart`. Use native pickers and browser save controls. Offer a folder-preserving archive when the browser cannot write directories. In `test/destination_test.dart`, cover directory traversal, reserved names, duplicate names, low space and cancelled pickers. Keep writes inside the chosen folder and ask before replacing existing files.

- [ ] **Stream and verify.** In `lib/transfer/engine.dart`, expose `send(Approval approval, PeerChannel peer) → Stream<Progress>`. Read bounded chunks, throttle to receiver capacity and acknowledge durable writes. Finalize only after the receiver verifies the digest. In `test/engine_test.dart`, exercise zero bytes, a final short chunk, corruption and cancellation. Confirm photos and videos remain byte-identical.

### Task 4: Recover without losing data

- [ ] **Checkpoint progress.** In `lib/storage/checkpoint.dart`, persist transfer ID, verified peer key, selected items, digests, durable offsets and last progress time. Use app-private storage on installed clients and browser-managed persistent storage where available. In `test/checkpoint_test.dart`, simulate an interrupted write. Restart only at the last confirmed boundary.

- [ ] **Reconnect both ends.** In `lib/transfer/resume.dart`, define `resume(Checkpoint saved, PeerChannel peer) → Stream<Progress>`. Revalidate trust, source, partial data and destination permissions. Request file reselection if needed. In `integration_test/resume_test.dart`, interrupt at 78%, switch networks, close and reopen, then reboot the receiver in a separate run. Verify the final digest and count retransmitted bytes. Offer an explicit restart if the source changed or storage vanished.

- [ ] **Apply cleanup.** In `lib/storage/retention.dart` and `lib/settings/storage_view.dart`, show partial size, expiry, Resume and Delete. In `test/retention_test.dart`, advance a fake clock from just before seven days to the deadline. Remove only expired inactive partial data. Verify a custom period, delayed startup cleanup and protection of originals and completed files.

## Android background transfers

- [ ] **Keep active transfers running.** For a transfer the user started or accepted, use an eligible [Android transfer job](https://developer.android.com/develop/background-work/background-tasks/uidt) or a supported foreground service. In `android/app/src/main/kotlin/relay/TransferService.kt`, keep the transfer independent of the visible screen. Show a progress notification with Pause, Resume and Cancel. Stop the service when the transfer ends.

- [ ] **Verify on a physical phone.** In `integration_test/background_transfer_test.dart`, send and receive a large file, switch apps and lock the phone. Confirm progress continues where permitted. Pause from the notification, verify that progress stops, then resume and compare the final hash. In a separate run, cancel and verify both peers stop. Simulate an OS interruption and recover from the last durable checkpoint without reporting false success.

This commitment covers active Android transfers. Keep new invitations and clipboard actions in the foreground on Android. Browsers may suspend a hidden tab. Check recovery after returning to it.

### Task 5: Complete the sharing tools

- [ ] **Nearby and trusted devices.** Implement `lib/pairing/discovery.dart` and `lib/pairing/trust_store.dart`. Use opt-in local discovery on supported installed clients. Offer QR, link and code where discovery is unavailable. Reconnect by verified key through a temporary rendezvous, never by display name. In `test/trust_store_test.dart`, verify per-device auto-accept, revoke, forget, block and local identity loss. A remembered device starts with automatic acceptance off.

- [ ] **Clipboard and text.** In `lib/share/clipboard.dart` and `lib/share/text_view.dart`, share notes, explicit links and pasted text. Require a user action to open links. Keep automatic clipboard sync off by default and restrict it to authorized pairs with platform support. In `test/clipboard_test.dart`, deny access, fall back to manual copying, suppress echo loops and stop immediately on revocation.

- [ ] **Voice messages.** In `lib/share/voice.dart`, request microphone access on Record. Let the user review, cancel or send through the approved transfer flow. In `integration_test/voice_test.dart`, verify recording and playback across Android and browser, denial with a usable text alternative, and removal of cancelled recordings.

- [ ] **Responsive interface.** In `lib/ui/relay_shell.dart`, show connection, transfer queue, devices and settings on narrow and wide screens. Support touch, keyboard, large text, screen readers and reduced motion. In `test/shell_test.dart`, check 360-pixel and desktop layouts at double text size. Keep approval, progress, cancel and retry reachable.

### Task 6: Qualify the release candidate

## Required device checks

| Pair | Required exercise | Pass condition |
| --- | --- | --- |
| Android ↔ Windows | QR, files, photos, interruption | Only selected originals arrive. Resume passes the digest check. |
| Android ↔ Linux | Nearby, code, folders and voice | Folder paths survive. Voice plays. Code works if discovery is unavailable. |
| Windows ↔ Linux | Trusted reconnect and clipboard | Revocation stops automation. Manual sharing remains available. |
| Each installed app ↔ web | Link, selection and recovery | The recipient can complete a transfer without installing. |
| Browser ↔ browser | Desktop and mobile browsers, including ChromeOS and Safari | Manual sharing works. Unsupported save or resume features explain the fallback. |

- [ ] **Exercise both directions.** Record OS, browser version, build ID, route, expected and actual hashes, peak memory and result in `docs/verification.md`. Include a large file exceeding the available transfer buffer on direct connections. Run a small forced-forwarding case and switch networks during an active transfer. Treat untested combinations as unverified.

- [ ] **Test limits without exhausting public quotas.** In `worker/test/limits.test.ts`, simulate simultaneous admissions at the last available allowance, rejected credentials, an unavailable room and an ongoing session. Confirm no paid plan switch, no file data in Worker logs, no false success and recovery after retry. Verify account settings and provider behavior on a controlled test before enabling forwarding.

- [ ] **Review privacy and permissions.** Inspect production bundles and logs for secrets, invitation tokens, filenames, clipboard contents and voice data. Check that previously blocked keys cannot reconnect and that the app never opens received files automatically. Recheck permission denial and browser storage eviction.

- [ ] **Automate builds.** In `.github/workflows/verify.yml`, run `flutter analyze`, `flutter test`, Worker tests and native builds on matching runners. Run `flutter build windows --release`, `flutter build linux --release`, `flutter build apk --release` and `flutter build web --release`. Require successful jobs, locked dependencies and a clean install smoke test for every artifact.

### Task 7: Publish and verify

- [ ] **Prepare distribution.** Use a separate Relay repository. Include `LICENSE`, `README.md`, `SECURITY.md`, `PRIVACY.md`, third-party notices, build instructions and source links. Proposed artifacts are a Windows installer and portable ZIP, Linux AppImage and Debian package, signed Android APK and Flutter web bundle. Verify publisher identity, signing materials, repository name and available free accounts before release.

- [ ] **Stage privately.** Configure `.github/workflows/release.yml` to build once from a reviewed tag. Generate SHA-256 checksums, stage a draft GitHub release and deploy the matching web and Worker builds to a test environment. Test fresh installs, upgrades, uninstall behavior, invitation deep links and compatibility with a cached previous web client.

- [ ] **Launch after authorization.** Publish the verified artifacts and Cloudflare version together. From a clean device, compare download hashes, install each package and finish a browser-to-app transfer. Publish release notes with known browser limits, shared forwarding limits and recovery instructions.

- [ ] **Recover from a bad release.** Rehearse reverting the Worker and web bundle together and marking a broken download as withdrawn. Preserve completed files and compatible checkpoints. Stop rollout for corruption, unauthorized acceptance, secret exposure, unexpected billing or a broken launch platform. Verify a clean transfer after rollback.

# Later releases

After the first public release passes, add macOS, iPhone and iPad builds using the same protocol. Verify Apple signing and distribution access, local network permissions, file pickers and suspension recovery. Repeat the device matrix against the first-release apps before distributing each Apple build.
