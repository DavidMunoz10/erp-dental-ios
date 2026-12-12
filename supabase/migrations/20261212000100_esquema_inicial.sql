-- Esquema inicial: clínica, perfiles/roles, doctores, pacientes, citas. RLS en todo.
create schema if not exists private;

create type public.rol_usuario as enum ('admin', 'recepcion', 'doctor', 'asistente');
create type public.estado_cita as enum ('programada', 'confirmada', 'llego', 'atendida', 'cancelada', 'no_asistio');

create table public.clinicas (
  id uuid primary key default gen_random_uuid(),
  nombre text not null,
  zona_horaria text not null default 'America/Mexico_City',
  creado_en timestamptz not null default now()
);

create table public.doctores (
  id uuid primary key default gen_random_uuid(),
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  nombre text not null,
  especialidad text,
  color text not null default '#4285F4' check (color ~ '^#[0-9A-Fa-f]{6}$'),
  activo boolean not null default true,
  creado_en timestamptz not null default now()
);
create index on public.doctores (clinica_id);

create table public.perfiles (
  id uuid primary key references auth.users(id) on delete cascade,
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  usuario text not null unique check (usuario ~ '^[a-z0-9._-]{3,30}$'),
  nombre text not null,
  rol public.rol_usuario not null default 'asistente',
  doctor_id uuid references public.doctores(id) on delete set null,
  activo boolean not null default true,
  creado_en timestamptz not null default now()
);
create index on public.perfiles (clinica_id);
create index on public.perfiles (doctor_id);

create table public.pacientes (
  id uuid primary key default gen_random_uuid(),
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  nombre text not null,
  apellidos text,
  telefono text,
  fecha_nacimiento date,
  notas text,
  creado_en timestamptz not null default now()
);
create index on public.pacientes (clinica_id);

create table public.citas (
  id uuid primary key default gen_random_uuid(),
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  doctor_id uuid not null references public.doctores(id) on delete restrict,
  paciente_id uuid references public.pacientes(id) on delete set null,
  titulo text,
  inicio timestamptz not null,
  fin timestamptz not null,
  estado public.estado_cita not null default 'programada',
  notas text,
  creado_por uuid references public.perfiles(id) on delete set null,
  creado_en timestamptz not null default now(),
  actualizado_en timestamptz not null default now(),
  check (fin > inicio)
);
create index on public.citas (clinica_id, inicio);
create index on public.citas (doctor_id);
create index on public.citas (paciente_id);
create index on public.citas (creado_por);

-- Helpers (schema privado, no expuesto por la API)
create or replace function private.mi_clinica() returns uuid
language sql stable security definer set search_path = '' as $$
  select clinica_id from public.perfiles where id = auth.uid() and activo
$$;
create or replace function private.mi_rol() returns public.rol_usuario
language sql stable security definer set search_path = '' as $$
  select rol from public.perfiles where id = auth.uid() and activo
$$;
create or replace function private.mi_doctor() returns uuid
language sql stable security definer set search_path = '' as $$
  select doctor_id from public.perfiles where id = auth.uid() and activo
$$;
grant usage on schema private to authenticated;
grant execute on all functions in schema private to authenticated;

create or replace function private.tocar_actualizado() returns trigger
language plpgsql set search_path = '' as $$
begin new.actualizado_en = now(); return new; end $$;
create trigger citas_actualizado before update on public.citas
  for each row execute function private.tocar_actualizado();

-- RLS
alter table public.clinicas enable row level security;
alter table public.perfiles enable row level security;
alter table public.doctores enable row level security;
alter table public.pacientes enable row level security;
alter table public.citas enable row level security;

create policy "ver mi clinica" on public.clinicas for select to authenticated
  using (id = (select private.mi_clinica()));
create policy "admin edita clinica" on public.clinicas for update to authenticated
  using (id = (select private.mi_clinica()) and (select private.mi_rol()) = 'admin');

create policy "ver perfiles de mi clinica" on public.perfiles for select to authenticated
  using (clinica_id = (select private.mi_clinica()) or id = (select auth.uid()));
create policy "admin edita perfiles" on public.perfiles for update to authenticated
  using (clinica_id = (select private.mi_clinica()) and (select private.mi_rol()) = 'admin')
  with check (clinica_id = (select private.mi_clinica()));

create policy "ver doctores" on public.doctores for select to authenticated
  using (clinica_id = (select private.mi_clinica()));
create policy "admin gestiona doctores" on public.doctores for all to authenticated
  using (clinica_id = (select private.mi_clinica()) and (select private.mi_rol()) = 'admin')
  with check (clinica_id = (select private.mi_clinica()) and (select private.mi_rol()) = 'admin');

create policy "ver pacientes" on public.pacientes for select to authenticated
  using (clinica_id = (select private.mi_clinica()));
create policy "alta pacientes" on public.pacientes for insert to authenticated
  with check (clinica_id = (select private.mi_clinica()) and (select private.mi_rol()) in ('admin','recepcion','doctor'));
create policy "editar pacientes" on public.pacientes for update to authenticated
  using (clinica_id = (select private.mi_clinica()) and (select private.mi_rol()) in ('admin','recepcion','doctor'))
  with check (clinica_id = (select private.mi_clinica()));
create policy "borrar pacientes" on public.pacientes for delete to authenticated
  using (clinica_id = (select private.mi_clinica()) and (select private.mi_rol()) = 'admin');

create policy "ver citas" on public.citas for select to authenticated
  using (clinica_id = (select private.mi_clinica()));
create policy "crear citas" on public.citas for insert to authenticated
  with check (clinica_id = (select private.mi_clinica()) and (
    (select private.mi_rol()) in ('admin','recepcion')
    or ((select private.mi_rol()) = 'doctor' and doctor_id = (select private.mi_doctor()))));
create policy "editar citas" on public.citas for update to authenticated
  using (clinica_id = (select private.mi_clinica()) and (
    (select private.mi_rol()) in ('admin','recepcion')
    or ((select private.mi_rol()) = 'doctor' and doctor_id = (select private.mi_doctor()))))
  with check (clinica_id = (select private.mi_clinica()) and (
    (select private.mi_rol()) in ('admin','recepcion')
    or ((select private.mi_rol()) = 'doctor' and doctor_id = (select private.mi_doctor()))));
create policy "borrar citas" on public.citas for delete to authenticated
  using (clinica_id = (select private.mi_clinica()) and (select private.mi_rol()) in ('admin','recepcion'));

revoke all on all tables in schema public from anon;

-- Realtime para que la agenda se actualice sola
alter publication supabase_realtime add table public.citas;

-- Clínica inicial
insert into public.clinicas (nombre) values ('Diseño Dental');
