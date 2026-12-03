// These are public client identifiers. Never put an SMTP, service-role, or
// database credential in the mobile application.
abstract final class SupabaseConfig {
  static const url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://wrrygaghfrhqfeyqzeiz.supabase.co',
  );
  static const publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_hon4dJKkEYeadUMnQ2eBDQ_XQUmr42x',
  );

  static const enabled = url != '' && publishableKey != '';
}
