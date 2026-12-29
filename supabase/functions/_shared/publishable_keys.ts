export function isPublishableKey(key: unknown): key is string {
  return typeof key === "string" && key.startsWith("sb_publishable_");
}

export function parsePublishableKeys(raw: string | undefined): string[] {
  if (!raw) return [];
  try {
    const keys: unknown = JSON.parse(raw);
    return keys && typeof keys === "object" ? Object.values(keys).filter(isPublishableKey) : [];
  } catch {
    return [];
  }
}
