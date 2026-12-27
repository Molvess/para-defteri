import 'package:flutter_test/flutter_test.dart';
import 'package:para_defteri_flutter/auth_feedback.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('expired refresh token is actionable without raw server details', () {
    expect(
      friendlyAuthError(const AuthException('Refresh token not found')),
      contains('Tekrar giriş'),
    );
  });
  test('empty login and registration are validated before network request', () {
    expect(
      validateCredentials('', '', registering: false),
      'E-posta adresinizi girin.',
    );
    expect(
      validateCredentials('', '', registering: true),
      'E-posta adresinizi girin.',
    );
    expect(
      validateCredentials('test@example.com', '', registering: true),
      'Şifrenizi girin.',
    );
    expect(
      validateCredentials('test@example.com', '1234567', registering: true),
      'Şifreniz en az 8 karakter olmalı.',
    );
  });

  test('Supabase authentication messages are localized', () {
    expect(
      friendlyAuthError(const AuthException('missing email or phone')),
      'E-posta adresinizi girin.',
    );
    expect(
      friendlyAuthError(const AuthException('Anonymous sign-ins are disabled')),
      'Kayıt için e-posta adresinizi ve şifrenizi girin.',
    );
    expect(
      friendlyAuthError(
        const AuthException(
          'Invalid login credentials',
          code: 'invalid_credentials',
        ),
      ),
      'E-posta adresi veya şifre hatalı.',
    );
  });
}
