// r2-assets: the only server-side holder of the Cloudflare R2 credentials for
// public platform images (product photos, shop logo/cover, category images).
//
// Why an edge function and not the app: R2 uploads need a SigV4 signature, and
// a signature needs the secret. Shipping the secret inside the APK would hand
// write access to the bucket to anyone who unpacks it - the same mistake that
// put an R2 key in this repository before. So the app asks this function for a
// short-lived presigned PUT, uploads the bytes straight to R2 with it, and the
// secret never leaves this process.
//
// What this function does NOT touch: identity documents, driver documents,
// delivery proofs, chat attachments and campaign media stay on Supabase
// Storage. Those are private or signed, and a customer's papers must never sit
// behind a public CDN host.
//
// Shape of a call (POST, JSON body, caller's JWT required):
//   { "action": "put", "folder": "products" | "storefront", "content_type": "image/jpeg" }
//   { "action": "put", "folder": "categories", "category_id": "<uuid>", "content_type": "image/png" }
//   { "action": "delete", "url": "<public url this function handed out>" }
//
// "put" answers { key, upload_url, public_url, content_type, cache_control,
// expires_in }. The caller PUTs the bytes to upload_url with those two headers
// and stores public_url. Nothing is written to the database here: a URL only
// exists for the caller after its own PUT returned 200, so a half-finished
// upload can never be saved as a product image.
//
// Secrets (set once on the project, never in the repo):
//   R2_ACCOUNT_ID, R2_BUCKET, R2_ACCESS_KEY_ID, R2_SECRET_ACCESS_KEY
//
// The bucket's public origin is NOT a secret and NOT an environment variable:
// it is the column `r2_public_base` on the single row of public.platform_settings
// (the settings row this project already has), read here with the service key
// and read by the database gate (migration 1011) from the same row. One value,
// one place: the signer cannot hand out a URL the gate will then refuse, and
// moving the bucket to a custom domain is one UPDATE.
//
// verify_jwt is ON (config.toml): the gateway rejects an anonymous call before
// this code runs, and the handler still checks the caller's identity itself.
//
// KNOWN CONSTRAINT - today the configured origin is an r2.dev subdomain.
// `r2_public_base` holds a Cloudflare-managed r2.dev URL. Cloudflare documents that
// endpoint as "intended for non-production traffic", rate-limited, and without
// Cloudflare's cache, WAF or access controls; only a custom domain on a zone in
// the account gets those. So this path has no CDN cache and carries a rate
// limit. At the platform's current size - a closed trial in one village -
// neither is reachable, and it is the right answer today: a custom domain
// costs money, and there is none for fees until the platform earns.
// This is a constraint with a shape, not a task someone owes: when the account
// holds a domain, attach it to the bucket and UPDATE the `r2_public_base` row.
// Nothing in this file, the migration or the client changes, because the gate
// reads the same row and the client stores whatever URL this function returns.
// Until then, do not read the absence of a cache as a bug in this code.
//
// When the row is empty the function answers `not_configured`, and the app
// uploads to Supabase Storage exactly as it did before this function existed.
// Nothing is broken by an unset row; it only means R2 is not in use yet.

import { createClient } from "npm:@supabase/supabase-js@2.39.0";

const corsHeaders: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const ACCOUNT_ID = (Deno.env.get("R2_ACCOUNT_ID") ?? "").trim();
const BUCKET = (Deno.env.get("R2_BUCKET") ?? "").trim();
const ACCESS_KEY_ID = (Deno.env.get("R2_ACCESS_KEY_ID") ?? "").trim();
const SECRET_ACCESS_KEY = (Deno.env.get("R2_SECRET_ACCESS_KEY") ?? "").trim();
const SUPABASE_URL = (Deno.env.get("SUPABASE_URL") ?? "").trim();
const SUPABASE_ANON_KEY = (Deno.env.get("SUPABASE_ANON_KEY") ?? "").trim();
const SUPABASE_SERVICE_ROLE_KEY =
  (Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "").trim();

/// Matches maxUploadImageBytes in lib/core/utils/upload_content_type.dart.
const MAX_BYTES = 5 * 1024 * 1024;
/// Matches the image types uploadContentType() maps today.
const EXT_BY_TYPE: Record<string, string> = {
  "image/jpeg": "jpg",
  "image/png": "png",
  "image/webp": "webp",
};
const USER_FOLDERS = new Set(["products", "storefront"]);
/// Uploaded objects are never overwritten (the key carries a timestamp), so the
/// CDN may keep them forever. This is what makes a repeat view free and instant
/// on a cheap phone.
const CACHE_CONTROL = "public, max-age=31536000, immutable";
const EXPIRES_SECONDS = 900;
const REGION = "auto";
const SERVICE = "s3";

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

/// The bucket's public origin, from public.platform_settings.r2_public_base.
/// Empty means the bucket has no public origin yet, and the caller falls back
/// to Supabase. Read with the service key: the settings row is not readable by
/// an app session.
async function configuredPublicBase(): Promise<string | null> {
  const service = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, {
    auth: { persistSession: false },
  });
  const { data, error } = await service
    .from("platform_settings")
    .select("r2_public_base")
    .eq("id", "default")
    .maybeSingle();
  if (error) {
    console.error(`r2-assets: setting read failed: ${error.message}`);
    return null;
  }
  const raw = (data as Record<string, unknown> | null)?.["r2_public_base"];
  return String(raw ?? "").trim().replace(/\/+$/, "");
}

function configError(): string | null {
  if (!ACCOUNT_ID) return "R2_ACCOUNT_ID is not set";
  if (!BUCKET) return "R2_BUCKET is not set";
  if (!ACCESS_KEY_ID) return "R2_ACCESS_KEY_ID is not set";
  if (!SECRET_ACCESS_KEY) return "R2_SECRET_ACCESS_KEY is not set";
  if (!SUPABASE_SERVICE_ROLE_KEY) return "SUPABASE_SERVICE_ROLE_KEY is not set";
  return null;
}

// ─── SigV4 (WebCrypto) ──────────────────────────────────────────────────────

const encoder = new TextEncoder();

async function sha256Hex(input: string | Uint8Array): Promise<string> {
  const bytes = typeof input === "string" ? encoder.encode(input) : input;
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return toHex(new Uint8Array(digest));
}

function toHex(bytes: Uint8Array): string {
  return Array.from(bytes).map((b) => b.toString(16).padStart(2, "0")).join("");
}

async function hmac(key: ArrayBuffer | Uint8Array, data: string): Promise<ArrayBuffer> {
  const cryptoKey = await crypto.subtle.importKey(
    "raw",
    key,
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  return await crypto.subtle.sign("HMAC", cryptoKey, encoder.encode(data));
}

async function signingKey(dateStamp: string): Promise<ArrayBuffer> {
  const kDate = await hmac(encoder.encode(`AWS4${SECRET_ACCESS_KEY}`), dateStamp);
  const kRegion = await hmac(kDate, REGION);
  const kService = await hmac(kRegion, SERVICE);
  return await hmac(kService, "aws4_request");
}

function amzDates(): { amzDate: string; dateStamp: string } {
  const amzDate = new Date().toISOString().replace(/[:-]|\.\d{3}/g, "");
  return { amzDate, dateStamp: amzDate.slice(0, 8) };
}

function canonicalUriFor(key: string): string {
  // R2 signs the URI-encoded path; '/' between segments stays literal.
  const encoded = key.split("/").map((s) => encodeURIComponent(s)).join("/");
  return `/${BUCKET}/${encoded}`;
}

function host(): string {
  return `${ACCOUNT_ID}.r2.cloudflarestorage.com`;
}

/// Presigned PUT for one object. Only `host` is signed: the caller still sends
/// Content-Type and Cache-Control, which R2 stores on the object but does not
/// authenticate, so a header the HTTP client normalises can never break a
/// signature.
async function presignPut(key: string): Promise<string> {
  const { amzDate, dateStamp } = amzDates();
  const scope = `${dateStamp}/${REGION}/${SERVICE}/aws4_request`;
  const query: Record<string, string> = {
    "X-Amz-Algorithm": "AWS4-HMAC-SHA256",
    "X-Amz-Credential": `${ACCESS_KEY_ID}/${scope}`,
    "X-Amz-Date": amzDate,
    "X-Amz-Expires": String(EXPIRES_SECONDS),
    "X-Amz-SignedHeaders": "host",
  };
  const canonicalQuery = Object.keys(query)
    .sort()
    .map((k) => `${encodeURIComponent(k)}=${encodeURIComponent(query[k])}`)
    .join("&");
  const canonicalHeaders = `host:${host()}\n`;
  const canonicalRequest = [
    "PUT",
    canonicalUriFor(key),
    canonicalQuery,
    canonicalHeaders,
    "host",
    "UNSIGNED-PAYLOAD",
  ].join("\n");
  const stringToSign = [
    "AWS4-HMAC-SHA256",
    amzDate,
    scope,
    await sha256Hex(canonicalRequest),
  ].join("\n");
  const signature = toHex(
    new Uint8Array(await hmac(await signingKey(dateStamp), stringToSign)),
  );
  return `https://${host()}${canonicalUriFor(key)}?${canonicalQuery}&X-Amz-Signature=${signature}`;
}

/// Header-signed request (not a presigned URL) for the calls this function
/// makes itself: DELETE today.
async function signedRequest(
  method: string,
  key: string,
): Promise<Response> {
  const { amzDate, dateStamp } = amzDates();
  const scope = `${dateStamp}/${REGION}/${SERVICE}/aws4_request`;
  const payloadHash = await sha256Hex(new Uint8Array());
  const headers: Record<string, string> = {
    host: host(),
    "x-amz-content-sha256": payloadHash,
    "x-amz-date": amzDate,
  };
  const signedHeaders = Object.keys(headers).sort();
  const canonicalHeaders = signedHeaders
    .map((h) => `${h}:${headers[h]}\n`)
    .join("");
  const canonicalRequest = [
    method,
    canonicalUriFor(key),
    "",
    canonicalHeaders,
    signedHeaders.join(";"),
    payloadHash,
  ].join("\n");
  const stringToSign = [
    "AWS4-HMAC-SHA256",
    amzDate,
    scope,
    await sha256Hex(canonicalRequest),
  ].join("\n");
  const signature = toHex(
    new Uint8Array(await hmac(await signingKey(dateStamp), stringToSign)),
  );
  const authorization =
    `AWS4-HMAC-SHA256 Credential=${ACCESS_KEY_ID}/${scope}, ` +
    `SignedHeaders=${signedHeaders.join(";")}, Signature=${signature}`;
  return await fetch(`https://${host()}${canonicalUriFor(key)}`, {
    method,
    headers: { ...headers, Authorization: authorization },
  });
}

// ─── Keys ───────────────────────────────────────────────────────────────────

function objectKey(
  userId: string,
  folder: string,
  categoryId: string | null,
  contentType: string,
): string {
  const ext = EXT_BY_TYPE[contentType];
  const unique = `${Date.now()}_${crypto.randomUUID().slice(0, 8)}`;
  if (folder === "categories") {
    return `categories/${categoryId}/${unique}.${ext}`;
  }
  return `${userId}/${folder}/${unique}.${ext}`;
}

/// Only a URL this function itself handed out may be deleted: the prefix is
/// the bucket's own public origin, so a caller cannot aim a delete at another
/// host or walk out of the bucket.
function keyFromPublicUrl(url: string, publicBase: string): string | null {
  if (!publicBase) return null;
  const prefix = `${publicBase}/`;
  if (!url.startsWith(prefix)) return null;
  const rest = url.slice(prefix.length).split("?")[0];
  if (!rest || rest.includes("..")) return null;
  return rest.split("/").map((s) => decodeURIComponent(s)).join("/");
}

// ─── Handler ────────────────────────────────────────────────────────────────

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (req.method !== "POST") {
    return json({ error: "method_not_allowed" }, 405);
  }

  const missing = configError();
  if (missing) {
    console.error(`r2-assets: ${missing}`);
    return json({ error: "not_configured", detail: missing }, 500);
  }

  // Empty row = R2 is not in use yet. The app treats this answer as "use the
  // Supabase path", not as an error to show anyone.
  const publicBase = await configuredPublicBase();
  if (!publicBase) {
    return json(
      { error: "not_configured", detail: "platform_settings.r2_public_base is empty" },
      503,
    );
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  if (!authHeader) return json({ error: "unauthorized" }, 401);

  const client = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false },
  });
  const { data: userData, error: userError } = await client.auth.getUser();
  const user = userData?.user;
  if (userError || !user) return json({ error: "unauthorized" }, 401);

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json({ error: "bad_json" }, 400);
  }

  const action = String(body.action ?? "");

  if (action === "put") {
    const folder = String(body.folder ?? "");
    const contentType = String(body.content_type ?? "").toLowerCase();
    const size = Number(body.size ?? 0);

    if (!EXT_BY_TYPE[contentType]) {
      return json({ error: "unsupported_type" }, 400);
    }
    if (!Number.isFinite(size) || size <= 0 || size > MAX_BYTES) {
      return json({ error: "invalid_size", max_bytes: MAX_BYTES }, 400);
    }

    let categoryId: string | null = null;
    if (folder === "categories") {
      categoryId = String(body.category_id ?? "");
      if (!/^[0-9a-f-]{36}$/i.test(categoryId)) {
        return json({ error: "invalid_category" }, 400);
      }
      // Category images are a platform surface: only the owner may replace one
      // (the same gate the storage policy in migration 456 applied).
      const { data: isOwner, error: ownerError } = await client.rpc(
        "_is_owner_uid",
        { p_uid: user.id },
      );
      if (ownerError) {
        console.error(`r2-assets: owner check failed: ${ownerError.message}`);
        return json({ error: "owner_check_failed" }, 500);
      }
      if (isOwner !== true) return json({ error: "not_owner" }, 403);
    } else if (!USER_FOLDERS.has(folder)) {
      return json({ error: "unsupported_folder" }, 400);
    }

    const key = objectKey(user.id, folder, categoryId, contentType);
    const uploadUrl = await presignPut(key);
    return json({
      key,
      upload_url: uploadUrl,
      public_url: `${publicBase}/${key}`,
      content_type: contentType,
      cache_control: CACHE_CONTROL,
      expires_in: EXPIRES_SECONDS,
    });
  }

  if (action === "delete") {
    const key = keyFromPublicUrl(String(body.url ?? ""), publicBase);
    if (!key) return json({ error: "not_our_url" }, 400);
    // Owner-scoped keys only: <uid>/... or categories/... (owner already
    // proven by the admin surface). A member must not delete another member's
    // image by pasting its URL.
    if (!key.startsWith(`${user.id}/`)) {
      const { data: isOwner } = await client.rpc("_is_owner_uid", {
        p_uid: user.id,
      });
      if (isOwner !== true) return json({ error: "not_owner" }, 403);
    }
    const res = await signedRequest("DELETE", key);
    if (!res.ok && res.status !== 404) {
      const detail = await res.text();
      console.error(`r2-assets: delete ${key} -> ${res.status} ${detail}`);
      return json({ error: "delete_failed", status: res.status }, 502);
    }
    return json({ deleted: true, key });
  }

  return json({ error: "unsupported_action" }, 400);
});
