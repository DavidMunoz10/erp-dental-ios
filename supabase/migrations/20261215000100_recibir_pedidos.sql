-- Recibir pedidos con foto de la nota del proveedor.
-- 1) equivalencias_inventario: cómo se llama cada producto en la nota ("PASTILLA HT EMAX IVOCLAR HTA3")
--    y a qué producto del inventario corresponde; factor = cuántas unidades del inventario trae cada una de la nota.
-- 2) movimientos_inventario.referencia: folio de la nota, para avisar si ya se registró.

create table public.equivalencias_inventario (
  id uuid primary key default gen_random_uuid(),
  clinica_id uuid not null references public.clinicas(id) on delete cascade,
  clave text not null check (length(clave) between 1 and 300),
  producto_id uuid not null references public.productos(id) on delete cascade,
  factor numeric(10,2) not null default 1 check (factor > 0),
  actualizado_en timestamptz not null default now(),
  unique (clinica_id, clave)
);
create index on public.equivalencias_inventario (producto_id);

create or replace function private.antes_de_equivalencia() returns trigger
language plpgsql set search_path = '' as $$
begin
  if not exists (select 1 from public.productos p where p.id = new.producto_id and p.clinica_id = new.clinica_id) then
    raise exception 'El producto no es de esta clínica.';
  end if;
  new.actualizado_en := now();
  return new;
end $$;
revoke execute on function private.antes_de_equivalencia() from public, authenticated;
create trigger equivalencias_antes before insert or update on public.equivalencias_inventario
  for each row execute function private.antes_de_equivalencia();

alter table public.equivalencias_inventario enable row level security;
create policy "ver equivalencias" on public.equivalencias_inventario for select to authenticated
  using ((select private.consulta_expediente(clinica_id)));
create policy "crear equivalencia" on public.equivalencias_inventario for insert to authenticated
  with check ((select private.consulta_expediente(clinica_id)));
create policy "cambiar equivalencia" on public.equivalencias_inventario for update to authenticated
  using ((select private.consulta_expediente(clinica_id))) with check ((select private.consulta_expediente(clinica_id)));

grant select on public.equivalencias_inventario to authenticated;
grant insert (id, clinica_id, clave, producto_id, factor) on public.equivalencias_inventario to authenticated;
-- clinica_id y clave van en el update porque el upsert los reescribe; el RLS y el trigger impiden mover a otra clínica.
grant update (clinica_id, clave, producto_id, factor) on public.equivalencias_inventario to authenticated;
grant all on public.equivalencias_inventario to service_role;
revoke all on public.equivalencias_inventario from anon;

alter table public.movimientos_inventario add column referencia text check (length(referencia) <= 60);
create index on public.movimientos_inventario (clinica_id, referencia) where referencia is not null;
grant insert (referencia) on public.movimientos_inventario to authenticated;
