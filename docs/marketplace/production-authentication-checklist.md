# Production authentication configuration and acceptance checklist
1 December 2026 — private preview only. No public registration or customer email is authorised. This document does not configure Supabase Auth; provider settings must be applied and tested in the correct project before external users are admitted.

## Current verified implementation
- Two explicitly admitted test accounts; email verification and policy gates at database authorization.
- Admin TOTP enrolled, provider has a live AAL2 session, but mandatory MFA is not yet enabled.
- Admin permission now checks session_id against auth.sessions for the same user, not_after where present, and when enforced, both JWT and session AAL2 plus a verified factor. Existing valid AAL2 session passed; non-MFA token, missing session, wrong account and expired session denied in rollback tests. Does not replace provider JWT validation, timeout settings or recovery.
- Browser adapter enforces 12–128-character new passwords and can pass captchaToken when configured. The current preview deliberately has captchaRequired=false. Provider-side password minimum, CAPTCHA and registration settings remain unverified; direct auth API does not rely on browser checks.

## Provider settings (manual dashboard)
Project: isolated marketplace hsitmryzukpldqenfhcu (check exact project ID before changing). Do NOT change the existing Automation Outlet production project.
1. Authentication > Sign In / Providers: email only for initial beta; confirm email verification; disable anonymous sign-ins and unused methods. Disable self-service sign-ups for invitation-only beta; confirm provider admin invitation flow before enabling any real invitations. Database admission remains separate.
2. Authentication > password/security settings: minimum 12 characters, secure password change/reauthentication, secure email change; require strong unique passwords, no reuse. Leaked-password protection on eligible plan. Do not change password settings or passwords for existing users without testing recovery.
3. Authentication > Bot and Abuse Protection: choose Cloudflare Turnstile or hCaptcha. Create a widget for exact approved hostnames; use a public site key in frontend and enter secret only in provider dashboard. Wire challenge token into every sign-in, signup and password reset form; use explicit render, reset after use, expiry handling, clear error messages and restrictive CSP. Keep CAPTCHA disabled in the test project until every entry point is ready, then enable provider-side enforcement and test direct requests without/with expired/reused token. Frontend-only CAPTCHA is not sufficient.
4. Authentication > URL Configuration: fixed production origin and exact callback paths; no wildcard production redirects; password reset must start and finish on same origin for PKCE verifier. Existing isolated callback URLs are test-only. Never set a test URL as the live site's production auth redirect. 
5. Authentication > SMTP: use separate authentication sending credentials, verified sender, working reply/contact mailbox, disable link tracking for auth links. Configure DNS only after approval. Test confirmation, recovery, expiry, replay and secure email changes with test recipients before real emails.
6. Authentication > rate limits: review current provider limits for sign-ins, OTP, reset, email and token refresh. Document limits appropriate to pilot, avoid account enumeration and arbitrary lockouts. Monitor denied attempts; test direct API and concurrent requests. 
7. Session settings: set appropriate access-token expiry, admin inactivity/absolute lifetime and session controls supported by chosen plan. Check actual provider configuration; a live row does not independently prove all time-box/inactivity rules. Test global/local sign-out, password change, token expiry, revoked sessions and suspended accounts. Admin dashboard access requires live session regardless of MFA mode. 
8. MFA: sign out/in to security console and verify authenticator again. Confirm secure recovery plan for sole admin (provider dashboard protected by its own MFA, identity-controlled support/restore procedure; never expose secret or bypass). Then explicitly enable marketplace enforcement through the console. Confirm ordinary password-only session cannot access admin APIs, while MFA session can; preserve ability to challenge.
9. Infrastructure accounts: confirm MFA for Supabase, Vercel, GitHub, Resend and business email; restrict permissions and audit keys, no shared accounts or service-role keys in browser.
10. Before real-data beta: isolate production project, approve legal terms and membership scope, configure production CAPTCHA/SMTP/URL and rate limits, record configuration screenshots without secrets, test on multiple accounts and devices and obtain independent security sign-off.

## Test matrix
| Scenario | Required evidence |
|---|---|
| Correct account / wrong password / unverified email / unknown account | Generic errors, no enumeration, no unintended marketplace access |
| Uninvited but verified account | No marketplace data or messaging |
| Direct authentication requests | Provider rejects missing, expired and reused CAPTCHA; weak new password rejected |
| Password reset | Valid link and same-origin PKCE flow; expired/replayed link rejected, new password works |
| Email change | Both-address confirmation if configured, seller re-verification procedure, old sessions reviewed |
| Administrator MFA | Real device verified, password-only admin denied after enforcement, recovery drill completed |
| Revoked and expired admin sessions | Database denies sensitive RPCs; verified by rollback fixture; real logout replay test still needed |
| Session and role boundaries | Valid user cannot impersonate admin, private files/messages remain isolated |
| Auth mail | Allowed test recipients only; no tracking rewrites; bounce and failure reviewed |

## References
https://supabase.com/docs/guides/auth/auth-captcha
https://supabase.com/docs/guides/auth/password-security
https://supabase.com/docs/guides/auth/sessions
https://supabase.com/docs/guides/deployment/going-into-prod

G03 remains open. No passwords, TOTP seeds, tokens or private credentials may be added to this file.
