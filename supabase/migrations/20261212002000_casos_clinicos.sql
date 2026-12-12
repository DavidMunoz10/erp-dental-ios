-- Casos clínicos: tratamientos largos de varias citas (ortodoncia, implantes, rehabilitación…),
-- divididos en fases. Son datos clínicos: solo doctores y admin (private.ve_expediente).

create table public.casos_clinicos (
  id uuid primary key default gen_random_uuid(),
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  paciente_id uuid not null references public.pacientes(id) on delete restrict,
  doctor_id uuid not null references public.doctores(id) on delete restrict,
  presupuesto_id uuid references public.presupuestos(id) on delete set null,
  tipo text not null default 'otro'
    check (tipo in ('ortodoncia', 'implantes', 'rehabilitacion', 'endodoncia', 'estetica', 'periodoncia', 'otro')),
  titulo text not null check (length(trim(titulo)) between 1 and 120),
  estado text not null default 'activo' check (estado in ('activo', 'pausado', 'terminado', 'abandonado')),
  inicio date not null default current_date,
  fin_estimado date,
  siguiente_paso text check (length(siguiente_paso) <= 300),
  notas text check (length(notas) <= 1000),
  motivo_cierre text check (length(motivo_cierre) <= 300),
  cerrado_en timestamptz,
  creado_por uuid not null default auth.uid() references public.perfiles(id) on delete restrict,
  creado_en timestamptz not null default now(),
  actualizado_en timestamptz not null default now(),
  check (fin_estimado is null or fin_estimado >= inicio)
);
create index on public.casos_clinicos (clinica_id, estado);
create index on public.casos_clinicos (paciente_id);
create index on public.casos_clinicos (doctor_id);
create index on public.casos_clinicos (presupuesto_id);
create index on public.casos_clinicos (creado_por);

create table public.fases_caso (
  id uuid primary key default gen_random_uuid(),
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  caso_id uuid not null references public.casos_clinicos(id) on delete cascade,
  orden int not null default 0,
  nombre text not null check (length(trim(nombre)) between 1 and 120),
  hecha_en timestamptz,
  hecha_por uuid references public.perfiles(id) on delete restrict,
  nota text check (length(nota) <= 300)
);
create index on public.fases_caso (caso_id, orden);
create index on public.fases_caso (clinica_id);
create index on public.fases_caso (hecha_por);

-- Caso: quién lo creó, cuándo cambió y cuándo se cerró los pone la base.
create or replace function private.antes_de_guardar_caso() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    new.creado_por := auth.uid(); new.creado_en := now(); new.cerrado_en := null;
  else
    if (new.clinica_id, new.paciente_id, new.creado_por, new.creado_en)
       is distinct from (old.clinica_id, old.paciente_id, old.creado_por, old.creado_en) then
      raise exception 'El paciente de un caso no se puede cambiar; crea otro caso.';
    end if;
    if new.estado in ('terminado', 'abandonado') and old.estado not in ('terminado', 'abandonado') then
      new.cerrado_en := now();
    elsif new.estado in ('activo', 'pausado') then
      new.cerrado_en := null; new.motivo_cierre := null;
    end if;
  end if;
  if new.estado = 'abandonado' and coalesce(trim(new.motivo_cierre), '') = '' then
    raise exception 'Escribe por qué se abandonó el caso.';
  end if;
  new.actualizado_en := now();
  return new;
end $$;
revoke execute on function private.antes_de_guardar_caso() from public, authenticated;
create trigger casos_guardar before insert or update on public.casos_clinicos
  for each row execute function private.antes_de_guardar_caso();

-- Fase: misma clínica que su caso; marcarla hecha registra quién y cuándo; y el caso se "toca".
create or replace function private.antes_de_guardar_fase() returns trigger
language plpgsql set search_path = '' as $$
begin
  if not exists (select 1 from public.casos_clinicos c where c.id = new.caso_id and c.clinica_id = new.clinica_id) then
    raise exception 'La fase no corresponde al caso.';
  end if;
  if tg_op = 'UPDATE' and new.caso_id is distinct from old.caso_id then
    raise exception 'Una fase no se puede mover a otro caso.';
  end if;
  if new.hecha_en is not null and (tg_op = 'INSERT' or old.hecha_en is null) then
    new.hecha_en := now(); new.hecha_por := auth.uid();
  elsif new.hecha_en is null then
    new.hecha_por := null;
  else
    new.hecha_en := old.hecha_en; new.hecha_por := old.hecha_por;
  end if;
  return new;
end $$;
revoke execute on function private.antes_de_guardar_fase() from public, authenticated;
create trigger fases_guardar before insert or update on public.fases_caso
  for each row execute function private.antes_de_guardar_fase();

create or replace function private.tocar_caso() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.casos_clinicos set actualizado_en = now() where id = coalesce(new.caso_id, old.caso_id);
  return null;
end $$;
revoke execute on function private.tocar_caso() from public, authenticated;
create trigger fases_tocar_caso after insert or update or delete on public.fases_caso
  for each row execute function private.tocar_caso();

-- RLS
alter table public.casos_clinicos enable row level security;
alter table public.fases_caso enable row level security;

create policy "ver casos" on public.casos_clinicos for select to authenticated
  using ((select private.ve_expediente(clinica_id)));
create policy "crear caso" on public.casos_clinicos for insert to authenticated
  with check ((select private.ve_expediente(clinica_id)));
create policy "actualizar caso" on public.casos_clinicos for update to authenticated
  using ((select private.ve_expediente(clinica_id))) with check ((select private.ve_expediente(clinica_id)));

create policy "ver fases" on public.fases_caso for select to authenticated
  using ((select private.ve_expediente(clinica_id)));
create policy "agregar fase" on public.fases_caso for insert to authenticated
  with check ((select private.ve_expediente(clinica_id)));
create policy "actualizar fase" on public.fases_caso for update to authenticated
  using ((select private.ve_expediente(clinica_id))) with check ((select private.ve_expediente(clinica_id)));
-- Solo se quitan fases que no se han hecho.
create policy "quitar fase pendiente" on public.fases_caso for delete to authenticated
  using ((select private.ve_expediente(clinica_id)) and hecha_en is null);

grant select on public.casos_clinicos, public.fases_caso to authenticated;
grant insert (id, clinica_id, paciente_id, doctor_id, presupuesto_id, tipo, titulo, estado, inicio, fin_estimado, siguiente_paso, notas)
  on public.casos_clinicos to authenticated;
grant update (doctor_id, presupuesto_id, tipo, titulo, estado, inicio, fin_estimado, siguiente_paso, notas, motivo_cierre)
  on public.casos_clinicos to authenticated;
grant insert (id, clinica_id, caso_id, orden, nombre, hecha_en, nota) on public.fases_caso to authenticated;
grant update (orden, nombre, hecha_en, nota) on public.fases_caso to authenticated;
grant delete on public.fases_caso to authenticated;
grant all on public.casos_clinicos, public.fases_caso to service_role;
revoke all on public.casos_clinicos, public.fases_caso from anon;
