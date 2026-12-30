import { createNaverHandler } from "./handler.ts";

Deno.serve(createNaverHandler(
  Deno.env.get("SUPABASE_URL") ?? "",
  Deno.env.get("SUPABASE_ANON_KEY") ?? "",
));
