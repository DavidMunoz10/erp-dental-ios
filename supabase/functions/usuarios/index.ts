// Alta y gestión de usuarios sin correo (usuario + PIN/contraseña).
// Por dentro Supabase Auth usa un correo sintético: <usuario>@diseno-dental.local
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2.45.4";

const DOMINIO = "diseno-dental.local";
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

const ROLES = ["admin", "recepcion", "doctor", "asistente"];
const usuarioValido = (u: string) => /^[a-z0-9._-]{3,30}$/.test(u);
const pinValido = (p: string) => typeof p === "string" && p.length >= 4 && p.length <= 64;
// Supabase pide mínimo 6 caracteres; el PIN de 4 dígitos se extiende igual que en la app.
const clave = (pin: string) => `dd-pin-${pin}`;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false },
  });

  let body: Record<string, any> = {};
  try { body = await req.json(); } catch { /* vacío */ }
  const accion = body.accion as string;

  const { count, error: errConteo } = await admin.from("perfiles").select("id", { count: "exact", head: true });
  if (errConteo || count === null) return json({ error: "No se pudo consultar la base de datos." }, 500);
  const sinUsuarios = count === 0;

  if (accion === "estado") return json({ requiere_configuracion: sinUsuarios });

  async function crearUsuario(usuario: string, nombre: string, pin: string, rol: string, clinicaId: string, doctorId?: string | null) {
    usuario = (usuario ?? "").trim().toLowerCase();
    if (!usuarioValido(usuario)) return json({ error: "Usuario inválido: 3 a 30 letras minúsculas, números, punto o guion." }, 400);
    if (!pinValido(pin)) return json({ error: "El PIN o contraseña debe tener al menos 4 caracteres." }, 400);
    if (!ROLES.includes(rol)) return json({ error: "Rol inválido." }, 400);
    if (!nombre?.trim()) return json({ error: "Falta el nombre." }, 400);

    const { data: creado, error } = await admin.auth.admin.createUser({
      email: `${usuario}@${DOMINIO}`, password: clave(pin), email_confirm: true,
      user_metadata: { usuario, nombre },
    });
    if (error) {
      const msg = /already|registered|exists/i.test(error.message) ? "Ese usuario ya existe." : error.message;
      return json({ error: msg }, 400);
    }
    const { error: e2 } = await admin.from("perfiles").insert({
      id: creado.user.id, clinica_id: clinicaId, usuario, nombre: nombre.trim(), rol, doctor_id: doctorId ?? null,
    });
    if (e2) {
      await admin.auth.admin.deleteUser(creado.user.id);
      return json({ error: e2.message }, 400);
    }
    return json({ ok: true, id: creado.user.id });
  }

  if (accion === "configurar_inicial") {
    if (!sinUsuarios) return json({ error: "La clínica ya tiene usuarios." }, 403);
    const { data: clinica } = await admin.from("clinicas").select("id").order("creado_en").limit(1).single();
    if (!clinica) return json({ error: "No hay clínica." }, 500);
    return await crearUsuario(body.usuario, body.nombre, body.pin, "admin", clinica.id);
  }

  // A partir de aquí: solo administradores autenticados.
  const token = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  const { data: quien } = await admin.auth.getUser(token);
  if (!quien?.user) return json({ error: "No autenticado." }, 401);
  const { data: perfil } = await admin.from("perfiles").select("clinica_id, rol, activo").eq("id", quien.user.id).single();
  if (!perfil || !perfil.activo || perfil.rol !== "admin") return json({ error: "Solo un administrador puede hacer esto." }, 403);

  if (accion === "crear") {
    if (body.doctor_id) {
      const { data: doc } = await admin.from("doctores").select("clinica_id").eq("id", body.doctor_id).single();
      if (!doc || doc.clinica_id !== perfil.clinica_id) return json({ error: "Doctor inválido." }, 400);
    }
    return await crearUsuario(body.usuario, body.nombre, body.pin, body.rol, perfil.clinica_id, body.doctor_id);
  }

  if (accion === "cambiar_pin") {
    if (!pinValido(body.pin)) return json({ error: "El PIN o contraseña debe tener al menos 4 caracteres." }, 400);
    const { data: objetivo } = await admin.from("perfiles").select("clinica_id").eq("id", body.id).single();
    if (!objetivo || objetivo.clinica_id !== perfil.clinica_id) return json({ error: "Usuario inválido." }, 400);
    const { error } = await admin.auth.admin.updateUserById(body.id, { password: clave(body.pin) });
    if (error) return json({ error: error.message }, 400);
    return json({ ok: true });
  }

  return json({ error: "Acción desconocida." }, 400);
});
