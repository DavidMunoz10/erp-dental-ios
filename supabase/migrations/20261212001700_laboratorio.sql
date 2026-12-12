-- Laboratorio: laboratoristas, órdenes de trabajo y su línea de tiempo.
-- La línea de tiempo (eventos_lab) es la fuente de verdad: cada cambio de estado, mensaje del
-- laboratorista o guía de paquetería es un evento. El estado de la orden se actualiza solo a
-- partir del último evento con estado. `fuente` deja listo que un agente (service_role) agregue
-- eventos a partir de los mensajes que reciba.
-- Admin, doctores y recepción (asistentes) pueden ver y dar seguimiento.

create table public.laboratorios (
  id uuid primary key default gen_random_uuid(),
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  nombre text not null check (length(trim(nombre)) between 1 and 120),
  contacto text check (length(contacto) <= 120),
  ciudad text check (length(ciudad) <= 80),
  telefono text check (length(telefono) <= 30),
  correo text check (length(correo) <= 120),
  especialidades text check (length(especialidades) <= 300),
  dias_entrega int check (dias_entrega between 0 and 120),
  notas text check (length(notas) <= 1000),
  activo boolean not null default true,
  creado_en timestamptz not null default now()
);
create index on public.laboratorios (clinica_id);

create table public.ordenes_lab (
  id uuid primary key default gen_random_uuid(),
  folio bigint generated always as identity,
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  laboratorio_id uuid not null references public.laboratorios(id) on delete restrict,
  paciente_id uuid not null references public.pacientes(id) on delete restrict,
  doctor_id uuid references public.doctores(id) on delete set null,
  cita_id uuid references public.citas(id) on delete set null,      -- cita en la que se coloca
  trabajo text not null check (length(trim(trabajo)) between 1 and 160),
  piezas text check (length(piezas) <= 120),
  material text check (length(material) <= 120),
  color text check (length(color) <= 40),
  indicaciones text check (length(indicaciones) <= 2000),
  estado text not null default 'por_enviar'
    check (estado in ('por_enviar', 'enviada', 'en_proceso', 'prueba', 'en_camino', 'recibida', 'colocada', 'cancelada')),
  fecha_envio date,
  fecha_entrega date,                                              -- prometida por el laboratorio
  costo numeric(10,2) check (costo >= 0),
  paqueteria text check (length(paqueteria) <= 60),
  guia text check (length(guia) <= 80),
  creado_por uuid not null default auth.uid() references public.perfiles(id) on delete restrict,
  creado_en timestamptz not null default now(),
  actualizado_en timestamptz not null default now()
);
create index on public.ordenes_lab (clinica_id, estado);
create index on public.ordenes_lab (laboratorio_id);
create index on public.ordenes_lab (paciente_id);
create index on public.ordenes_lab (doctor_id);
create index on public.ordenes_lab (cita_id);
create index on public.ordenes_lab (creado_por);

create table public.eventos_lab (
  id uuid primary key default gen_random_uuid(),
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  orden_id uuid not null references public.ordenes_lab(id) on delete cascade,
  tipo text not null check (tipo in ('estado', 'mensaje', 'envio', 'nota')),
  estado text check (estado in ('por_enviar', 'enviada', 'en_proceso', 'prueba', 'en_camino', 'recibida', 'colocada', 'cancelada')),
  texto text check (length(texto) <= 4000),
  de_laboratorio boolean not null default false,                   -- lo dijo el laboratorista
  paqueteria text check (length(paqueteria) <= 60),
  guia text check (length(guia) <= 80),
  fecha_entrega date,                                              -- nueva fecha prometida
  fuente text not null default 'app' check (fuente in ('app', 'whatsapp', 'agente')),
  ocurrio_en timestamptz not null default now(),                   -- se puede fechar hacia atrás
  registrado_por uuid default auth.uid() references public.perfiles(id) on delete restrict,
  creado_en timestamptz not null default now(),
  check (tipo <> 'estado' or estado is not null),
  check (tipo <> 'envio' or guia is not null)
);
create index on public.eventos_lab (orden_id, ocurrio_en);
create index on public.eventos_lab (clinica_id);
create index on public.eventos_lab (registrado_por);

-- El evento debe ser de la misma clínica que su orden, y actualiza la orden.
create or replace function private.aplicar_evento_lab() returns trigger
language plpgsql security definer set search_path = '' as $$
declare o public.ordenes_lab;
begin
  select * into o from public.ordenes_lab where id = new.orden_id;
  if o.clinica_id is distinct from new.clinica_id then
    raise exception 'El evento no corresponde a la orden.';
  end if;
  update public.ordenes_lab set
    estado = coalesce(new.estado, estado),
    paqueteria = case when new.guia is not null then new.paqueteria else paqueteria end,
    guia = coalesce(new.guia, guia),
    fecha_entrega = coalesce(new.fecha_entrega, fecha_entrega),
    fecha_envio = case when new.estado = 'enviada' and fecha_envio is null then (new.ocurrio_en at time zone 'America/Mexico_City')::date else fecha_envio end,
    actualizado_en = now()
  where id = new.orden_id;
  return new;
end $$;
revoke execute on function private.aplicar_evento_lab() from public, authenticated;
create trigger eventos_lab_aplicar after insert on public.eventos_lab
  for each row execute function private.aplicar_evento_lab();

-- Al crear la orden queda su primer evento en la línea de tiempo.
create or replace function private.evento_inicial_lab() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.eventos_lab (clinica_id, orden_id, tipo, estado, texto, registrado_por)
  values (new.clinica_id, new.id, 'estado', new.estado, 'Orden creada', new.creado_por);
  return new;
end $$;
revoke execute on function private.evento_inicial_lab() from public, authenticated;
create trigger ordenes_lab_inicial after insert on public.ordenes_lab
  for each row execute function private.evento_inicial_lab();

-- Laboratorio y paciente de la misma clínica.
create or replace function private.validar_orden_lab() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.laboratorios where id = new.laboratorio_id and clinica_id = new.clinica_id)
     or not exists (select 1 from public.pacientes where id = new.paciente_id and clinica_id = new.clinica_id) then
    raise exception 'Laboratorio o paciente de otra clínica.';
  end if;
  new.actualizado_en = now();
  return new;
end $$;
revoke execute on function private.validar_orden_lab() from public, authenticated;
create trigger ordenes_lab_validar before insert or update on public.ordenes_lab
  for each row execute function private.validar_orden_lab();

alter table public.laboratorios enable row level security;
create policy "ver laboratorios" on public.laboratorios for select to authenticated
  using ((select private.consulta_expediente(clinica_id)));
create policy "alta laboratorio" on public.laboratorios for insert to authenticated
  with check ((select private.consulta_expediente(clinica_id)));
create policy "editar laboratorio" on public.laboratorios for update to authenticated
  using ((select private.consulta_expediente(clinica_id))) with check ((select private.consulta_expediente(clinica_id)));

alter table public.ordenes_lab enable row level security;
create policy "ver ordenes lab" on public.ordenes_lab for select to authenticated
  using ((select private.consulta_expediente(clinica_id)));
create policy "crear orden lab" on public.ordenes_lab for insert to authenticated
  with check ((select private.consulta_expediente(clinica_id)) and creado_por = (select auth.uid()));
create policy "editar orden lab" on public.ordenes_lab for update to authenticated
  using ((select private.consulta_expediente(clinica_id))) with check ((select private.consulta_expediente(clinica_id)));

alter table public.eventos_lab enable row level security;
create policy "ver eventos lab" on public.eventos_lab for select to authenticated
  using ((select private.consulta_expediente(clinica_id)));
create policy "registrar evento lab" on public.eventos_lab for insert to authenticated
  with check ((select private.consulta_expediente(clinica_id)) and registrado_por = (select auth.uid()) and fuente <> 'agente');

grant select on public.laboratorios, public.ordenes_lab, public.eventos_lab to authenticated;
grant insert (id, clinica_id, nombre, contacto, ciudad, telefono, correo, especialidades, dias_entrega, notas, activo) on public.laboratorios to authenticated;
grant update (nombre, contacto, ciudad, telefono, correo, especialidades, dias_entrega, notas, activo) on public.laboratorios to authenticated;
grant insert (id, clinica_id, laboratorio_id, paciente_id, doctor_id, cita_id, trabajo, piezas, material, color, indicaciones, estado, fecha_entrega, costo) on public.ordenes_lab to authenticated;
-- El estado, la guía y las fechas cambian solo con eventos (línea de tiempo).
grant update (laboratorio_id, doctor_id, cita_id, trabajo, piezas, material, color, indicaciones, costo) on public.ordenes_lab to authenticated;
grant insert (id, clinica_id, orden_id, tipo, estado, texto, de_laboratorio, paqueteria, guia, fecha_entrega, fuente, ocurrio_en) on public.eventos_lab to authenticated;
grant all on public.laboratorios, public.ordenes_lab, public.eventos_lab to service_role;
revoke all on public.laboratorios, public.ordenes_lab, public.eventos_lab from anon;
