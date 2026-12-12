-- Precios por doctor: cada doctor elige los procedimientos que hace y fija su precio.
-- Opcional: costo de material, para ver el margen y recibir una sugerencia de precio.
-- Solo doctores y administración. El doctor edita solo los suyos; admin, los de todos.

-- ¿Puede editar los precios de este doctor?
create or replace function private.edita_precios(clinica uuid, doctor uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select clinica = private.mi_clinica()
     and (private.mi_rol() = 'admin' or (private.mi_rol() = 'doctor' and doctor = private.mi_doctor()))
$$;
grant execute on function private.edita_precios(uuid, uuid) to authenticated;

create table public.precios (
  id uuid primary key default gen_random_uuid(),
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  doctor_id uuid not null references public.doctores(id) on delete cascade,
  clave text check (clave ~ '^[a-z0-9_]{2,60}$'),     -- del catálogo de la app; null si es propio
  especialidad text not null check (length(especialidad) between 1 and 60),
  nombre text not null check (length(trim(nombre)) between 1 and 120),
  precio numeric(10,2) check (precio >= 0),           -- null = todavía sin precio
  costo_material numeric(10,2) check (costo_material >= 0),
  activo boolean not null default true,               -- se "quita" de la lista en vez de borrarse
  creado_en timestamptz not null default now(),
  actualizado_en timestamptz not null default now(),
  actualizado_por uuid default auth.uid() references public.perfiles(id) on delete set null,
  unique (doctor_id, clave)
);
create index on public.precios (clinica_id);
create index on public.precios (doctor_id) where activo;
create index on public.precios (actualizado_por);

-- Cada cambio de precio o costo queda guardado.
create table public.precios_historial (
  id uuid primary key default gen_random_uuid(),
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  precio_id uuid not null references public.precios(id) on delete cascade,
  precio numeric(10,2),
  costo_material numeric(10,2),
  cambiado_por uuid references public.perfiles(id) on delete set null,
  cambiado_en timestamptz not null default now()
);
create index on public.precios_historial (precio_id, cambiado_en desc);
create index on public.precios_historial (clinica_id);
create index on public.precios_historial (cambiado_por);

create or replace function private.antes_de_guardar_precio() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'UPDATE' and (new.clinica_id, new.doctor_id, new.clave) is distinct from (old.clinica_id, old.doctor_id, old.clave) then
    raise exception 'No se puede cambiar de doctor ni de clínica.';
  end if;
  new.actualizado_en = now();
  new.actualizado_por = auth.uid();
  return new;
end $$;
create trigger precios_antes before insert or update on public.precios
  for each row execute function private.antes_de_guardar_precio();

-- El historial lo escribe solo el sistema (security definer); nadie lo inserta a mano.
create or replace function private.registrar_precio() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' and new.precio is null and new.costo_material is null then return new; end if;
  if tg_op = 'UPDATE' and (new.precio, new.costo_material) is not distinct from (old.precio, old.costo_material) then return new; end if;
  insert into public.precios_historial (clinica_id, precio_id, precio, costo_material, cambiado_por)
  values (new.clinica_id, new.id, new.precio, new.costo_material, auth.uid());
  return new;
end $$;
revoke execute on function private.registrar_precio() from public, authenticated;
create trigger precios_historial_despues after insert or update on public.precios
  for each row execute function private.registrar_precio();

-- Margen mínimo que quiere cada doctor (para sugerir precios).
create table public.ajustes_precios (
  doctor_id uuid primary key references public.doctores(id) on delete cascade,
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  margen_minimo smallint not null default 60 check (margen_minimo between 0 and 95)
);
create index on public.ajustes_precios (clinica_id);

-- RLS
alter table public.precios enable row level security;
alter table public.precios_historial enable row level security;
alter table public.ajustes_precios enable row level security;

create policy "ver precios" on public.precios for select to authenticated
  using ((select private.ve_expediente(clinica_id)));
create policy "agregar precios" on public.precios for insert to authenticated
  with check ((select private.edita_precios(clinica_id, doctor_id)));
create policy "editar precios" on public.precios for update to authenticated
  using ((select private.edita_precios(clinica_id, doctor_id)))
  with check ((select private.edita_precios(clinica_id, doctor_id)));

create policy "ver historial de precios" on public.precios_historial for select to authenticated
  using ((select private.ve_expediente(clinica_id)));

create policy "ver ajustes de precios" on public.ajustes_precios for select to authenticated
  using ((select private.ve_expediente(clinica_id)));
create policy "crear ajustes de precios" on public.ajustes_precios for insert to authenticated
  with check ((select private.edita_precios(clinica_id, doctor_id)));
create policy "editar ajustes de precios" on public.ajustes_precios for update to authenticated
  using ((select private.edita_precios(clinica_id, doctor_id)))
  with check ((select private.edita_precios(clinica_id, doctor_id)));

grant select, insert on public.precios to authenticated;
grant update (especialidad, nombre, precio, costo_material, activo) on public.precios to authenticated;
grant select on public.precios_historial to authenticated;
grant select, insert on public.ajustes_precios to authenticated;
grant update (margen_minimo) on public.ajustes_precios to authenticated;
grant all on public.precios, public.precios_historial, public.ajustes_precios to service_role;
revoke all on public.precios, public.precios_historial, public.ajustes_precios from anon;
