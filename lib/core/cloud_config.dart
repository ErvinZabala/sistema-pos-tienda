/// Proyecto de Supabase donde se guardan las cuentas y los datos.
///
/// Los dos valores se pueden publicar: la clave "publishable" solo deja pasar
/// lo que permiten las reglas de supabase/*.sql. La clave "secret" NUNCA va
/// aquí. Vacíos: la app funciona sin cuentas, solo en este celular.
const kSupabaseUrl = '';
const kSupabaseKey = '';

const kCloudEnabled = kSupabaseUrl != '' && kSupabaseKey != '';
