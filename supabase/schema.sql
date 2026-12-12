-- =====================================================================
-- Barbearia Seu Luiz — banco de dados do agendamento (Supabase / Postgres)
-- Cole tudo no SQL Editor do Supabase e clique em Run. Pode rodar de novo
-- sem perder dados: só cria o que ainda não existe e recria as funções.
-- =====================================================================

create extension if not exists btree_gist;

-- ---------- tabelas ----------
create table if not exists public.config (
  id                        int primary key default 1 check (id = 1),
  fuso                      text not null default 'America/Recife',
  passo_min                 int  not null default 30  check (passo_min between 5 and 120),
  dias_a_frente             int  not null default 14  check (dias_a_frente between 1 and 90),
  antecedencia_min          int  not null default 30  check (antecedencia_min between 0 and 1440),
  max_pedidos_por_telefone  int  not null default 3   check (max_pedidos_por_telefone between 1 and 20),
  whatsapp_barbearia        text not null default '5581995425522'
);
insert into public.config (id) values (1) on conflict do nothing;

create table if not exists public.profissionais (
  id     bigint generated always as identity primary key,
  nome   text not null check (length(nome) between 1 and 60),
  ativo  boolean not null default true,
  ordem  int not null default 0
);

create table if not exists public.servicos (
  id           text primary key check (id ~ '^[a-z0-9_-]{1,40}$'),
  nome         text not null check (length(nome) between 1 and 60),
  preco        numeric(8,2) not null check (preco >= 0),
  duracao_min  int not null check (duracao_min between 5 and 480),
  ativo        boolean not null default true,
  ordem        int not null default 0
);

-- 0 = domingo ... 6 = sábado. Sem linha, ou abre nulo = fechado.
create table if not exists public.expediente (
  dia_semana  int primary key check (dia_semana between 0 and 6),
  abre        time,
  fecha       time,
  pausa_ini   time,
  pausa_fim   time,
  check ((abre is null) = (fecha is null)),
  check (abre is null or abre < fecha),
  check ((pausa_ini is null) = (pausa_fim is null)),
  check (pausa_ini is null or (pausa_ini < pausa_fim and pausa_ini >= abre and pausa_fim <= fecha))
);

-- folgas, feriados, compromissos. profissional_id nulo = barbearia inteira.
create table if not exists public.bloqueios (
  id               bigint generated always as identity primary key,
  profissional_id  bigint references public.profissionais(id) on delete cascade,
  inicio           timestamptz not null,
  fim              timestamptz not null,
  motivo           text check (length(motivo) <= 120),
  check (fim > inicio)
);

create table if not exists public.clientes (
  id                bigint generated always as identity primary key,
  telefone          text not null unique check (telefone ~ '^[0-9]{10,13}$'),
  nome              text not null check (length(nome) between 2 and 80),
  observacao        text check (length(observacao) <= 500),
  consentimento_obs boolean not null default false,  -- autorizou guardar a observação (LGPD)
  criado_em         timestamptz not null default now()
);

create table if not exists public.agendamentos (
  id                   bigint generated always as identity primary key,
  cliente_id           bigint references public.clientes(id) on delete set null,
  nome_cliente         text not null,
  telefone_cliente     text not null,
  profissional_id      bigint not null references public.profissionais(id),
  inicio               timestamptz not null,
  fim                  timestamptz not null,
  servicos             jsonb not null,          -- [{id,nome,preco,duracao_min}] no momento do pedido
  total                numeric(8,2) not null,
  status               text not null default 'pendente'
                       check (status in ('pendente','confirmado','concluido','cancelado','faltou')),
  observacao           text check (length(observacao) <= 300),
  origem               text not null default 'site' check (origem in ('site','painel')),
  lembrete_enviado_em  timestamptz,
  criado_em            timestamptz not null default now(),
  check (fim > inicio),
  -- impede dois horários sobrepostos para o mesmo profissional
  constraint agendamento_sem_conflito exclude using gist
    (profissional_id with =, tstzrange(inicio, fim) with &&)
    where (status in ('pendente','confirmado'))
);
create index if not exists agendamentos_inicio_idx on public.agendamentos (inicio);
create index if not exists agendamentos_telefone_idx on public.agendamentos (telefone_cliente);

-- ---------- caixa: entradas e saídas ----------
-- chave Pix enviada na cobrança pelo WhatsApp
alter table public.config add column if not exists chave_pix text not null default '' check (length(chave_pix) <= 120);

create table if not exists public.movimentos (
  id              bigint generated always as identity primary key,
  tipo            text not null check (tipo in ('entrada','saida')),
  valor           numeric(10,2) not null check (valor > 0 and valor < 1000000),
  forma           text not null default 'pix' check (forma in ('pix','dinheiro','cartao','outro')),
  categoria       text not null default 'servico' check (length(categoria) between 1 and 40),
  descricao       text check (length(descricao) <= 200),
  agendamento_id  bigint unique references public.agendamentos(id) on delete set null,  -- um pagamento por atendimento
  data            timestamptz not null default now(),
  criado_em       timestamptz not null default now()
);
create index if not exists movimentos_data_idx on public.movimentos (data);

create table if not exists public.admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);

-- ---------- quem é admin ----------
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.admins where user_id = auth.uid());
$$;

-- ---------- RLS ----------
alter table public.config        enable row level security;
alter table public.profissionais enable row level security;
alter table public.servicos      enable row level security;
alter table public.expediente    enable row level security;
alter table public.bloqueios     enable row level security;
alter table public.clientes      enable row level security;
alter table public.agendamentos  enable row level security;
alter table public.admins        enable row level security;
alter table public.movimentos    enable row level security;

do $$
declare t text;
begin
  -- leitura pública só do que o site precisa mostrar
  foreach t in array array['config','profissionais','servicos','expediente'] loop
    execute format('drop policy if exists leitura_publica on public.%I', t);
    execute format('create policy leitura_publica on public.%I for select to anon, authenticated using (true)', t);
  end loop;
  -- admin faz tudo em todas
  foreach t in array array['config','profissionais','servicos','expediente','bloqueios','clientes','agendamentos','movimentos'] loop
    execute format('drop policy if exists admin_tudo on public.%I', t);
    execute format('create policy admin_tudo on public.%I for all to authenticated using (public.is_admin()) with check (public.is_admin())', t);
  end loop;
end $$;

drop policy if exists ve_a_si_mesmo on public.admins;
create policy ve_a_si_mesmo on public.admins for select to authenticated using (user_id = auth.uid());

-- ---------- horários ocupados (sem dados pessoais) ----------
create or replace function public.ocupados(p_de date, p_ate date)
returns table (profissional_id bigint, inicio timestamptz, fim timestamptz)
language plpgsql stable security definer set search_path = public as $$
declare
  fz text := (select fuso from config where id = 1);
  a timestamptz; b timestamptz;
begin
  if p_de is null or p_ate is null or p_ate < p_de or p_ate - p_de > 62 then
    raise exception 'INTERVALO_INVALIDO';
  end if;
  a := (p_de::timestamp) at time zone fz;
  b := ((p_ate + 1)::timestamp) at time zone fz;
  return query
    select g.profissional_id, g.inicio, g.fim from agendamentos g
     where g.status in ('pendente','confirmado') and g.inicio < b and g.fim > a
    union all
    select coalesce(k.profissional_id, p.id), k.inicio, k.fim
      from bloqueios k join profissionais p on (k.profissional_id is null or p.id = k.profissional_id) and p.ativo
     where k.inicio < b and k.fim > a;
end $$;

-- ---------- pedido de agendamento feito pelo site ----------
create or replace function public.agendar(
  p_nome text, p_telefone text, p_servicos text[], p_profissional_id bigint,
  p_inicio timestamptz, p_observacao text default null, p_guardar_obs boolean default false)
returns table (id bigint, profissional text, inicio timestamptz, fim timestamptz, total numeric)
language plpgsql volatile security definer set search_path = public as $$
declare
  c        config%rowtype;
  e        expediente%rowtype;
  tel      text := regexp_replace(coalesce(p_telefone,''), '\D', '', 'g');
  nm       text := btrim(coalesce(p_nome,''));
  obs      text := nullif(btrim(coalesce(p_observacao,'')), '');
  dur      int;  tot numeric(8,2);  itens jsonb;  qtd int;
  loc      timestamp;  dia date;  ini_m int;  fim_m int;
  v_fim    timestamptz;
  cli      bigint;  novo bigint;  pro record;  escolhido bigint;  escolhido_nome text;
begin
  select * into c from config where config.id = 1;

  if length(nm) < 2 or length(nm) > 80 then raise exception 'NOME_INVALIDO'; end if;
  if tel !~ '^[0-9]{10,13}$' then raise exception 'TELEFONE_INVALIDO'; end if;
  if length(tel) in (10, 11) then tel := '55' || tel; end if;
  if obs is not null and length(obs) > 300 then raise exception 'OBS_LONGA'; end if;
  if p_servicos is null or cardinality(p_servicos) = 0 or cardinality(p_servicos) > 8 then raise exception 'SERVICOS_INVALIDOS'; end if;
  if p_inicio is null then raise exception 'HORARIO_INVALIDO'; end if;

  -- preço e duração vêm do banco, nunca do navegador
  select count(*), sum(s.duracao_min), sum(s.preco),
         jsonb_agg(jsonb_build_object('id', s.id, 'nome', s.nome, 'preco', s.preco, 'duracao_min', s.duracao_min) order by s.ordem)
    into qtd, dur, tot, itens
    from servicos s where s.id = any (p_servicos) and s.ativo;
  if qtd <> (select count(distinct x) from unnest(p_servicos) x) then raise exception 'SERVICOS_INVALIDOS'; end if;

  v_fim := p_inicio + make_interval(mins => dur);
  loc   := p_inicio at time zone c.fuso;
  dia   := loc::date;
  ini_m := extract(hour from loc)::int * 60 + extract(minute from loc)::int;
  fim_m := ini_m + dur;

  if extract(second from loc) <> 0 then raise exception 'HORARIO_INVALIDO'; end if;
  if p_inicio < now() + make_interval(mins => c.antecedencia_min) then raise exception 'HORARIO_PASSADO'; end if;
  if dia > (now() at time zone c.fuso)::date + c.dias_a_frente then raise exception 'HORARIO_LONGE'; end if;

  select * into e from expediente where dia_semana = extract(dow from dia)::int;
  if not found or e.abre is null then raise exception 'FECHADO'; end if;
  if ini_m < extract(epoch from e.abre)::int / 60 or fim_m > extract(epoch from e.fecha)::int / 60
     or (ini_m - extract(epoch from e.abre)::int / 60) % c.passo_min <> 0 then
    raise exception 'FORA_DO_EXPEDIENTE';
  end if;
  if e.pausa_ini is not null and ini_m < extract(epoch from e.pausa_fim)::int / 60
     and fim_m > extract(epoch from e.pausa_ini)::int / 60 then
    raise exception 'FORA_DO_EXPEDIENTE';
  end if;

  if (select count(*) from agendamentos g where g.telefone_cliente = tel
        and g.status in ('pendente','confirmado') and g.inicio > now()) >= c.max_pedidos_por_telefone then
    raise exception 'LIMITE_DE_PEDIDOS';
  end if;

  -- cliente: cria se não existe; não sobrescreve o nome de quem já existe
  insert into clientes (telefone, nome) values (tel, nm)
    on conflict (telefone) do nothing;
  select cl.id into cli from clientes cl where cl.telefone = tel;
  if p_guardar_obs and obs is not null then
    update clientes set observacao = obs, consentimento_obs = true where clientes.id = cli;
  end if;

  for pro in
    select p.id, p.nome from profissionais p
     where p.ativo and (p_profissional_id is null or p.id = p_profissional_id)
     order by p.ordem, p.id
  loop
    continue when exists (select 1 from bloqueios k
                           where (k.profissional_id is null or k.profissional_id = pro.id)
                             and k.inicio < v_fim and k.fim > p_inicio);
    begin
      insert into agendamentos (cliente_id, nome_cliente, telefone_cliente, profissional_id, inicio, fim, servicos, total, observacao, origem)
      values (cli, nm, tel, pro.id, p_inicio, v_fim, itens, tot, obs, 'site')
      returning agendamentos.id into novo;
      escolhido := pro.id; escolhido_nome := pro.nome;
      exit;
    exception when exclusion_violation then
      -- ocupado com este profissional; tenta o próximo
    end;
  end loop;

  if novo is null then raise exception 'HORARIO_OCUPADO'; end if;
  return query select novo, escolhido_nome, p_inicio, v_fim, tot;
end $$;

-- ---------- permissões das funções ----------
revoke all on function public.ocupados(date, date) from public;
revoke all on function public.agendar(text, text, text[], bigint, timestamptz, text, boolean) from public;
revoke all on function public.is_admin() from public;
grant execute on function public.ocupados(date, date) to anon, authenticated;
grant execute on function public.agendar(text, text, text[], bigint, timestamptz, text, boolean) to anon, authenticated;
grant execute on function public.is_admin() to authenticated;

-- ---------- tempo real: o painel vê pedidos novos na hora ----------
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and tablename = 'agendamentos') then
    alter publication supabase_realtime add table public.agendamentos;
  end if;
end $$;

-- ---------- dados iniciais (só entram se as tabelas estiverem vazias) ----------
insert into public.profissionais (nome, ordem)
  select 'Everton', 0 where not exists (select 1 from public.profissionais);

-- preços da tabela oficial; duração ESTIMADA — ajuste no painel
insert into public.servicos (id, nome, preco, duracao_min, ordem) values
  ('infantil',     'Infantil',      30, 45, 1),
  ('corte',        'Corte',         25, 30, 2),
  ('tesoura',      'Corte tesoura', 30, 40, 3),
  ('barba',        'Barba',         20, 20, 4),
  ('barboterapia', 'Barboterapia',  25, 30, 5),
  ('sobrancelha',  'Sobrancelha',   10, 10, 6),
  ('pezinho',      'Pezinho',       10, 10, 7),
  ('nasal',        'Limpeza nasal', 15, 10, 8)
on conflict (id) do nothing;

-- horário de EXEMPLO — ajuste no painel
insert into public.expediente (dia_semana, abre, fecha, pausa_ini, pausa_fim) values
  (0, null, null, null, null),
  (1, null, null, null, null),
  (2, '09:00', '19:00', '12:00', '13:00'),
  (3, '09:00', '19:00', '12:00', '13:00'),
  (4, '09:00', '19:00', '12:00', '13:00'),
  (5, '09:00', '20:00', '12:00', '13:00'),
  (6, '08:00', '17:00', null, null)
on conflict (dia_semana) do nothing;
