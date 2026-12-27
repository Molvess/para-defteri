import 'package:supabase_flutter/supabase_flutter.dart';

String? validateEmail(String value) {
  final email = value.trim();
  if (email.isEmpty) return 'E-posta adresinizi girin.';
  if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
    return 'Geçerli bir e-posta adresi girin.';
  }
  return null;
}

String? validateCredentials(
  String email,
  String password, {
  required bool registering,
}) {
  final emailError = validateEmail(email);
  if (emailError != null) return emailError;
  if (password.isEmpty) return 'Şifrenizi girin.';
  if (registering && password.length < 8) {
    return 'Şifreniz en az 8 karakter olmalı.';
  }
  return null;
}

String friendlyAuthError(AuthException error) {
  final code = error.code?.toLowerCase();
  final detail = error.message.toLowerCase();
  if (code == 'refresh_token_not_found' ||
      code == 'refresh_token_already_used' ||
      detail.contains('refresh token not found')) {
    return 'Oturum sona erdi. Yerel kayıtlarınız korundu. Tekrar giriş yapın.';
  }
  if (code == 'anonymous_provider_disabled' ||
      detail.contains('anonymous sign-ins are disabled')) {
    return 'Kayıt için e-posta adresinizi ve şifrenizi girin.';
  }
  if (detail.contains('missing email or phone')) {
    return 'E-posta adresinizi girin.';
  }
  if (code == 'invalid_credentials' ||
      detail.contains('invalid login credentials')) {
    return 'E-posta adresi veya şifre hatalı.';
  }
  if (code == 'email_not_confirmed') {
    return 'Giriş için e-posta doğrulama bağlantısını açın.';
  }
  if (code == 'email_exists' || code == 'user_already_exists') {
    return 'Bu e-posta adresiyle zaten bir hesap var. Giriş yapmayı deneyin.';
  }
  if (code == 'weak_password') {
    return 'Daha güçlü bir şifre seçin; en az 8 karakter kullanın.';
  }
  if (code == 'over_email_send_rate_limit' ||
      code == 'over_request_rate_limit') {
    return 'Çok fazla deneme yapıldı. Bir süre sonra tekrar deneyin.';
  }
  if (code == 'signup_disabled' || code == 'email_provider_disabled') {
    return 'E-posta ile kayıt şu anda kullanılamıyor.';
  }
  if (code == 'validation_failed' || detail.contains('invalid email')) {
    return 'E-posta adresinizi ve şifrenizi kontrol edin.';
  }
  if (error is AuthRetryableFetchException ||
      detail.contains('network') ||
      detail.contains('socket')) {
    return 'Bağlantı kurulamadı. İnternetinizi kontrol edip tekrar deneyin.';
  }
  return 'İşlem tamamlanamadı. Bilgilerinizi kontrol edip tekrar deneyin.';
}

Future<void> signOutOfLedger(SupabaseClient client) async {
  try {
    await client.auth.signOut(scope: SignOutScope.local);
  } on AuthException {
    if (client.auth.currentSession != null) rethrow;
  }
}
