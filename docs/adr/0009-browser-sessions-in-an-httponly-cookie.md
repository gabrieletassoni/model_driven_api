# Browser sessions in an HttpOnly cookie set by this backend

**Status**: accepted (2027-01-01, private ticket 7261). Implemented: the sign-in with credentials, the cookie's
renewal, CSRF, CORS and the boot checks (#57). Not yet: logout and the public endpoint (#58), the Users' OAuth
callback (#59), non-User subjects (#60), Action Cable (thecore_backend_commons#49)

Frontends keep the User's JWT in `localStorage`, where any script running in the page (an XSS, a
compromised library) can read it and take it away. Frontend and backend are always deployed on the same
site (sibling subdomains, HTTPS), so the backend can set the cookie itself.

## Decision

- **Two Session modes, one per installation**: *cookie* and *legacy* (today's behaviour). On `release/3`
  legacy is the default and cookie is opt-in: an installation that sets nothing sees no change.
- **The cookie holds today's JWT**, renewed on every authenticated answer as the `Token` header is now:
  `HttpOnly`, `Secure`, `SameSite=Strict`, host-only. No session table on this line: session revocation
  comes with the next major.
- **A browser never receives the token in cookie mode.** A login request with an `Origin` header gets the
  cookie and no `Token` header. A request authenticated by the cookie never gets a `Token` header, with or
  without an `Origin`. Clients that are not browsers send no `Origin` and keep `Token` and
  `Authorization: Bearer`.
- **CSRF**: a write authenticated by the cookie needs an `Origin` listed in `CORS_ORIGINS` and the header
  `X-Thecore-CSRF: 1`; a Custom Action needs the header with any method, since a GET may write too.
  `SameSite` alone is not enough: every sibling subdomain is the same site.
- **The Users' OAuth callback** sets the cookie and sends the browser back to the frontend it started from,
  only if that origin is in `CORS_ORIGINS`. Never a token in the URL.
- **`CORS_ORIGINS` is mandatory in cookie mode**, with exact origins: missing or containing `*`, the
  backend refuses to boot. CORS answers allow credentials only in this mode.
- **Action Cable** authenticates by the same cookie and accepts only those origins and the backend's own,
  no longer any sibling subdomain. `?token=` stays in legacy mode only for browsers.
- **Logout is an endpoint**, since a script cannot delete the cookie.
- **A public endpoint declares** the session mode and the login methods the installation accepts, names
  only. Frontends follow it instead of keeping a list of their own.
- **Non-User subjects** (ADR 0007) get a cookie of their own, never the User's.

## Considered options

- **Backend-for-Frontend**: the strongest, but one more server component in every deployment.
- **Access token in memory, refresh token in a cookie**: for a frontend and a backend on different sites,
  which no installation has; a script could still read the access token.
- **`sessionStorage`, or `localStorage` with a strict CSP**: a script still reads the token.

## Consequences

- The cookie belongs to the backend's host, so every frontend of one backend shares it: signing in to one
  signs in to all, and so does signing out. They must all move to cookie mode together.
- A frontend developed on `localhost` against a remote backend needs a development proxy.
- A JWT copied before the logout stays valid until it expires (`SESSION_TIMEOUT_IN_MINUTES`).
- An XSS can no longer steal the session, but can still act in the open page.
