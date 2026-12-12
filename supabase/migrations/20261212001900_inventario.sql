-- Inventario: productos y sus movimientos. El stock solo cambia con movimientos (entrada, salida,
-- ajuste) y lo calcula la base. Admin, doctores y asistentes (recepcion) lo usan.

create table public.productos (
  id uuid primary key default gen_random_uuid(),
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  nombre text not null check (length(trim(nombre)) between 1 and 160),
  categoria text not null default 'otro'
    check (categoria in ('consumible', 'anestesia', 'resinas', 'endodoncia', 'protesis', 'ortodoncia', 'instrumental', 'limpieza', 'oficina', 'otro')),
  unidad text not null default 'pieza' check (length(unidad) between 1 and 30),
  stock numeric(10,2) not null default 0 check (stock >= 0),
  minimo numeric(10,2) not null default 0 check (minimo >= 0),
  costo_unitario numeric(10,2) check (costo_unitario >= 0),
  proveedor text check (length(proveedor) <= 120),
  codigo text check (length(codigo) <= 60),
  ubicacion text check (length(ubicacion) <= 80),
  notas text check (length(notas) <= 500),
  activo boolean not null default true,
  creado_en timestamptz not null default now(),
  actualizado_en timestamptz not null default now()
);
create index on public.productos (clinica_id);

create table public.movimientos_inventario (
  id uuid primary key default gen_random_uuid(),
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  producto_id uuid not null references public.productos(id) on delete cascade,
  tipo text not null check (tipo in ('entrada', 'salida', 'ajuste')),
  cantidad numeric(10,2) not null check (cantidad <> 0),     -- entrada/salida > 0; ajuste con signo
  costo_unitario numeric(10,2) check (costo_unitario >= 0),
  nota text check (length(nota) <= 300),
  paciente_id uuid references public.pacientes(id) on delete set null,
  stock_resultante numeric(10,2),
  registrado_por uuid not null default auth.uid() references public.perfiles(id) on delete restrict,
  creado_en timestamptz not null default now(),
  check (tipo = 'ajuste' or cantidad > 0)
);
create index on public.movimientos_inventario (producto_id, creado_en desc);
create index on public.movimientos_inventario (clinica_id);
create index on public.movimientos_inventario (paciente_id);
create index on public.movimientos_inventario (registrado_por);

-- Aplica el movimiento al stock (sin dejarlo negativo) y guarda cómo quedó.
create or replace function private.aplicar_movimiento() returns trigger
language plpgsql security definer set search_path = '' as $$
declare p public.productos; nuevo numeric;
begin
  select * into p from public.productos where id = new.producto_id for update;
  if p.clinica_id is distinct from new.clinica_id then
    raise exception 'El producto no es de esta clínica.';
  end if;
  nuevo := p.stock + case new.tipo when 'entrada' then new.cantidad when 'salida' then -new.cantidad else new.cantidad end;
  if nuevo < 0 then
    raise exception 'Solo hay % % de %.', trim_scale(p.stock), p.unidad, p.nombre;
  end if;
  update public.productos set stock = nuevo,
    costo_unitario = case when new.tipo = 'entrada' and new.costo_unitario is not null then new.costo_unitario else costo_unitario end,
    actualizado_en = now()
  where id = p.id;
  new.stock_resultante := nuevo;
  new.registrado_por := auth.uid();
  new.creado_en := now();
  return new;
end $$;
revoke execute on function private.aplicar_movimiento() from public, authenticated;
create trigger movimientos_aplicar before insert on public.movimientos_inventario
  for each row execute function private.aplicar_movimiento();

create or replace function private.tocar_producto() returns trigger
language plpgsql set search_path = '' as $$
begin new.actualizado_en = now(); return new; end $$;
revoke execute on function private.tocar_producto() from public, authenticated;
create trigger productos_tocar before update on public.productos
  for each row execute function private.tocar_producto();

alter table public.productos enable row level security;
create policy "ver productos" on public.productos for select to authenticated
  using ((select private.consulta_expediente(clinica_id)));
create policy "alta producto" on public.productos for insert to authenticated
  with check ((select private.consulta_expediente(clinica_id)));
create policy "editar producto" on public.productos for update to authenticated
  using ((select private.consulta_expediente(clinica_id))) with check ((select private.consulta_expediente(clinica_id)));

alter table public.movimientos_inventario enable row level security;
create policy "ver movimientos" on public.movimientos_inventario for select to authenticated
  using ((select private.consulta_expediente(clinica_id)));
create policy "registrar movimiento" on public.movimientos_inventario for insert to authenticated
  with check ((select private.consulta_expediente(clinica_id)));

grant select on public.productos, public.movimientos_inventario to authenticated;
-- El stock no se escribe directo: se crea en 0 y cambia con movimientos.
grant insert (id, clinica_id, nombre, categoria, unidad, minimo, costo_unitario, proveedor, codigo, ubicacion, notas, activo) on public.productos to authenticated;
grant update (nombre, categoria, unidad, minimo, costo_unitario, proveedor, codigo, ubicacion, notas, activo) on public.productos to authenticated;
grant insert (id, clinica_id, producto_id, tipo, cantidad, costo_unitario, nota, paciente_id) on public.movimientos_inventario to authenticated;
grant all on public.productos, public.movimientos_inventario to service_role;
revoke all on public.productos, public.movimientos_inventario from anon;

-- Stock en tiempo real: la app escucha cambios de productos.
alter publication supabase_realtime add table public.productos;
