import { createFoodHandler } from "./handler.ts";

const handler = createFoodHandler({
  apiKey: () => Deno.env.get("MFDS_API_KEY") ?? "",
  previousCatalogKey: Deno.env.get("PREVIOUS_FOOD_PUBLISHABLE_KEY"),
  publishableKeys: () => {
    try {
      return Object.values(JSON.parse(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS") ?? "{}"))
        .filter((key): key is string => typeof key === "string" && key.startsWith("sb_publishable_"));
    } catch {
      return [];
    }
  },
});

Deno.serve(handler);
