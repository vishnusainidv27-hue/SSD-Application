import 'package:firebase_auth/firebase_auth.dart';

/// Admin-facing text for a failed "create login". Firebase on Android often
/// reports real problems as code `unknown`, with the reason only in the
/// message (e.g. "[ TOO_MANY_ATTEMPTS_TRY_LATER ]"), so known reasons are
/// matched in either, and anything else shows Firebase's own message instead
/// of a bare "(unknown)".
String createLoginErrorMessage(FirebaseAuthException e, {int minPassword = 6}) {
  final code = e.code;
  final raw = (e.message ?? '').trim();
  final msg = raw.toUpperCase();
  bool has(String s) => msg.contains(s);

  if (code == 'email-already-in-use' || has('EMAIL_EXISTS') ||
      has('ALREADY IN USE')) {
    return 'A login for this mobile number already exists.';
  }
  if (code == 'weak-password' || has('WEAK_PASSWORD') ||
      has('PASSWORD_DOES_NOT_MEET')) {
    return 'Password is too weak. Use at least $minPassword characters.';
  }
  if (code == 'too-many-requests' || has('TOO_MANY_ATTEMPTS') ||
      has('UNUSUAL ACTIVITY') || has('BLOCKED ALL REQUESTS')) {
    return 'Firebase has paused new logins from this phone/network for a '
        'while after many attempts. Wait 30–60 minutes (or switch between '
        'Wi-Fi and mobile data) and try again.';
  }
  if (code == 'network-request-failed' || has('NETWORK')) {
    return 'No internet connection. Please try again.';
  }
  if (code == 'operation-not-allowed' || has('OPERATION_NOT_ALLOWED')) {
    return 'Email/password sign-in is not enabled in Firebase Auth.';
  }
  return raw.isEmpty
      ? 'Could not create the login ($code).'
      : 'Could not create the login ($code): $raw';
}
