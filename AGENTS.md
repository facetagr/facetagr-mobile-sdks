# Agent and contributor notes

Keep this repository self-contained. Plans, decisions, reviews and how-to-run notes go in the repo (under `docs/`), not in chat history or private memory. Never commit secrets, license tokens or customer data.

## Index
- `README.md`: overview, the platform table, how to get the SDK binaries (`distribution/` is not in git).
- `docs/<platform>/`: integration guide and agent guide for each platform.
- `docs/SECURITY_REVIEW.md`: security review of the samples (2026-12-11), with findings and open next steps.

## Open work
- Findings 1 to 3 in `docs/SECURITY_REVIEW.md` are fixed (Keystore/Keychain storage, no backup, API URL allowlist). Findings 4 to 9 are still open.
- The registration host allowlist is `sdk.facetagr.com` and appears in four places that must stay in step: `ALLOWED_API_HOSTS` (Java/Kotlin), `RegistrationAPIPolicy.allowedHosts` (Swift), `_allowedApiHosts` (Dart, Flutter).
- Not reviewed yet: the SDK binaries and the live registration API. Testing the live API needs authorization from the system owner.
