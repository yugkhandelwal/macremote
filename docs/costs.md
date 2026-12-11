# Cost assumptions

Goal: ₹0 for personal development and operation.

| Item | Phase 0 choice | Review point |
| --- | --- | --- |
| Xcode/Swift | Installed locally | Paid Apple Developer membership only if a future distribution method needs it. |
| GitHub | Private repository | Check account plan and available security/branch features. |
| GitHub Actions | Linux tests on push/PR; macOS build manual only | Monitor included usage and disable overage to preserve ₹0. |
| PWA/signaling hosting | None; loopback only | Select provider in Phase 3 after current free-tier check. |
| STUN/TURN | None | Test direct path first; relay bandwidth can have a cost. |
| Domain | None | Optional later. |

No hosting, relay, or paid CI service is needed for Phase 0. GitHub Actions usage may be billed beyond account allowances, so review billing settings before enabling frequent macOS jobs.
