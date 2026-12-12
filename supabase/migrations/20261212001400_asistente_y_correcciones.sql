-- 1. Rol asistente (en la base es 'recepcion'): agenda, cobra y CONSULTA el expediente sin editarlo.
--    La edición clínica sigue siendo solo de admin y doctores (private.ve_expediente).
create or replace function private.consulta_expediente(clinica uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select clinica = private.mi_clinica() and private.mi_rol() in ('admin', 'doctor', 'recepcion')
$$;
revoke execute on function private.consulta_expediente(uuid) from public;
grant execute on function private.consulta_expediente(uuid) to authenticated;

drop policy "ver historia" on public.historias_clinicas;
create policy "ver historia" on public.historias_clinicas for select to authenticated
  using ((select private.consulta_expediente(clinica_id)));
drop policy "ver versiones de historia" on public.historias_clinicas_versiones;
create policy "ver versiones de historia" on public.historias_clinicas_versiones for select to authenticated
  using ((select private.consulta_expediente(clinica_id)));
drop policy "ver notas" on public.notas_evolucion;
create policy "ver notas" on public.notas_evolucion for select to authenticated
  using ((select private.consulta_expediente(clinica_id)));
drop policy "ver aclaraciones" on public.notas_aclaraciones;
create policy "ver aclaraciones" on public.notas_aclaraciones for select to authenticated
  using ((select private.consulta_expediente(clinica_id)));
drop policy "ver odontograma" on public.odontograma;
create policy "ver odontograma" on public.odontograma for select to authenticated
  using ((select private.consulta_expediente(clinica_id)));
drop policy "ver archivos" on public.archivos_paciente;
create policy "ver archivos" on public.archivos_paciente for select to authenticated
  using ((select private.consulta_expediente(clinica_id)));
drop policy "ver cuestionarios" on public.cuestionarios;
create policy "ver cuestionarios" on public.cuestionarios for select to authenticated
  using ((select private.consulta_expediente(clinica_id)));
drop policy "ver archivos de expediente" on storage.objects;
create policy "ver archivos de expediente" on storage.objects for select to authenticated
  using (bucket_id = 'expedientes'
         and (storage.foldername(name))[1] = (select private.mi_clinica())::text
         and (select private.mi_rol()) in ('admin', 'doctor', 'recepcion'));

-- 2. Bitácora de cambios: quién cambió qué. Solo la escriben los triggers; nadie la edita ni la borra.
create table public.cambios (
  id uuid primary key default gen_random_uuid(),
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  paciente_id uuid references public.pacientes(id) on delete cascade,
  tabla text not null,
  registro_id uuid not null,
  accion text not null,
  detalle jsonb not null default '{}'::jsonb,
  por uuid references public.perfiles(id) on delete set null default auth.uid(),
  en timestamptz not null default now()
);
create index on public.cambios (paciente_id, en desc);
create index on public.cambios (clinica_id, en desc);
create index on public.cambios (por);

alter table public.cambios enable row level security;
create policy "ver cambios" on public.cambios for select to authenticated
  using ((select private.consulta_expediente(clinica_id)));
grant select on public.cambios to authenticated;
grant all on public.cambios to service_role;
revoke all on public.cambios from anon;

-- Ficha del paciente: guarda cada campo que cambió con su valor anterior y el nuevo.
create or replace function private.bitacora_paciente() returns trigger
language plpgsql security definer set search_path = '' as $$
declare d jsonb;
begin
  select coalesce(jsonb_object_agg(n.key, jsonb_build_array(o.value, n.value)), '{}'::jsonb) into d
  from jsonb_each(to_jsonb(new)) n join jsonb_each(to_jsonb(old)) o using (key)
  where n.value is distinct from o.value and n.key not in ('actualizado_en');
  if d <> '{}'::jsonb then
    insert into public.cambios (clinica_id, paciente_id, tabla, registro_id, accion, detalle)
    values (new.clinica_id, new.id, 'pacientes', new.id, 'editar', d);
  end if;
  return new;
end $$;
revoke execute on function private.bitacora_paciente() from public, authenticated;
create trigger pacientes_bitacora after update on public.pacientes
  for each row execute function private.bitacora_paciente();

-- 3. Odontograma: un "realizado" marcado por error lo puede regresar quien lo marcó o un admin, con motivo.
alter table public.odontograma add column motivo_correccion text;
grant update (motivo_correccion) on public.odontograma to authenticated;

create or replace function private.proteger_odontograma() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if old.quitado_en is not null then raise exception 'Este registro ya se quitó.'; end if;
  if (new.clinica_id, new.paciente_id, new.diente, new.caras, new.condicion, new.nota, new.registrado_por, new.registrado_en)
     is distinct from (old.clinica_id, old.paciente_id, old.diente, old.caras, old.condicion, old.nota, old.registrado_por, old.registrado_en) then
    raise exception 'Solo se puede marcar como realizado o quitar.';
  end if;
  if old.estado = 'realizado' and new.estado <> 'realizado' then
    if not (old.realizado_por = auth.uid() or private.mi_rol() = 'admin') then
      raise exception 'Solo quien lo marcó como realizado o un administrador puede regresarlo.';
    end if;
    if coalesce(trim(new.motivo_correccion), '') = '' then
      raise exception 'Escribe el motivo de la corrección.';
    end if;
    insert into public.cambios (clinica_id, paciente_id, tabla, registro_id, accion, detalle)
    values (old.clinica_id, old.paciente_id, 'odontograma', old.id, 'regresar_a_pendiente',
            jsonb_build_object('motivo', new.motivo_correccion, 'realizado_en', old.realizado_en, 'realizado_por', old.realizado_por));
    new.realizado_en = null; new.realizado_por = null;
  elsif new.estado = 'realizado' and old.estado <> 'realizado' then
    new.realizado_en = now(); new.realizado_por = auth.uid(); new.motivo_correccion = null;
  end if;
  if new.quitado_en is not null then new.quitado_en = now(); new.quitado_por = auth.uid(); end if;
  return new;
end $$;
revoke execute on function private.proteger_odontograma() from public, authenticated;

-- 4. Presupuesto aceptado con un error: doctor o admin lo regresa a pendiente con motivo, lo corrige y
--    se vuelve a aceptar. Los pagos se quedan ligados; el plan de pagos se rehace al aceptar de nuevo.
alter table public.presupuestos add column motivo_correccion text;
grant update (motivo_correccion) on public.presupuestos to authenticated;

create or replace function private.proteger_presupuesto() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if (new.clinica_id, new.paciente_id, new.creado_por, new.creado_en) is distinct from (old.clinica_id, old.paciente_id, old.creado_por, old.creado_en) then
    raise exception 'No se puede cambiar el paciente ni el autor del presupuesto.';
  end if;
  if old.estado = 'aceptado' and new.estado = 'pendiente' then
    if coalesce(trim(new.motivo_correccion), '') = '' then
      raise exception 'Escribe el motivo de la corrección.';
    end if;
    if (new.doctor_id, new.descuento, new.notas, new.vigente_hasta) is distinct from (old.doctor_id, old.descuento, old.notas, old.vigente_hasta) then
      raise exception 'Primero regrésalo a pendiente y después corrígelo.';
    end if;
    insert into public.cambios (clinica_id, paciente_id, tabla, registro_id, accion, detalle)
    values (old.clinica_id, old.paciente_id, 'presupuestos', old.id, 'corregir',
            jsonb_build_object('motivo', new.motivo_correccion, 'aceptado_en', old.respondido_en, 'total_anterior',
              (select coalesce(sum(cantidad * precio_unitario), 0) from public.presupuesto_partidas where presupuesto_id = old.id) - old.descuento));
    new.respondido_en = null; new.respondido_por = null;
    new.actualizado_en = now();
    return new;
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
revoke execute on function private.proteger_presupuesto() from public, authenticated;
