# Security reporting

Do not open a public issue containing a vulnerability, secret, paired-device identity, or screen recording. Contact the repository owner privately through GitHub.

## What protects a Mac

- Phones connect only after pairing with a one-time code and the owner's approval on the Mac, as **view only** or with **control**.
- Every session is signed end to end: the Mac's offer (with any TURN servers) and the phone's answer, bound to fresh nonces and to the WebRTC certificate fingerprints. The relay passes on connection setup only and can't join a session.
- Files are reachable only inside folders the owner shares. Sessions end after 30 minutes without use, and the Mac keeps an activity log.

The details, and what is accepted rather than prevented, are in [docs/threat-model.md](docs/threat-model.md).

## If you run your own relay

The relay also serves the phone app, and phones update their saved copy from it. Anyone who can deploy to its Cloudflare account can change that code and so act as any phone that uses it. Turn on two-factor sign-in for the account, deploy with an API token limited to this Worker, and never commit that token or the TURN keys.
