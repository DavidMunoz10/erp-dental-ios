-- Fase B de Pacientes: expediente clínico (historia clínica + notas de evolución).
-- Solo doctores y admin pueden ver o escribir. Recepción no tiene acceso (solo ve la alerta médica de la ficha).
-- Sigue la idea de la NOM-004-SSA3-2012: lo firmado no se modifica, solo se agregan aclaraciones.

-- ¿Puede ver el expediente? (admin o doctor de la misma clínica)
create or replace function private.ve_expediente(clinica uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select clinica = private.mi_clinica() and private.mi_rol() in ('admin', 'doctor')
$$;
grant execute on function private.ve_expediente(uuid) to authenticated;

-- 1. Historia clínica: una por paciente. Se puede actualizar, pero cada cambio guarda la versión anterior.
create table public.historias_clinicas (
  paciente_id uuid primary key references public.pacientes(id) on delete restrict,
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  motivo_consulta text,
  antecedentes_heredofamiliares text,
  padecimientos text[] not null default '{}',   -- catálogo en la app: diabetes, hipertensión, etc.
  otros_padecimientos text,
  alergias text,
  medicamentos text,
  cirugias_hospitalizaciones text,
  embarazada boolean,
  lactancia boolean,
  tabaquismo boolean,
  alcoholismo boolean,
  bruxismo boolean,
  otros_habitos text,
  observaciones text,
  actualizado_por uuid references public.perfiles(id) on delete set null,
  creado_en timestamptz not null default now(),
  actualizado_en timestamptz not null default now()
);

create table public.historias_clinicas_versiones (
  id bigint generated always as identity primary key,
  paciente_id uuid not null references public.pacientes(id) on delete restrict,
  clinica_id uuid not null,
  datos jsonb not null,             -- la historia tal como estaba antes del cambio
  guardada_en timestamptz not null default now()
);
create index on public.historias_clinicas_versiones (paciente_id, guardada_en desc);

create or replace function private.versionar_historia() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.historias_clinicas_versiones (paciente_id, clinica_id, datos)
  values (old.paciente_id, old.clinica_id, to_jsonb(old));
  new.actualizado_en = now();
  new.actualizado_por = auth.uid();
  return new;
end $$;
create trigger historias_versionar before update on public.historias_clinicas
  for each row execute function private.versionar_historia();

-- 2. Notas de evolución: una por consulta. Borrador editable por su autor; al firmar queda fija.
create table public.notas_evolucion (
  id uuid primary key default gen_random_uuid(),
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  paciente_id uuid not null references public.pacientes(id) on delete restrict,
  cita_id uuid references public.citas(id) on delete set null,
  doctor_id uuid references public.doctores(id) on delete set null,
  autor_id uuid not null default auth.uid() references public.perfiles(id) on delete restrict,
  fecha timestamptz not null default now(),
  -- Signos vitales (opcionales)
  presion_arterial text,
  frecuencia_cardiaca int check (frecuencia_cardiaca between 20 and 250),
  temperatura numeric(4,1) check (temperatura between 30 and 45),
  peso_kg numeric(5,1) check (peso_kg between 1 and 400),
  -- Nota (formato SOAP simplificado)
  motivo text,                 -- S: qué refiere el paciente
  exploracion text,            -- O: hallazgos
  diagnostico text,            -- A
  tratamiento text,            -- P: lo que se hizo
  indicaciones text,           -- P: lo que se le indicó / próxima cita
  firmada_en timestamptz,      -- null = borrador
  creado_en timestamptz not null default now(),
  actualizado_en timestamptz not null default now()
);
create index on public.notas_evolucion (paciente_id, fecha desc);
create index on public.notas_evolucion (cita_id);
create index on public.notas_evolucion (doctor_id);
create index on public.notas_evolucion (autor_id);
create index on public.notas_evolucion (clinica_id);

-- Una nota firmada ya no cambia (ni siquiera con permisos de servicio).
create or replace function private.proteger_nota_firmada() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'DELETE' then
    if old.firmada_en is not null then raise exception 'Una nota firmada no se puede borrar.'; end if;
    return old;
  end if;
  if old.firmada_en is not null then raise exception 'Una nota firmada no se puede modificar; agrega una aclaración.'; end if;
  new.actualizado_en = now();
  return new;
end $$;
create trigger notas_proteger before update or delete on public.notas_evolucion
  for each row execute function private.proteger_nota_firmada();

-- 3. Aclaraciones (adendas) a notas firmadas: solo se agregan, nunca se editan ni borran.
create table public.notas_aclaraciones (
  id uuid primary key default gen_random_uuid(),
  nota_id uuid not null references public.notas_evolucion(id) on delete restrict,
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  autor_id uuid not null default auth.uid() references public.perfiles(id) on delete restrict,
  texto text not null check (length(trim(texto)) > 0),
  creado_en timestamptz not null default now()
);
create index on public.notas_aclaraciones (nota_id);
create index on public.notas_aclaraciones (autor_id);
create index on public.notas_aclaraciones (clinica_id);

-- RLS
alter table public.historias_clinicas enable row level security;
alter table public.historias_clinicas_versiones enable row level security;
alter table public.notas_evolucion enable row level security;
alter table public.notas_aclaraciones enable row level security;

create policy "ver historia" on public.historias_clinicas for select to authenticated
  using ((select private.ve_expediente(clinica_id)));
create policy "crear historia" on public.historias_clinicas for insert to authenticated
  with check ((select private.ve_expediente(clinica_id)));
create policy "editar historia" on public.historias_clinicas for update to authenticated
  using ((select private.ve_expediente(clinica_id)))
  with check ((select private.ve_expediente(clinica_id)));

create policy "ver versiones de historia" on public.historias_clinicas_versiones for select to authenticated
  using ((select private.ve_expediente(clinica_id)));

create policy "ver notas" on public.notas_evolucion for select to authenticated
  using ((select private.ve_expediente(clinica_id)));
create policy "crear notas" on public.notas_evolucion for insert to authenticated
  with check ((select private.ve_expediente(clinica_id)) and autor_id = (select auth.uid()));
create policy "editar mi borrador" on public.notas_evolucion for update to authenticated
  using ((select private.ve_expediente(clinica_id)) and autor_id = (select auth.uid()) and firmada_en is null)
  with check ((select private.ve_expediente(clinica_id)) and autor_id = (select auth.uid()));
create policy "borrar mi borrador" on public.notas_evolucion for delete to authenticated
  using ((select private.ve_expediente(clinica_id)) and autor_id = (select auth.uid()) and firmada_en is null);

create policy "ver aclaraciones" on public.notas_aclaraciones for select to authenticated
  using ((select private.ve_expediente(clinica_id)));
create policy "agregar aclaracion" on public.notas_aclaraciones for insert to authenticated
  with check ((select private.ve_expediente(clinica_id)) and autor_id = (select auth.uid()));

-- Permisos de tabla (este proyecto no los da por defecto)
grant select, insert, update on public.historias_clinicas to authenticated;
grant select on public.historias_clinicas_versiones to authenticated;
grant select, insert, update, delete on public.notas_evolucion to authenticated;
grant select, insert on public.notas_aclaraciones to authenticated;
grant all on public.historias_clinicas, public.historias_clinicas_versiones,
  public.notas_evolucion, public.notas_aclaraciones to service_role;
revoke all on public.historias_clinicas, public.historias_clinicas_versiones,
  public.notas_evolucion, public.notas_aclaraciones from anon;
