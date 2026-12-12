-- Corte de caja: gastos del día y cierre diario. Solo administración.
-- Un gasto no se edita ni se borra (se cancela con motivo). Un corte cerrado no cambia,
-- y después de cerrarlo ya no se pueden registrar ni cancelar pagos o gastos de ese día.

create or replace function private.es_admin(clinica uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select clinica = private.mi_clinica() and private.mi_rol() = 'admin'
$$;
revoke execute on function private.es_admin(uuid) from public;
grant execute on function private.es_admin(uuid) to authenticated;

create table public.gastos (
  id uuid primary key default gen_random_uuid(),
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  fecha date not null,
  concepto text not null check (length(trim(concepto)) between 1 and 160),
  categoria text not null check (categoria in ('material', 'laboratorio', 'servicios', 'nomina', 'renta', 'mensajeria', 'otro')),
  monto numeric(10,2) not null check (monto > 0),
  forma text not null check (forma in ('efectivo', 'tarjeta_debito', 'tarjeta_credito', 'transferencia', 'otro')),
  notas text check (length(notas) <= 500),
  registrado_por uuid not null default auth.uid() references public.perfiles(id) on delete restrict,
  registrado_en timestamptz not null default now(),
  cancelado_en timestamptz,
  cancelado_por uuid references public.perfiles(id) on delete restrict,
  motivo_cancelacion text check (length(motivo_cancelacion) <= 300)
);
create index on public.gastos (clinica_id, fecha desc);
create index on public.gastos (registrado_por);
create index on public.gastos (cancelado_por);

create table public.cortes_caja (
  id uuid primary key default gen_random_uuid(),
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  fecha date not null,
  fondo_inicial numeric(10,2) not null default 0 check (fondo_inicial >= 0),
  efectivo_esperado numeric(10,2) not null,
  efectivo_contado numeric(10,2) not null check (efectivo_contado >= 0),
  diferencia numeric(10,2) generated always as (efectivo_contado - efectivo_esperado) stored,
  ingresos jsonb not null default '{}'::jsonb,   -- total por forma de pago al momento del corte
  gastos numeric(10,2) not null default 0,
  notas text check (length(notas) <= 500),
  cerrado_por uuid not null default auth.uid() references public.perfiles(id) on delete restrict,
  cerrado_en timestamptz not null default now(),
  unique (clinica_id, fecha)
);
create index on public.cortes_caja (cerrado_por);

-- Gasto: solo se puede cancelar una vez, con motivo.
create or replace function private.proteger_gasto() returns trigger
language plpgsql set search_path = '' as $$
begin
  if old.cancelado_en is not null then raise exception 'Este gasto ya está cancelado.'; end if;
  if new.cancelado_en is null or coalesce(trim(new.motivo_cancelacion), '') = '' then
    raise exception 'Solo se puede cancelar escribiendo el motivo.';
  end if;
  if (new.clinica_id, new.fecha, new.concepto, new.categoria, new.monto, new.forma, new.notas, new.registrado_por, new.registrado_en)
     is distinct from (old.clinica_id, old.fecha, old.concepto, old.categoria, old.monto, old.forma, old.notas, old.registrado_por, old.registrado_en) then
    raise exception 'Un gasto no se modifica; cancélalo y regístralo de nuevo.';
  end if;
  new.cancelado_en = now(); new.cancelado_por = auth.uid();
  return new;
end $$;
revoke execute on function private.proteger_gasto() from public, authenticated;
create trigger gastos_proteger before update on public.gastos
  for each row execute function private.proteger_gasto();

-- Día cerrado: no entran ni se cancelan pagos o gastos de esa fecha.
create or replace function private.dia_abierto() returns trigger
language plpgsql security definer set search_path = '' as $$
declare f date;
begin
  f := case when tg_op = 'INSERT' then new.fecha else old.fecha end;
  if exists (select 1 from public.cortes_caja where clinica_id = new.clinica_id and fecha = f) then
    raise exception 'La caja del % ya se cerró. Registra el movimiento con la fecha de hoy.', to_char(f, 'DD/MM/YYYY');
  end if;
  return new;
end $$;
revoke execute on function private.dia_abierto() from public, authenticated;
create trigger pagos_dia_abierto before insert or update on public.pagos
  for each row execute function private.dia_abierto();
create trigger gastos_dia_abierto before insert or update on public.gastos
  for each row execute function private.dia_abierto();

-- Los totales del corte los calcula la base al cerrar (no el teléfono).
create or replace function private.calcular_corte() returns trigger
language plpgsql security definer set search_path = '' as $$
declare efectivo numeric; gastos_ef numeric;
begin
  select coalesce(jsonb_object_agg(forma, total), '{}'::jsonb) into new.ingresos from (
    select forma, sum(monto) total from public.pagos
    where clinica_id = new.clinica_id and fecha = new.fecha and cancelado_en is null group by forma) t;
  select coalesce(sum(monto), 0) into new.gastos from public.gastos
    where clinica_id = new.clinica_id and fecha = new.fecha and cancelado_en is null;
  select coalesce(sum(monto), 0) into efectivo from public.pagos
    where clinica_id = new.clinica_id and fecha = new.fecha and cancelado_en is null and forma = 'efectivo';
  select coalesce(sum(monto), 0) into gastos_ef from public.gastos
    where clinica_id = new.clinica_id and fecha = new.fecha and cancelado_en is null and forma = 'efectivo';
  new.efectivo_esperado = new.fondo_inicial + efectivo - gastos_ef;
  new.cerrado_en = now(); new.cerrado_por = auth.uid();
  return new;
end $$;
revoke execute on function private.calcular_corte() from public, authenticated;
create trigger cortes_calcular before insert on public.cortes_caja
  for each row execute function private.calcular_corte();

alter table public.gastos enable row level security;
create policy "ver gastos" on public.gastos for select to authenticated
  using ((select private.es_admin(clinica_id)));
create policy "registrar gasto" on public.gastos for insert to authenticated
  with check ((select private.es_admin(clinica_id)) and registrado_por = (select auth.uid()));
create policy "cancelar gasto" on public.gastos for update to authenticated
  using ((select private.es_admin(clinica_id))) with check ((select private.es_admin(clinica_id)));

alter table public.cortes_caja enable row level security;
create policy "ver cortes" on public.cortes_caja for select to authenticated
  using ((select private.es_admin(clinica_id)));
create policy "cerrar caja" on public.cortes_caja for insert to authenticated
  with check ((select private.es_admin(clinica_id)) and cerrado_por = (select auth.uid()));

grant select on public.gastos, public.cortes_caja to authenticated;
grant insert (id, clinica_id, fecha, concepto, categoria, monto, forma, notas) on public.gastos to authenticated;
grant update (cancelado_en, motivo_cancelacion) on public.gastos to authenticated;
grant insert (id, clinica_id, fecha, fondo_inicial, efectivo_contado, notas) on public.cortes_caja to authenticated;
grant all on public.gastos, public.cortes_caja to service_role;
revoke all on public.gastos, public.cortes_caja from anon;
