import { createClient } from "npm:@supabase/supabase-js@2";

const headers = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "content-type, x-session-token",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
  "Content-Type": "application/json; charset=utf-8",
  "X-Content-Type-Options": "nosniff",
};
const reply = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers });

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers });
  if (req.method !== "POST") return reply({ ok: false, error: "Método inválido." }, 405);
  try {
    // Bound the stream even if Content-Length is absent or forged.
    const reader = req.body?.getReader();
    if (!reader) return reply({ ok: false, error: "Corpo inválido." }, 400);
    const chunks: Uint8Array[] = [];
    let size = 0;
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > 8192) {
        await reader.cancel();
        return reply({ ok: false, error: "Requisição muito grande." }, 413);
      }
      chunks.push(value);
    }
    const bytes = new Uint8Array(size);
    let offset = 0;
    for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.length; }
    const body = JSON.parse(new TextDecoder().decode(bytes));
    const allowed = ["login", "logout", "snapshot", "record", "review", "create_user",
      "delete_user", "reset_password", "sectors", "purge"];
    if (!body || !allowed.includes(body.action) || typeof body.data !== "object" ||
      body.data === null || Array.isArray(body.data)) {
      return reply({ ok: false, error: "Requisição inválida." }, 400);
    }
    const url = Deno.env.get("SUPABASE_URL");
    const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !key) return reply({ ok: false, error: "Serviço indisponível." }, 503);
    const db = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });
    const { data, error } = await db.rpc("refluxos_api", {
      p_action: body.action, p_token: req.headers.get("x-session-token") ?? "",
      // Cloudflare supplies this trusted header before invoking the function.
      // Always overwrite client input so callers cannot choose their own bucket.
      p_data: body.action === "login"
        ? { ...body.data, _client_ip: req.headers.get("cf-connecting-ip") ?? "" }
        : body.data,
    });
    // Never log credentials, tokens, request bodies or database errors.
    if (error) return reply({ ok: false, error: "Não foi possível concluir a operação." }, 500);
    return reply(data);
  } catch {
    return reply({ ok: false, error: "Requisição inválida ou serviço indisponível." }, 400);
  }
});
