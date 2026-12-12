// Configuração do Supabase, usada pelo site (index.html) e pelo painel (admin.html).
// Pegue os dois valores em: Supabase > Project Settings > API.
//   supabaseUrl     = "Project URL"           (ex.: https://abcdefgh.supabase.co)
//   supabaseAnonKey = chave "Publishable" (sb_publishable_...) ou a antiga "anon". NUNCA a secret / service_role
// Com os dois vazios, o site roda em modo demonstração: sem banco, pedido só pelo WhatsApp.
window.SEULUIZ = {
  supabaseUrl: "https://nwbjlwcfrqkpbdfuojlp.supabase.co",
  supabaseAnonKey: "sb_publishable_BM4xLftqXNDJpq66w8fOvA_Rb_-szA3"
};
