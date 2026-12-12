-- Fotos de antes y después del tratamiento, como tipos propios de archivo.
alter table public.archivos_paciente drop constraint archivos_paciente_tipo_check;
alter table public.archivos_paciente add constraint archivos_paciente_tipo_check
  check (tipo in ('radiografia', 'foto', 'documento', 'antes', 'despues'));
