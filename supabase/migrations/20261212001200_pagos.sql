-- Cobros y abonos. Un pago nunca se edita ni se borra: si hubo un error se cancela con motivo
-- (queda el registro de quién y cuándo). Admin, doctores y recepción pueden cobrar.

create or replace function private.cobra(clinica uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select clinica = private.mi_clinica() and private.mi_rol() in ('admin', 'doctor', 'recepcion')
$$;
revoke execute on function private.cobra(uuid) from public;
grant execute on function private.cobra(uuid) to authenticated;

create table public.pagos (
  id uuid primary key default gen_random_uuid(),
  folio bigint generated always as identity,
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  paciente_id uuid not null references public.pacientes(id) on delete restrict,
  presupuesto_id uuid references public.presupuestos(id) on delete restrict,
  monto numeric(10,2) not null check (monto > 0),
  forma text not null check (forma in ('efectivo', 'tarjeta_debito', 'tarjeta_credito', 'transferencia', 'otro')),
  referencia text check (length(referencia) <= 100),
  notas text check (length(notas) <= 500),
  fecha date not null default current_date,
  registrado_por uuid not null default auth.uid() references public.perfiles(id) on delete restrict,
  registrado_en timestamptz not null default now(),
  cancelado_en timestamptz,
  cancelado_por uuid references public.perfiles(id) on delete restrict,
  motivo_cancelacion text check (length(motivo_cancelacion) <= 300)
);
create index on public.pagos (paciente_id, fecha desc);
create index on public.pagos (presupuesto_id);
create index on public.pagos (clinica_id, fecha desc);
create index on public.pagos (registrado_por);
create index on public.pagos (cancelado_por);

-- Solo se permite cancelar (una vez, con motivo). Nada más cambia.
create or replace function private.proteger_pago() returns trigger
language plpgsql set search_path = '' as $$
begin
  if old.cancelado_en is not null then
    raise exception 'Este pago ya está cancelado.';
  end if;
  if new.cancelado_en is null or coalesce(trim(new.motivo_cancelacion), '') = '' then
    raise exception 'Un pago solo se puede cancelar, y hay que escribir el motivo.';
  end if;
  new.cancelado_en = now();
  new.cancelado_por = auth.uid();
  return new;
end $$;
create trigger pagos_proteger before update on public.pagos
  for each row execute function private.proteger_pago();

-- El pago debe ser del mismo paciente que el presupuesto, y solo a presupuestos aceptados.
create or replace function private.validar_pago() returns trigger
language plpgsql security definer set search_path = '' as $$
declare p record;
begin
  if new.presupuesto_id is not null then
    select paciente_id, estado into p from public.presupuestos where id = new.presupuesto_id;
    if p.paciente_id is distinct from new.paciente_id then
      raise exception 'El presupuesto no es de este paciente.';
    end if;
    if p.estado <> 'aceptado' then
      raise exception 'Solo se pueden registrar pagos a presupuestos aceptados.';
    end if;
  end if;
  return new;
end $$;
revoke execute on function private.validar_pago() from public, authenticated;
create trigger pagos_validar before insert on public.pagos
  for each row execute function private.validar_pago();

alter table public.pagos enable row level security;
create policy "ver pagos" on public.pagos for select to authenticated
  using ((select private.cobra(clinica_id)));
create policy "registrar pagos" on public.pagos for insert to authenticated
  with check ((select private.cobra(clinica_id)) and registrado_por = (select auth.uid()) and cancelado_en is null);
create policy "cancelar pagos" on public.pagos for update to authenticated
  using ((select private.cobra(clinica_id)))
  with check ((select private.cobra(clinica_id)));

grant select on public.pagos to authenticated;
grant insert (id, clinica_id, paciente_id, presupuesto_id, monto, forma, referencia, notas, fecha) on public.pagos to authenticated;
grant update (cancelado_en, motivo_cancelacion) on public.pagos to authenticated;
grant all on public.pagos to service_role;
revoke all on public.pagos from anon;

-- Recepción cobra, así que necesita ver los presupuestos (no editarlos).
drop policy "ver presupuestos" on public.presupuestos;
create policy "ver presupuestos" on public.presupuestos for select to authenticated
  using ((select private.cobra(clinica_id)));
drop policy "ver partidas" on public.presupuesto_partidas;
create policy "ver partidas" on public.presupuesto_partidas for select to authenticated
  using ((select private.cobra(clinica_id)));

-- Un presupuesto con pagos vigentes no se puede cancelar (primero se cancelan los pagos).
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
    if exists (select 1 from public.pagos where presupuesto_id = old.id and cancelado_en is null) then
      raise exception 'Este presupuesto tiene pagos. Cancela primero los pagos.';
    end if;
  end if;
  if new.estado <> old.estado then
    new.respondido_en = now(); new.respondido_por = auth.uid();
  end if;
  new.actualizado_en = now();
  return new;
end $$;
