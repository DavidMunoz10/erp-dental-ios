// Cuestionario de historia clínica que el paciente abre desde un link (sin cuenta).
// El link lleva un token; aquí se busca por su hash. Sirve una sola vez y caduca.
// No devuelve datos del paciente más allá de su primer nombre, para que un link reenviado no exponga nada.
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2.45.4";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

async function sha256(texto: string) {
  const bytes = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(texto));
  return Array.from(new Uint8Array(bytes)).map((b) => b.toString(16).padStart(2, "0")).join("");
}

// Claves permitidas. Lo que no esté aquí se descarta.
const PADECIMIENTOS = [
  "cancer", "anemia", "epilepsia", "hepatitis", "diabetes", "leucemia", "vih", "renal", "nervios",
  "hipertension", "hipotension", "artritis", "desmayos", "gastritis", "cardiopatia", "moretones",
  "transfusiones", "fiebre_reumatica", "coagulacion", "asma", "tiroides",
];
const FAMILIARES = ["diabetes", "corazon", "hipertension", "cancer"];
const TEXTOS = [
  "nombre_completo", "correo", "contacto_emergencia_nombre", "contacto_emergencia_telefono",
  "otros_padecimientos", "tratamiento_cual", "alergias_cual", "problemas_dentales", "motivo_consulta",
  "rfc", "razon_social", "codigo_postal_fiscal", "regimen_fiscal", "correo_factura", "firmante",
];
const BOOLEANOS = ["tratamiento_medico", "alergias", "fuma", "embarazada", "lactancia", "factura", "acepta_privacidad", "acepta_veracidad"];
const OPCIONES: Record<string, string[]> = {
  sexo: ["femenino", "masculino", "otro"],
  como_nos_conocio: ["recomendacion", "redes_sociales", "google", "paso_por_la_clinica", "otro"],
  estado_salud: ["bueno", "regular", "malo"],
};

function limpiar(r: Record<string, any>) {
  const out: Record<string, any> = {};
  for (const k of TEXTOS) {
    if (typeof r[k] === "string" && r[k].trim()) out[k] = r[k].trim().slice(0, 1000);
  }
  for (const k of BOOLEANOS) if (typeof r[k] === "boolean") out[k] = r[k];
  for (const [k, ops] of Object.entries(OPCIONES)) if (ops.includes(r[k])) out[k] = r[k];
  if (typeof r.fecha_nacimiento === "string" && /^\d{4}-\d{2}-\d{2}$/.test(r.fecha_nacimiento)) {
    out.fecha_nacimiento = r.fecha_nacimiento;
  }
  const p: Record<string, boolean> = {};
  for (const k of PADECIMIENTOS) if (typeof r.padecimientos?.[k] === "boolean") p[k] = r.padecimientos[k];
  out.padecimientos = p;
  out.familiares = Array.isArray(r.familiares) ? r.familiares.filter((f: unknown) => FAMILIARES.includes(f as string)) : [];
  return out;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false },
  });

  let token = "";
  let body: Record<string, any> = {};
  if (req.method === "GET") {
    token = new URL(req.url).searchParams.get("t") ?? "";
  } else if (req.method === "POST") {
    try { body = await req.json(); } catch { return json({ error: "Solicitud inválida." }, 400); }
    token = typeof body.t === "string" ? body.t : "";
  } else {
    return json({ error: "Método no permitido." }, 405);
  }
  if (!/^[A-Za-z0-9_-]{20,64}$/.test(token)) return json({ estado: "invalido" }, 404);

  const { data: c, error } = await db.from("cuestionarios")
    .select("id, paciente_id, clinica_id, expira_en, abierto_en, enviado_en")
    .eq("token_hash", await sha256(token)).maybeSingle();
  if (error) return json({ error: "No se pudo consultar." }, 500);
  if (!c) return json({ estado: "invalido" }, 404);
  if (c.enviado_en) return json({ estado: "enviado" });
  if (new Date(c.expira_en) <= new Date()) return json({ estado: "caducado" });

  if (req.method === "GET") {
    if (!c.abierto_en) await db.from("cuestionarios").update({ abierto_en: new Date().toISOString() }).eq("id", c.id);
    const [{ data: p }, { data: cl }] = await Promise.all([
      db.from("pacientes").select("nombre").eq("id", c.paciente_id).maybeSingle(),
      db.from("clinicas").select("nombre").eq("id", c.clinica_id).maybeSingle(),
    ]);
    return json({ estado: "abierto", nombre: p?.nombre ?? "", clinica: cl?.nombre ?? "Diseño Dental", expira_en: c.expira_en });
  }

  // POST: enviar respuestas.
  const r = body.respuestas;
  if (!r || typeof r !== "object") return json({ error: "Faltan las respuestas." }, 400);
  const respuestas = limpiar(r);
  if (respuestas.acepta_privacidad !== true || respuestas.acepta_veracidad !== true) {
    return json({ error: "Debes aceptar el aviso de privacidad y confirmar que la información es verdadera." }, 400);
  }
  const firma = body.firma;
  if (typeof firma !== "string" || !firma.startsWith("data:image/png;base64,") || firma.length > 400_000) {
    return json({ error: "Falta la firma." }, 400);
  }

  // Solo se acepta si nadie lo envió antes y no ha caducado (evita doble envío).
  const { data: ok, error: e2 } = await db.from("cuestionarios")
    .update({ respuestas, firma, enviado_en: new Date().toISOString() })
    .eq("id", c.id).is("enviado_en", null).gt("expira_en", new Date().toISOString())
    .select("id");
  if (e2) return json({ error: "No se pudo guardar." }, 500);
  if (!ok?.length) return json({ estado: "enviado" });
  return json({ estado: "recibido" });
});
