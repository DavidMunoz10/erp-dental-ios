-- CRM: a quién contactar para que regrese (pacientes sin visita, presupuestos sin aceptar,
-- cumpleaños) y el registro de cada contacto. Lo usan admin, doctores y asistentes.

create table public.contactos_crm (
  id uuid primary key default gen_random_uuid(),
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  paciente_id uuid not null references public.pacientes(id) on delete cascade,
  motivo text not null check (motivo in ('recuperar', 'presupuesto', 'cumpleanos', 'otro')),
  presupuesto_id uuid references public.presupuestos(id) on delete set null,
  resultado text not null check (resultado in ('mensaje_enviado', 'sin_respuesta', 'agendo', 'lo_pensara', 'no_interesado', 'llamar_despues')),
  nota text check (length(nota) <= 300),
  recordar_en date,
  registrado_por uuid not null default auth.uid() references public.perfiles(id) on delete restrict,
  creado_en timestamptz not null default now()
);
create index on public.contactos_crm (clinica_id, creado_en desc);
create index on public.contactos_crm (paciente_id, creado_en desc);
create index on public.contactos_crm (presupuesto_id);
create index on public.contactos_crm (registrado_por);

create or replace function private.antes_de_contacto() returns trigger
language plpgsql set search_path = '' as $$
begin
  if not exists (select 1 from public.pacientes p where p.id = new.paciente_id and p.clinica_id = new.clinica_id) then
    raise exception 'El paciente no es de esta clínica.';
  end if;
  new.registrado_por := auth.uid();
  new.creado_en := now();
  return new;
end $$;
revoke execute on function private.antes_de_contacto() from public, authenticated;
create trigger contactos_crm_antes before insert on public.contactos_crm
  for each row execute function private.antes_de_contacto();

alter table public.contactos_crm enable row level security;
create policy "ver contactos" on public.contactos_crm for select to authenticated
  using ((select private.consulta_expediente(clinica_id)));
create policy "registrar contacto" on public.contactos_crm for insert to authenticated
  with check ((select private.consulta_expediente(clinica_id)));

grant select on public.contactos_crm to authenticated;
grant insert (id, clinica_id, paciente_id, motivo, presupuesto_id, resultado, nota, recordar_en) on public.contactos_crm to authenticated;
grant all on public.contactos_crm to service_role;
revoke all on public.contactos_crm from anon;

-- Última visita atendida y próxima cita de cada paciente. security_invoker: respeta el RLS de citas.
create view public.visitas_pacientes with (security_invoker = true) as
select c.paciente_id,
       max(c.inicio) filter (where c.estado = 'atendida') as ultima_visita,
       min(c.inicio) filter (where c.inicio > now() and c.estado in ('programada', 'confirmada')) as proxima_cita,
       count(*) filter (where c.estado = 'atendida') as visitas
from public.citas c
where c.paciente_id is not null
group by c.paciente_id;
revoke all on public.visitas_pacientes from anon;
grant select on public.visitas_pacientes to authenticated;
