-- Configuración de cada clínica: horario de atención, duración por tipo de cita, textos de los
-- mensajes de WhatsApp y teléfono de soporte. Todos la leen; solo doctores y admin la cambian.

create table public.configuracion_clinica (
  clinica_id uuid primary key references public.clinicas(id) on delete cascade,
  horario jsonb not null default '{}'::jsonb,
  duraciones jsonb not null default '{}'::jsonb,
  mensajes jsonb not null default '{}'::jsonb,
  soporte_telefono text check (length(soporte_telefono) <= 30),
  actualizado_por uuid references public.perfiles(id) on delete set null,
  actualizado_en timestamptz not null default now(),
  check (jsonb_typeof(horario) = 'object' and jsonb_typeof(duraciones) = 'object' and jsonb_typeof(mensajes) = 'object'),
  check (pg_column_size(mensajes) < 32000)
);
create index on public.configuracion_clinica (actualizado_por);

create or replace function private.antes_de_configuracion() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.actualizado_por := auth.uid();
  new.actualizado_en := now();
  return new;
end $$;
revoke execute on function private.antes_de_configuracion() from public, authenticated;
create trigger configuracion_antes before insert or update on public.configuracion_clinica
  for each row execute function private.antes_de_configuracion();

alter table public.configuracion_clinica enable row level security;
create policy "ver configuracion" on public.configuracion_clinica for select to authenticated
  using (clinica_id = (select private.mi_clinica()));
create policy "crear configuracion" on public.configuracion_clinica for insert to authenticated
  with check ((select private.es_dueno(clinica_id)));
create policy "cambiar configuracion" on public.configuracion_clinica for update to authenticated
  using ((select private.es_dueno(clinica_id))) with check ((select private.es_dueno(clinica_id)));

grant select on public.configuracion_clinica to authenticated;
grant insert (clinica_id, horario, duraciones, mensajes, soporte_telefono) on public.configuracion_clinica to authenticated;
-- clinica_id va en el update porque el upsert lo reescribe; el RLS impide cambiarlo a otra clínica.
grant update (clinica_id, horario, duraciones, mensajes, soporte_telefono) on public.configuracion_clinica to authenticated;
grant all on public.configuracion_clinica to service_role;
revoke all on public.configuracion_clinica from anon;
