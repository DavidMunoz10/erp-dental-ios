-- Cuestionario de historia clínica que el paciente llena desde un link (WhatsApp).
-- El link lleva un token aleatorio; en la base solo se guarda su hash.
-- Sirve una sola vez y caduca. Las respuestas no tocan el expediente hasta que un doctor las revisa.

-- Datos fiscales mínimos para CFDI 4.0 (en lugar de la dirección fiscal completa).
alter table public.pacientes
  add column codigo_postal_fiscal text check (codigo_postal_fiscal ~ '^[0-9]{5}$'),
  add column regimen_fiscal text check (regimen_fiscal ~ '^[0-9]{3}$');

create table public.cuestionarios (
  id uuid primary key default gen_random_uuid(),
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  paciente_id uuid not null references public.pacientes(id) on delete cascade,
  cita_id uuid references public.citas(id) on delete set null,
  token_hash text not null unique,
  creado_por uuid references public.perfiles(id) on delete set null,
  creado_en timestamptz not null default now(),
  expira_en timestamptz not null default now() + interval '7 days',
  abierto_en timestamptz,
  enviado_en timestamptz,
  respuestas jsonb,
  firma text,                      -- imagen PNG (data URL) de la firma
  revisado_en timestamptz,
  revisado_por uuid references public.perfiles(id) on delete set null
);
create index on public.cuestionarios (paciente_id, creado_en desc);
create index on public.cuestionarios (clinica_id, enviado_en) where revisado_en is null;
create index on public.cuestionarios (cita_id);
create index on public.cuestionarios (creado_por);
create index on public.cuestionarios (revisado_por);

alter table public.cuestionarios enable row level security;

-- Solo doctores y admin ven las respuestas y las marcan como revisadas.
create policy "ver cuestionarios" on public.cuestionarios for select to authenticated
  using ((select private.ve_expediente(clinica_id)));
create policy "revisar cuestionarios" on public.cuestionarios for update to authenticated
  using ((select private.ve_expediente(clinica_id)))
  with check ((select private.ve_expediente(clinica_id)));

grant select on public.cuestionarios to authenticated;
grant update (revisado_en, revisado_por) on public.cuestionarios to authenticated;
grant all on public.cuestionarios to service_role;
revoke all on public.cuestionarios from anon;

-- Cualquier persona del consultorio (también recepción) puede generar el link,
-- pero no ve respuestas. Invalida los links anteriores sin contestar de ese paciente.
create or replace function public.crear_cuestionario(p_paciente uuid, p_cita uuid default null)
returns text
language plpgsql security definer set search_path = '' as $$
declare
  v_clinica uuid;
  v_token text;
begin
  select clinica_id into v_clinica from public.pacientes where id = p_paciente;
  if v_clinica is null or v_clinica <> private.mi_clinica() or private.mi_rol() is null then
    raise exception 'Paciente no encontrado';
  end if;

  update public.cuestionarios set expira_en = now()
    where paciente_id = p_paciente and enviado_en is null and expira_en > now();

  v_token := translate(encode(extensions.gen_random_bytes(24), 'base64'), '+/=', '-_');
  insert into public.cuestionarios (clinica_id, paciente_id, cita_id, token_hash, creado_por)
  values (v_clinica, p_paciente, p_cita,
          encode(extensions.digest(v_token, 'sha256'), 'hex'), auth.uid());
  return v_token;
end $$;
revoke all on function public.crear_cuestionario(uuid, uuid) from public, anon;
grant execute on function public.crear_cuestionario(uuid, uuid) to authenticated;
