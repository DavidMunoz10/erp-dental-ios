-- Este proyecto no da permisos automáticos a los roles de la API: se otorgan explícitamente (RLS sigue filtrando filas).
grant usage on schema public to authenticated, service_role;
grant select, insert, update, delete on public.clinicas, public.perfiles, public.doctores, public.pacientes, public.citas to authenticated, service_role;
grant usage on type public.rol_usuario, public.estado_cita to authenticated, service_role;
