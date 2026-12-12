-- Fase C de Pacientes: odontograma y archivos (radiografías, fotos, documentos).
-- Mismo acceso que el expediente: solo doctores y admin de la clínica (private.ve_expediente).
-- Nada se borra de verdad: se marca como quitado, con quién y cuándo (NOM-004).

-- 1. Odontograma: cada hallazgo o tratamiento en un diente (y, si aplica, en sus caras).
create table public.odontograma (
  id uuid primary key default gen_random_uuid(),
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  paciente_id uuid not null references public.pacientes(id) on delete restrict,
  diente smallint not null check (
    diente between 11 and 18 or diente between 21 and 28 or diente between 31 and 38 or diente between 41 and 48
    or diente between 51 and 55 or diente between 61 and 65 or diente between 71 and 75 or diente between 81 and 85),
  -- o = oclusal/incisal, m = mesial, d = distal, v = vestibular, l = lingual/palatino. Vacío = todo el diente.
  caras text[] not null default '{}' check (caras <@ array['o','m','d','v','l']),
  condicion text not null check (condicion in (
    'caries', 'resina', 'amalgama', 'sellador', 'fractura',
    'endodoncia', 'corona', 'implante', 'ausente', 'extraccion', 'protesis')),
  -- existente = ya lo traía; por_hacer = plan de tratamiento; realizado = se hizo en la clínica
  estado text not null default 'existente' check (estado in ('existente', 'por_hacer', 'realizado')),
  nota text check (length(nota) <= 500),
  registrado_por uuid not null default auth.uid() references public.perfiles(id) on delete restrict,
  registrado_en timestamptz not null default now(),
  realizado_en timestamptz,
  realizado_por uuid references public.perfiles(id) on delete restrict,
  quitado_en timestamptz,
  quitado_por uuid references public.perfiles(id) on delete restrict
);
create index on public.odontograma (paciente_id) where quitado_en is null;
create index on public.odontograma (clinica_id);
create index on public.odontograma (registrado_por);
create index on public.odontograma (realizado_por);
create index on public.odontograma (quitado_por);

-- Solo se puede marcar como realizado o quitar; lo demás queda fijo.
create or replace function private.proteger_odontograma() returns trigger
language plpgsql set search_path = '' as $$
begin
  if old.quitado_en is not null then raise exception 'Este registro ya se quitó.'; end if;
  if (new.clinica_id, new.paciente_id, new.diente, new.caras, new.condicion, new.nota, new.registrado_por, new.registrado_en)
     is distinct from (old.clinica_id, old.paciente_id, old.diente, old.caras, old.condicion, old.nota, old.registrado_por, old.registrado_en) then
    raise exception 'Solo se puede marcar como realizado o quitar.';
  end if;
  if old.estado = 'realizado' and new.estado <> 'realizado' then
    raise exception 'Un tratamiento realizado no se puede regresar a pendiente.';
  end if;
  if new.estado = 'realizado' and old.estado <> 'realizado' then
    new.realizado_en = now(); new.realizado_por = auth.uid();
  end if;
  if new.quitado_en is not null then new.quitado_en = now(); new.quitado_por = auth.uid(); end if;
  return new;
end $$;
create trigger odontograma_proteger before update on public.odontograma
  for each row execute function private.proteger_odontograma();

-- 2. Archivos del paciente. El archivo vive en Storage (bucket privado "expedientes"),
--    en la ruta {clinica_id}/{paciente_id}/{id}.{ext}; aquí solo sus datos.
create table public.archivos_paciente (
  id uuid primary key default gen_random_uuid(),
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  paciente_id uuid not null references public.pacientes(id) on delete restrict,
  ruta text not null unique,
  tipo text not null check (tipo in ('radiografia', 'foto', 'documento')),
  nombre text check (length(nombre) <= 120),
  mime text not null check (mime in ('image/jpeg', 'image/png', 'image/heic', 'application/pdf')),
  tamano int not null check (tamano > 0 and tamano <= 20971520),
  nota text check (length(nota) <= 500),
  fecha date not null default current_date,   -- cuándo se tomó (puede ser anterior a la subida)
  subido_por uuid not null default auth.uid() references public.perfiles(id) on delete restrict,
  subido_en timestamptz not null default now(),
  quitado_en timestamptz,
  quitado_por uuid references public.perfiles(id) on delete restrict
);
create index on public.archivos_paciente (paciente_id, fecha desc) where quitado_en is null;
create index on public.archivos_paciente (clinica_id);
create index on public.archivos_paciente (subido_por);
create index on public.archivos_paciente (quitado_por);

create or replace function private.proteger_archivo() returns trigger
language plpgsql set search_path = '' as $$
begin
  if old.quitado_en is not null then raise exception 'Este archivo ya se quitó.'; end if;
  if (new.clinica_id, new.paciente_id, new.ruta, new.mime, new.tamano, new.subido_por, new.subido_en)
     is distinct from (old.clinica_id, old.paciente_id, old.ruta, old.mime, old.tamano, old.subido_por, old.subido_en) then
    raise exception 'El archivo no se puede reemplazar; sube uno nuevo.';
  end if;
  if new.quitado_en is not null then new.quitado_en = now(); new.quitado_por = auth.uid(); end if;
  return new;
end $$;
create trigger archivos_proteger before update on public.archivos_paciente
  for each row execute function private.proteger_archivo();

-- RLS
alter table public.odontograma enable row level security;
alter table public.archivos_paciente enable row level security;

create policy "ver odontograma" on public.odontograma for select to authenticated
  using ((select private.ve_expediente(clinica_id)));
create policy "agregar al odontograma" on public.odontograma for insert to authenticated
  with check ((select private.ve_expediente(clinica_id)) and registrado_por = (select auth.uid())
              and quitado_en is null and realizado_en is null);
create policy "actualizar odontograma" on public.odontograma for update to authenticated
  using ((select private.ve_expediente(clinica_id)))
  with check ((select private.ve_expediente(clinica_id)));

create policy "ver archivos" on public.archivos_paciente for select to authenticated
  using ((select private.ve_expediente(clinica_id)));
create policy "agregar archivos" on public.archivos_paciente for insert to authenticated
  with check ((select private.ve_expediente(clinica_id)) and subido_por = (select auth.uid())
              and quitado_en is null
              and ruta like clinica_id::text || '/' || paciente_id::text || '/%');
create policy "actualizar archivos" on public.archivos_paciente for update to authenticated
  using ((select private.ve_expediente(clinica_id)))
  with check ((select private.ve_expediente(clinica_id)));

grant select, insert on public.odontograma, public.archivos_paciente to authenticated;
grant update (estado, quitado_en) on public.odontograma to authenticated;
grant update (tipo, nombre, nota, fecha, quitado_en) on public.archivos_paciente to authenticated;
grant all on public.odontograma, public.archivos_paciente to service_role;
revoke all on public.odontograma, public.archivos_paciente from anon;

-- 3. Storage: bucket privado. La primera carpeta de la ruta es la clínica.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('expedientes', 'expedientes', false, 20971520,
        array['image/jpeg', 'image/png', 'image/heic', 'application/pdf'])
on conflict (id) do nothing;

create policy "ver archivos de expediente" on storage.objects for select to authenticated
  using (bucket_id = 'expedientes'
         and (storage.foldername(name))[1] = (select private.mi_clinica())::text
         and (select private.mi_rol()) in ('admin', 'doctor'));
create policy "subir archivos de expediente" on storage.objects for insert to authenticated
  with check (bucket_id = 'expedientes'
              and (storage.foldername(name))[1] = (select private.mi_clinica())::text
              and (select private.mi_rol()) in ('admin', 'doctor'));
-- Sin políticas de update ni delete: un archivo subido no se reemplaza ni se borra desde la app.
