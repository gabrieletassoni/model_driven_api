# Registered devices sign in with a key that never leaves them

**Status**: accepted, not implemented yet (2027-01-01, private ticket 7260)

Shared terminals (RFID readers, kiosks) must start working with no one typing credentials. Today they use a
machine token written in the frontend's public `config.json`: static, without expiry, readable by anyone who
reaches the page. They become Registered devices instead, each approved and revoked on its own.

## Decision

- **The key**: the terminal generates an ECDSA P-256 key pair with WebCrypto, the private key not
  extractable. The backend stores only the public key, so a stolen database opens no session.
- **Registration**: an admin creates the device in RailsAdmin and gets a Device registration code, one-time
  and valid 15 minutes, also as a QR code. The terminal sends it with its public key. The endpoint is
  rate-limited. No admin password is ever typed on the terminal.
- **Signing in**: the backend issues a challenge, valid 60 seconds, once, and for this backend only. The
  terminal signs it to open a session and again when the session expires. Requests are not signed one by one.
- **What is signed**: the backend's origin, the device and the challenge together, so a signature made for
  one backend is useless on another.
- **Cookie mode only** (ADR 0009): in legacy mode the session would be readable by a script again.
- **Identity**: a device has a name, its last use and a revocation, and acts as a technical User that is
  never an admin. Several devices may share one. Revocation applies from the next request and closes the
  device's Action Cable connections.
- **An operator on a registered terminal** signs in with their own credentials and the terminal signs the
  challenge too: the session has the operator's permissions and carries the device, so what is open to
  devices stays open. Revoking the device ends that session. After the operator's logout the terminal signs
  in again as the device.
- **A lost key** (browser or app data cleared) is replaced with a new code on the same device, which keeps its
  name, User and history. There is never a fallback to a token.
- **Expiry**: a device unused for 90 days, configurable per installation, must be registered again.

## Considered options

- **A long-lived `HttpOnly` device cookie**: less code, but whoever reads the terminal's disk can copy it.
- **Signing every request (full DPoP)**: a stolen session would be useless, but every call would be signed and
  verified, and Action Cable and downloads would need a flow of their own.
- **mTLS**: stronger, but needs a CA and managed devices. Documented as an option on the reverse proxy.
- **OAuth Device Authorization Grant (RFC 8628)**: ends in a refresh token the terminal must keep.
- **Devices waiting in a list for an admin's approval**: an open endpoint anyone could flood.

## Consequences

- Machine tokens stay for server integrations and are no longer meant for browsers.
- Terminals need HTTPS: WebCrypto is not available otherwise.
