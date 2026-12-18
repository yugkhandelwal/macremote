# ADR 0003 — Cloudflare relay and signed device keys

**Status:** accepted for Phase 3.

**Decision.** The phone page and a small relay run on Cloudflare Workers, with one Durable Object per Mac (`services/signaling`). The owner chose this over Tailscale so the phone needs no extra app. The relay only forwards connection setup between one Mac and its phones; video and control go directly between the devices over WebRTC, using Cloudflare's free STUN server to find a path.

**Identity.** Each device has a P-256 signing key. The Mac's room ID is a hash of its public key, and the relay admits a Mac only after it signs a fresh challenge with that key. Pairing uses a one-time, five-minute secret in a QR code. The phone proves it saw the code, the owner approves, and the Mac returns a signature over the phone's key. Each session then exchanges fresh nonces. The Mac signs its offer and the phone signs its answer, and both include the WebRTC certificate fingerprints. From 0.9.4 the Mac's signature also covers the TURN servers it passes on, and the phone ignores any it can't verify. A relay that alters either one is detected, so it can delay or block a connection but cannot join it.

**The relay serves the phone page.** The same Worker that relays messages also serves the phone app, and the phone's saved copy renews itself from it. Whoever can deploy to that Cloudflare account can therefore change the code that holds the phone's key, and through it connect as that phone. The relay's messages can't be trusted to join a session, but its page has to be. Protect the Cloudflare account accordingly.

**Storage.** The phone's private key is non-extractable in IndexedDB. The Mac's key and paired-phone list are files under `~/Library/Application Support/MacRemote` with owner-only permissions, not the Keychain. The app is ad hoc signed, so a Keychain item would be bound to a code signature that changes with every build. Since 12 December 2026 the app is signed with a self-signed local certificate (`tools/make-signing-cert.sh`), whose identity is stable across builds, so macOS keeps its permissions. The key could now move to the Keychain; that is left for Phase 5 hardening.

**Costs and limits.** The relay fits the Workers free plan: Durable Objects with WebSocket hibernation, and a 100,000 requests/day limit that fails closed rather than billing. Networks that block direct paths would need TURN; Cloudflare's TURN service includes 1,000 GB a month free but needs credentials only paired phones should get. TURN is deferred until a real network needs it.

Sources checked on 12 December 2026: [Durable Objects pricing](https://developers.cloudflare.com/durable-objects/platform/pricing), [Durable Objects free tier](https://developers.cloudflare.com/changelog/2025-04-07-durable-objects-free-tier), [Realtime TURN pricing](https://developers.cloudflare.com/realtime/pricing/), [Tailscale plans](https://tailscale.com/pricing/).
