-- Recordatorios de cita por WhatsApp: los manda una persona desde la app (wa.me); aquí solo se anota cuándo y quién.
alter table public.citas
  add column recordado_en timestamptz,
  add column recordado_por uuid references public.perfiles(id) on delete set null;
create index on public.citas (recordado_por);

-- La fecha y el autor los pone la base, no el teléfono.
create or replace function private.marcar_recordado() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.recordado_en is distinct from old.recordado_en and new.recordado_en is not null then
    new.recordado_en = now();
    new.recordado_por = auth.uid();
  else
    new.recordado_en = old.recordado_en;
    new.recordado_por = old.recordado_por;
  end if;
  return new;
end $$;
revoke execute on function private.marcar_recordado() from public, authenticated;
create trigger citas_recordado before update on public.citas
  for each row execute function private.marcar_recordado();

-- Datos de la clínica que van en el mensaje.
alter table public.clinicas
  add column direccion text check (length(direccion) <= 200),
  add column telefono text check (length(telefono) <= 20),
  add column ubicacion_url text check (ubicacion_url ~ '^https://' and length(ubicacion_url) <= 300);
