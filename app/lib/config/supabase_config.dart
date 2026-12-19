/// Supabase configuration for Accutai Exam Portal.
///
/// Only the public Project URL and Publishable Key are used in the client app.
/// Never embed a service_role key or database password in client code.
class SupabaseConfig {
  static const String url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://jmzftlqtyxyrgfoenrgn.supabase.co',
  );

  static const String publishableKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'sb_publishable_ZBt3Xb2fMQNmgp_mNnMLIQ_Y7_TLxYJ',
  );
}
