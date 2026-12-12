-- Un doctor no puede tener dos procedimientos con el mismo nombre
-- (sin distinguir mayúsculas, acentos ni espacios al inicio o al final).
create unique index precios_doctor_nombre_unico on public.precios
  (doctor_id, translate(lower(trim(nombre)), 'áéíóúüñ', 'aeiouun'));
