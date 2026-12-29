import { createFoodHandler } from "./handler.ts";
import { parsePublishableKeys } from "../_shared/publishable_keys.ts";

const handler = createFoodHandler({
  apiKey: () => Deno.env.get("MFDS_API_KEY") ?? "",
  previousCatalogKey: Deno.env.get("PREVIOUS_FOOD_PUBLISHABLE_KEY"),
  publishableKeys: () => parsePublishableKeys(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS")),
});

Deno.serve(handler);
