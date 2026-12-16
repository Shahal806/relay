Relay will let people share content between phones and computers nearby or across the world. Both devices stay online during a live transfer.

The [Relay implementation roadmap](https://chatgpt.com/space/page_dae2d7040fd481918f20701ce5082c7d) covers seven stages, from the first Android-to-browser transfer through release testing and rollback.

# In scope

- Support live transfers between devices running different operating systems.

- Support the same Wi-Fi network and separate networks. For example, a phone on mobile data can send photos to a laptop on Wi-Fi in another country.

## Platforms and staged releases

- **First public release.** Ship downloadable Windows, Linux and Android apps alongside the web version. A person on Android should be able to send a photo to a Windows or Linux computer running either the app or a browser.

- **Later releases.** Add dedicated macOS, iPhone and iPad apps. People on those platforms can use the web version in the meantime.

- **Web.** Let people open a link to share without installing Relay. Include ChromeOS through the browser and offer web app installation where supported.

## Five ways to connect without an account

- **QR code.** Scan the invitation on another device.

- **Sharing code.** Enter a temporary code to join a session.

- **Sharing link.** Send a private invitation through an existing messaging app or email.

- **Nearby discovery.** Show available devices automatically where the platform supports it.

- **Trusted devices.** Remember a device after pairing so people can reconnect without another invitation.

## Smart trust

- **File approval.** Ask before receiving files from a new device. Remembering a device alone does not grant automatic acceptance.

- **Per-device permissions.** The recipient can enable automatic file acceptance for individual devices and revoke it later.

- **Clipboard access.** Manage this separately for each device. Permission to receive files never grants clipboard access.

## Incoming transfers

- **Review the offer.** When approval is required, show the sender, trust status, filenames, types, individual sizes and total size. Show available space when the device reports it.

- **Choose what to receive.** Let the recipient select individual files, accept everything or decline. Update the total as the selection changes. Transfer only the approved files.

- **Choose a destination.** Let the recipient change the save location where the platform allows it. Otherwise use the browser or system download controls.

- **Block a sender.** Let the recipient decline and block future requests from that device.

## First release toolkit

- **Files and folders.** Send individual files or entire folders while preserving their structure.

- **Photos and videos.** Send original files without recompression.

- **Manual clipboard sharing.** On every supported platform, people can paste content into Relay, send it and copy it on the receiving device.

- **Optional clipboard sync.** Start with automatic sync off. People can turn it on for selected trusted devices where both platforms allow it. Keep manual sharing available if either device blocks automatic access.

- **Links.** Send a web address for the recipient to open.

- **Quick notes.** Share text such as an address or a code snippet.

- **Voice messages.** Record and send audio.

- **Android background transfers.** Continue active sends and downloads when the user switches apps or locks the phone, where Android permits it. Show progress and pause, resume and cancel controls in a notification. If the system stops the transfer, preserve progress for recovery.

- **Advanced resume.** Save progress and partial files locally. After a network change, app closure or device restart, reconnect both devices and continue from the last verified point where local storage and permissions allow.

- **File integrity.** Ask the sender to select the original file again if needed. Verify that it matches before resuming and check the completed file. If progress is missing or the file has changed, explain why and offer a fresh transfer.

## Storage and cleanup

- **Seven-day default.** Let people change how long Relay keeps unfinished transfers. Automatically remove expired partial files and resume data. Leave completed files and originals untouched.

- **Storage controls.** Show each unfinished transfer, its space usage and expiration date. Let people resume it or delete the partial data early.

- **Proposed timing.** Count from the last successful progress. Skip active transfers and check for expired items when Relay reopens.

# Out of scope for the first release

- Live screen sharing.

# Open source and operating costs

- **Free and open source.** Release Relay under the [Mozilla Public License 2.0](https://www.mozilla.org/en-US/MPL/2.0/). Include the license and a link to the corresponding source with each release. Keep third-party notices with their dependencies.

- **Direct transfers.** Connect devices directly whenever possible. Apply no Relay usage quota to direct transfers.

- **Forwarding limit.** If a direct connection fails, use encrypted forwarding only within the free allowance. Verify that the service can prevent paid overages before enabling it. A billing alert alone is insufficient.

- **At the limit.** Preserve progress and keep direct transfers available. Explain when a transfer needs forwarding and offer to retry on a different network or after the allowance resets.

# Technical design

Use WebRTC data channels for live transfers. A small service introduces the devices. A [TURN server](https://webrtc.org/getting-started/turn-server) can forward encrypted data when direct connections fail, without storing files permanently.

## Turnix Free forwarding

Use [Turnix Free](https://turnix.io/) for the first public release. The 10 GB monthly allowance is shared across all users. Its [usage policy](https://turnix.io/docs/concepts/usage-limits) blocks new credential requests at the limit without paid overages.

Before launch, test simultaneous transfers at the limit. Check that direct transfers continue, interrupted transfers retain progress and users see a clear retry option. The provider does not specify exactly when active transfers stop.

## Flutter on desktop, mobile and web

Use one [Flutter](https://docs.flutter.dev/platform-integration) codebase for all Relay clients. Share the interface, transfer format, approval rules and resume logic. Adapt file access, discovery, clipboard permissions and controls to each platform.

**First compatibility check.** The [Flutter WebRTC plugin](https://github.com/flutter-webrtc/flutter-webrtc#features) lists data channels for every target. Send a file between a physical Android phone and a desktop browser, interrupt the connection, resume and compare the result with the original.

## Cloudflare hosting and pairing

Serve the Flutter web app and run the pairing service on [Cloudflare Workers Free](https://developers.cloudflare.com/durable-objects/platform/pricing/). Keep the Turnix key on the server. Use a short-lived Durable Object for each pairing session. Exchange only connection details and temporary credentials through this service.

**Quota handling.** If Cloudflare cannot start a new session, explain the interruption and preserve local progress. If only Turnix is exhausted, keep trying direct connections.

## Example transfer and release checks

An Android sender shares a link with a Windows browser. The recipient chooses one of two files. Both devices show the selected size. Only the chosen file crosses the data channel.

- Repeat over Wi-Fi and mobile data. Verify direct and forwarded transfers separately.

- Interrupt the transfer, reopen Relay and check that the completed file matches the original. Confirm the other file never arrives.

- Revoke a device’s automatic approval and verify the next offer requires permission. Check that clipboard sync stays off unless enabled separately.

- Check the same flows on Linux and in the installed Windows app. Confirm that cleanup removes expired partial data while preserving completed files.

# Open questions

No product decisions remain open for the first release. Device compatibility, provider limits and release readiness still require the tests in the roadmap.
