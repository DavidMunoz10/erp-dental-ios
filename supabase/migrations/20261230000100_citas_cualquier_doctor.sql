-- Un doctor puede agendar citas para cualquier doctor de la clínica, no solo para sí mismo.
-- Puede editar las suyas y las que él creó (para corregir o reasignar); no las demás de sus colegas.
drop policy "crear citas" on public.citas;
create policy "crear citas" on public.citas for insert to authenticated
  with check (clinica_id = (select private.mi_clinica()) and (
    (select private.mi_rol()) in ('admin','recepcion')
    or ((select private.mi_rol()) = 'doctor'
        and (doctor_id = (select private.mi_doctor()) or creado_por = (select auth.uid()))
        and doctor_id in (select d.id from public.doctores d where d.clinica_id = (select private.mi_clinica())))));

drop policy "editar citas" on public.citas;
create policy "editar citas" on public.citas for update to authenticated
  using (clinica_id = (select private.mi_clinica()) and (
    (select private.mi_rol()) in ('admin','recepcion')
    or ((select private.mi_rol()) = 'doctor'
        and (doctor_id = (select private.mi_doctor()) or creado_por = (select auth.uid())))))
  with check (clinica_id = (select private.mi_clinica()) and (
    (select private.mi_rol()) in ('admin','recepcion')
    or ((select private.mi_rol()) = 'doctor'
        and doctor_id in (select d.id from public.doctores d where d.clinica_id = (select private.mi_clinica())))));
