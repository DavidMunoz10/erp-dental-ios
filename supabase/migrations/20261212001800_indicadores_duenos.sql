-- Los doctores son los dueños de la clínica: ven y operan la caja (gastos y cortes) igual que el admin,
-- para que sus indicadores incluyan gastos y utilidad. Y un laboratorio puede ser uno de nuestros
-- doctores (técnico interno): sus órdenes le aparecen en su vista.

create or replace function private.es_dueno(clinica uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select clinica = private.mi_clinica() and private.mi_rol() in ('admin', 'doctor')
$$;
revoke execute on function private.es_dueno(uuid) from public;
grant execute on function private.es_dueno(uuid) to authenticated;

drop policy "ver gastos" on public.gastos;
drop policy "registrar gasto" on public.gastos;
drop policy "cancelar gasto" on public.gastos;
create policy "ver gastos" on public.gastos for select to authenticated
  using ((select private.es_dueno(clinica_id)));
create policy "registrar gasto" on public.gastos for insert to authenticated
  with check ((select private.es_dueno(clinica_id)) and registrado_por = (select auth.uid()));
create policy "cancelar gasto" on public.gastos for update to authenticated
  using ((select private.es_dueno(clinica_id))) with check ((select private.es_dueno(clinica_id)));

drop policy "ver cortes" on public.cortes_caja;
drop policy "cerrar caja" on public.cortes_caja;
create policy "ver cortes" on public.cortes_caja for select to authenticated
  using ((select private.es_dueno(clinica_id)));
create policy "cerrar caja" on public.cortes_caja for insert to authenticated
  with check ((select private.es_dueno(clinica_id)) and cerrado_por = (select auth.uid()));

drop function private.es_admin(uuid);

alter table public.laboratorios add column doctor_id uuid references public.doctores(id) on delete set null;
create index on public.laboratorios (doctor_id);
grant insert (doctor_id) on public.laboratorios to authenticated;
grant update (doctor_id) on public.laboratorios to authenticated;
