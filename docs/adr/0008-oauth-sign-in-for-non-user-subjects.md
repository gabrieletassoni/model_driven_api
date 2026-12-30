# OAuth sign-in for non-User subjects

A subject (ADR 0007) could open a session only through its host's own login action, e.g. an email OTP.
Some must sign in with their company account (Microsoft Entra ID, Google) instead (model_driven_api#47).
The existing OAuth sign-in does not fit: it finds or creates a `User`, answers a User's JWT, and leaves
the browser on a JSON page of the backend, where an app on another origin never sees the token.

## Decision

- **A second OmniAuth stack**, `Api::SubjectOauth`, under `/auth/subject`: the providers and credentials of
  the Users' sign-in (`ThecoreAuthCommons.oauth_providers`), a redirect URI of its own
  (`/auth/subject/:provider/callback`), no `users` row. The Users' sign-in is untouched.
- **The host says who it is**: `Api::SubjectSession.oauth_resolver = ->(email:) { ... }` answers
  `[:ok, subject]` or `[reason]`, the refusal the app reads. The email comes only from
  `request.env['omniauth.auth']`, never from a parameter.
- **By verified email alone, at each sign-in**: nothing of the provider is stored on the subject. So Entra ID
  is off on a shared tenant (`common`, `organizations`, `consumers`, also by its id), where the email claim
  is whatever a foreign tenant wrote; and an empty claim is refused (`account_not_enabled`, one line in the
  log) without trying the UPN, which is not an email.
- **The browser always goes back to the app**, on `SUBJECT_OAUTH_RETURN_URL` and nowhere else: no parameter
  can change it (no open redirect). `error=` goes at the very end of the URL, after the `#` of an app with
  hash routing. Besides the host's reasons: `cancelled` (the provider's `access_denied`) and
  `provider_error` for everything else, a lost OmniAuth state or an exception included.
- **Never a token in a URL**: an accepted subject will get a one-time login code to exchange for the session
  token. Until that is there (next step of #47) an accepted sign-in ends in `provider_error`.
- **Off by default**: without a valid return URL there is no route and no middleware.

## Considered options

- **The Users' callback with a flag telling subjects apart**: rejected. The flag would travel through the
  browser, and a mistake turns a subject into a User; two paths fail closed.
- **Storing the provider's id on the subject**, as for Users: rejected for now. It needs columns on a host's
  table and a rule for an email that changes at its source; with a single tenant the email is enough.

## Consequences

- OmniAuth has a single failure handler and Devise's raises on foreign paths, so ours wraps it after every
  initializer (`Api::SubjectOauth.handle_failures!`): it takes the failures of its own stack only.
- The redirect URI must be registered at the provider next to the Users' one.
