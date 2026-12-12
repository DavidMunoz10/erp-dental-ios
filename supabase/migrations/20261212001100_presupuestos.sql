-- Presupuestos del paciente: partidas con precio del doctor, descuento y estado.
-- Mismo acceso que el expediente (doctores y admin). Un presupuesto aceptado o rechazado ya no se edita.

create table public.presupuestos (
  id uuid primary key default gen_random_uuid(),
  folio bigint generated always as identity,
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  paciente_id uuid not null references public.pacientes(id) on delete restrict,
  doctor_id uuid not null references public.doctores(id) on delete restrict,
  estado text not null default 'pendiente' check (estado in ('pendiente', 'aceptado', 'rechazado', 'cancelado')),
  descuento numeric(10,2) not null default 0 check (descuento >= 0),
  notas text check (length(notas) <= 1000),
  vigente_hasta date not null default (current_date + 30),
  creado_por uuid not null default auth.uid() references public.perfiles(id) on delete restrict,
  creado_en timestamptz not null default now(),
  actualizado_en timestamptz not null default now(),
  respondido_en timestamptz,
  respondido_por uuid references public.perfiles(id) on delete restrict
);
create index on public.presupuestos (paciente_id, creado_en desc);
create index on public.presupuestos (clinica_id);
create index on public.presupuestos (doctor_id);
create index on public.presupuestos (creado_por);
create index on public.presupuestos (respondido_por);

create table public.presupuesto_partidas (
  id uuid primary key default gen_random_uuid(),
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  presupuesto_id uuid not null references public.presupuestos(id) on delete cascade,
  precio_id uuid references public.precios(id) on delete set null,
  odontograma_id uuid references public.odontograma(id) on delete set null,
  descripcion text not null check (length(trim(descripcion)) between 1 and 160),
  diente smallint,
  cantidad smallint not null default 1 check (cantidad between 1 and 99),
  precio_unitario numeric(10,2) not null check (precio_unitario >= 0),
  orden smallint not null default 0
);
create index on public.presupuesto_partidas (presupuesto_id, orden);
create index on public.presupuesto_partidas (clinica_id);
create index on public.presupuesto_partidas (precio_id);
create index on public.presupuesto_partidas (odontograma_id);

-- Solo un presupuesto pendiente se edita. Al responderlo se guarda quién y cuándo.
create or replace function private.proteger_presupuesto() returns trigger
language plpgsql set search_path = '' as $$
begin
  if (new.clinica_id, new.paciente_id, new.creado_por, new.creado_en) is distinct from (old.clinica_id, old.paciente_id, old.creado_por, old.creado_en) then
    raise exception 'No se puede cambiar el paciente ni el autor del presupuesto.';
  end if;
  if old.estado <> 'pendiente' then
    if not (old.estado = 'aceptado' and new.estado = 'cancelado')
       or (new.doctor_id, new.descuento, new.notas, new.vigente_hasta) is distinct from (old.doctor_id, old.descuento, old.notas, old.vigente_hasta) then
      raise exception 'Este presupuesto ya fue respondido y no se puede modificar.';
    end if;
  end if;
  if new.estado <> old.estado then
    new.respondido_en = now(); new.respondido_por = auth.uid();
  end if;
  new.actualizado_en = now();
  return new;
end $$;
create trigger presupuestos_proteger before update on public.presupuestos
  for each row execute function private.proteger_presupuesto();

create or replace function private.proteger_partidas() returns trigger
language plpgsql security definer set search_path = '' as $$
declare e text;
begin
  select estado into e from public.presupuestos where id = coalesce(new.presupuesto_id, old.presupuesto_id);
  if tg_op = 'DELETE' and e is null then return old; end if;   -- el presupuesto se está borrando en cascada
  if e is distinct from 'pendiente' then
    raise exception 'Este presupuesto ya fue respondido y no se puede modificar.';
  end if;
  return coalesce(new, old);
end $$;
revoke execute on function private.proteger_partidas() from public, authenticated;
create trigger partidas_proteger before insert or update or delete on public.presupuesto_partidas
  for each row execute function private.proteger_partidas();

alter table public.presupuestos enable row level security;
alter table public.presupuesto_partidas enable row level security;

create policy "ver presupuestos" on public.presupuestos for select to authenticated
  using ((select private.ve_expediente(clinica_id)));
create policy "crear presupuestos" on public.presupuestos for insert to authenticated
  with check ((select private.ve_expediente(clinica_id)) and creado_por = (select auth.uid()) and estado = 'pendiente');
create policy "editar presupuestos" on public.presupuestos for update to authenticated
  using ((select private.ve_expediente(clinica_id)))
  with check ((select private.ve_expediente(clinica_id)));

create policy "ver partidas" on public.presupuesto_partidas for select to authenticated
  using ((select private.ve_expediente(clinica_id)));
create policy "agregar partidas" on public.presupuesto_partidas for insert to authenticated
  with check ((select private.ve_expediente(clinica_id)));
create policy "editar partidas" on public.presupuesto_partidas for update to authenticated
  using ((select private.ve_expediente(clinica_id)))
  with check ((select private.ve_expediente(clinica_id)));
create policy "quitar partidas" on public.presupuesto_partidas for delete to authenticated
  using ((select private.ve_expediente(clinica_id)));

grant select, insert on public.presupuestos to authenticated;
grant update (doctor_id, estado, descuento, notas, vigente_hasta) on public.presupuestos to authenticated;
grant select, insert, delete on public.presupuesto_partidas to authenticated;
grant update (precio_id, descripcion, diente, cantidad, precio_unitario, orden) on public.presupuesto_partidas to authenticated;
grant all on public.presupuestos, public.presupuesto_partidas to service_role;
revoke all on public.presupuestos, public.presupuesto_partidas from anon;
