create type public.tipo_cita as enum ('limpieza', 'primera_vez', 'revision', 'rehabilitacion', 'otros');
alter table public.citas add column tipo public.tipo_cita;
grant usage on type public.tipo_cita to authenticated, service_role;
