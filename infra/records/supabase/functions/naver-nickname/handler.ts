const origin = "https://gains-and-guide.vercel.app";
const cors = {
  "Access-Control-Allow-Origin": origin,
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Cache-Control": "no-store",
  "Content-Security-Policy": "default-src 'none'; frame-ancestors 'none'",
  "Vary": "Origin",
};

function reply(status: number, nickname: string | null = null) {
  // Distinguish consent without a usable nickname from a displayed profile.
  // Neither the profile contents nor credentials are logged.
  if (status === 200 && !nickname) return new Response(null, { status: 204, headers: cors });
  return Response.json({ nickname }, { status, headers: cors });
}

type Data = Record<string, unknown>;
function object(value: unknown): value is Data {
  return !!value && typeof value === "object" && !Array.isArray(value);
}

function naverSubjects(user: Data) {
  const subjects = new Set<string>();
  if (!Array.isArray(user.identities)) return subjects;
  for (const identity of user.identities) {
    if (!object(identity) || identity.provider !== "custom:naver") continue;
    const data = object(identity.identity_data) ? identity.identity_data : {};
    // Prefer the OIDC subject. Never use mutable user_metadata or identity_id.
    const subject = data.sub ?? data.provider_id ?? identity.provider_id ?? identity.id;
    if (typeof subject === "string" && subject.trim()) subjects.add(subject);
  }
  return subjects;
}

export function createNaverHandler(project: string, anonKey: string, fetcher = fetch) {
  return async (request: Request): Promise<Response> => {
    if (request.headers.get("origin") !== origin) return reply(403);
    if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
    if (request.method !== "POST") return reply(405);
    const authorization = request.headers.get("authorization");
    if (!authorization || !/^Bearer [A-Za-z0-9._~-]+$/i.test(authorization)) return reply(401);
    if (request.headers.get("content-type")?.split(";")[0].trim().toLowerCase() !== "application/json")
      return reply(415);
    if (Number(request.headers.get("content-length")) > 8192) return reply(413);
    const body: unknown = await request.json().catch(() => null);
    if (!object(body) || Object.keys(body).length !== 1 || typeof body.provider_token !== "string" ||
      !/^[A-Za-z0-9._~+/-]{1,4096}={0,2}$/.test(body.provider_token)) return reply(400);
    if (!project.startsWith("https://") || !anonKey) return reply(503);

    try {
      const options = { redirect: "error", cache: "no-store", signal: AbortSignal.timeout(5000) } as const;
      const auth = await fetcher(new URL("/auth/v1/user", project), {
        ...options, headers: { authorization, apikey: anonKey },
      });
      if (!auth.ok) return reply(auth.status >= 500 ? 502 : 401);
      const user: unknown = await auth.json();
      if (!object(user) || typeof user.id !== "string" || !user.id) return reply(401);
      const subjects = naverSubjects(user);
      if (!subjects.size) return reply(403);

      const profile = await fetcher("https://openapi.naver.com/v1/nid/me", {
        ...options, headers: { authorization: "Bearer " + body.provider_token },
      });
      if (!profile.ok) return reply(profile.status >= 500 ? 502 : 403);
      const result: unknown = await profile.json();
      if (!object(result) || result.resultcode !== "00" || !object(result.response)) return reply(502);
      const { id, nickname } = result.response;
      if (typeof id !== "string" || !subjects.has(id)) return reply(403);
      if (typeof nickname !== "string") return reply(200);
      const clean = nickname.normalize("NFC").replace(/\s+/gu, " ").replace(/[\p{Cc}\p{Cf}]/gu, "").trim();
      const label = Array.from(clean).slice(0, 32).join("").trim();
      if (!label || clean.includes("@") || clean === id || label === id || label === user.id) return reply(200);
      return reply(200, label);
    } catch {
      return reply(502);
    }
  };
}
