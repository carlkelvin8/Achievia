/// How long an OAuth attempt is assumed to still be in the browser. After
/// this the pending marker expires so a later email-confirmation link is not
/// mistaken for an OAuth return.
const _pendingLifetime = Duration(minutes: 15);

DateTime? _googleSignInStartedAt;

void markGoogleSignInPending() {
  _googleSignInStartedAt = DateTime.now();
}

void clearGoogleSignInPending() {
  _googleSignInStartedAt = null;
}

/// True when an auth callback likely belongs to a Google sign-in rather than
/// an email confirmation, so it must not open the "Email confirmed" screen.
bool isGoogleSignInPending() {
  final startedAt = _googleSignInStartedAt;
  if (startedAt == null) return false;
  if (DateTime.now().difference(startedAt) > _pendingLifetime) {
    _googleSignInStartedAt = null;
    return false;
  }
  return true;
}
