-- Fase A de Pacientes: ficha de datos personales + alerta médica.
-- El expediente clínico (fases B y C) irá en tablas aparte, con RLS solo para doctor/admin.

create type public.sexo as enum ('femenino', 'masculino', 'otro');

alter table public.pacientes
  add column sexo public.sexo,
  add column correo text,
  add column contacto_emergencia_nombre text,
  add column contacto_emergencia_telefono text,
  add column doctor_cabecera_id uuid references public.doctores(id) on delete set null,
  add column como_nos_conocio text
    check (como_nos_conocio in ('recomendacion', 'redes_sociales', 'google', 'paso_por_la_clinica', 'otro')),
  add column rfc text check (rfc ~ '^[A-ZÑ&]{3,4}[0-9]{6}[A-Z0-9]{3}$'),
  add column razon_social text,
  add column aviso_privacidad_aceptado_en timestamptz,   -- null = no lo ha aceptado
  add column alerta_medica text,                          -- visible para todos los roles
  add column activo boolean not null default true,        -- se archiva en lugar de borrar
  add column actualizado_en timestamptz not null default now();

create trigger pacientes_actualizado before update on public.pacientes
  for each row execute function private.tocar_actualizado();

create index on public.pacientes (clinica_id, activo);
create index on public.citas (paciente_id, inicio);

grant usage on type public.sexo to authenticated, service_role;
