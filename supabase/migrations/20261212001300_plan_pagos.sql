-- Plan de pagos de un presupuesto aceptado (cuotas con fecha y monto) y registro de recordatorios de cobro.
-- Lo que ya está pagado de cada cuota no se guarda: la app aplica los pagos a la cuota más antigua.

create table public.cuotas (
  id uuid primary key default gen_random_uuid(),
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  presupuesto_id uuid not null references public.presupuestos(id) on delete cascade,
  paciente_id uuid not null references public.pacientes(id) on delete restrict,
  numero smallint not null check (numero between 1 and 60),
  fecha date not null,
  monto numeric(10,2) not null check (monto > 0),
  cita_id uuid references public.citas(id) on delete set null,
  creado_por uuid not null default auth.uid() references public.perfiles(id) on delete restrict,
  creado_en timestamptz not null default now(),
  unique (presupuesto_id, numero)
);
create index on public.cuotas (clinica_id, fecha);
create index on public.cuotas (paciente_id);
create index on public.cuotas (cita_id);
create index on public.cuotas (creado_por);

-- Solo presupuestos aceptados tienen plan, y la cuota debe ser del mismo paciente.
create or replace function private.validar_cuota() returns trigger
language plpgsql security definer set search_path = '' as $$
declare p record;
begin
  if tg_op = 'DELETE' then return old; end if;
  select paciente_id, estado into p from public.presupuestos where id = new.presupuesto_id;
  if p.paciente_id is distinct from new.paciente_id then
    raise exception 'El presupuesto no es de este paciente.';
  end if;
  if p.estado <> 'aceptado' then
    raise exception 'Solo los presupuestos aceptados tienen plan de pagos.';
  end if;
  return new;
end $$;
revoke execute on function private.validar_cuota() from public, authenticated;
create trigger cuotas_validar before insert or update on public.cuotas
  for each row execute function private.validar_cuota();

alter table public.cuotas enable row level security;
create policy "ver cuotas" on public.cuotas for select to authenticated
  using ((select private.cobra(clinica_id)));
create policy "crear cuotas" on public.cuotas for insert to authenticated
  with check ((select private.cobra(clinica_id)) and creado_por = (select auth.uid()));
create policy "ajustar cuotas" on public.cuotas for update to authenticated
  using ((select private.cobra(clinica_id))) with check ((select private.cobra(clinica_id)));
create policy "quitar cuotas" on public.cuotas for delete to authenticated
  using ((select private.cobra(clinica_id)));

grant select, delete on public.cuotas to authenticated;
grant insert (id, clinica_id, presupuesto_id, paciente_id, numero, fecha, monto, cita_id) on public.cuotas to authenticated;
grant update (fecha, monto, cita_id) on public.cuotas to authenticated;
grant all on public.cuotas to service_role;
revoke all on public.cuotas from anon;

-- Cada vez que alguien abre WhatsApp para recordar un pago. Solo se agregan, no se editan.
create table public.recordatorios_cobro (
  id uuid primary key default gen_random_uuid(),
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  paciente_id uuid not null references public.pacientes(id) on delete restrict,
  presupuesto_id uuid references public.presupuestos(id) on delete cascade,
  cuota_id uuid references public.cuotas(id) on delete set null,
  tipo text not null check (tipo in ('previo', 'hoy', 'atrasado')),
  enviado_por uuid not null default auth.uid() references public.perfiles(id) on delete restrict,
  enviado_en timestamptz not null default now()
);
create index on public.recordatorios_cobro (paciente_id, enviado_en desc);
create index on public.recordatorios_cobro (clinica_id, enviado_en desc);
create index on public.recordatorios_cobro (presupuesto_id);
create index on public.recordatorios_cobro (cuota_id);
create index on public.recordatorios_cobro (enviado_por);

alter table public.recordatorios_cobro enable row level security;
create policy "ver recordatorios" on public.recordatorios_cobro for select to authenticated
  using ((select private.cobra(clinica_id)));
create policy "registrar recordatorio" on public.recordatorios_cobro for insert to authenticated
  with check ((select private.cobra(clinica_id)) and enviado_por = (select auth.uid()));

grant select on public.recordatorios_cobro to authenticated;
grant insert (id, clinica_id, paciente_id, presupuesto_id, cuota_id, tipo) on public.recordatorios_cobro to authenticated;
grant all on public.recordatorios_cobro to service_role;
revoke all on public.recordatorios_cobro from anon;
