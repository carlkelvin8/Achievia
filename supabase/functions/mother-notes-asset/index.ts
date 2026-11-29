// Deploy with --no-verify-jwt: browser GET/HEAD cannot send the app JWT.
// POST validates the JWT itself. GET/HEAD validate the HMAC token.
// POST with a user JWT issues a 60-second signed proxy URL. GET and HEAD
// re-check entitlement on every request, so revocation takes effect even if
// a URL was already issued. Never expose a Supabase Storage signed URL here:
// its CDN cache can outlive the signing token.
import { createClient } from 'npm:@supabase/supabase-js@2';
import { signMotherNotesToken, verifyMotherNotesToken } from
  '../_shared/mother_notes_token.ts';

const noStore = {
  'Cache-Control': 'private, no-store, max-age=0',
  'Pragma': 'no-cache',
  'X-Content-Type-Options': 'nosniff',
};
function json(status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), {
    status, headers: { ...noStore, 'Content-Type': 'application/json' },
  });
}
function contentType(path: string): string {
  const ext = path.split('.').pop()?.toLowerCase();
  return ext === 'pdf' ? 'application/pdf'
    : ext === 'png' ? 'image/png'
    : ext === 'jpg' || ext === 'jpeg' ? 'image/jpeg'
    : ext === 'webp' ? 'image/webp'
    : ext === 'docx'
    ? 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
    : 'application/octet-stream';
}

Deno.serve(async (request: Request) => {
  const url = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  const signingSecret = Deno.env.get('MOTHER_NOTES_SIGNING_SECRET') ?? '';
  if (!url || !anonKey || !serviceKey || signingSecret.length < 32) {
    return json(503, { error: 'not_configured' });
  }
  const admin = createClient(url, serviceKey, { auth: { persistSession: false } });

  if (request.method === 'POST') {
    const token = /^Bearer\s+(.+)$/i.exec(request.headers.get('Authorization') ?? '')?.[1];
    if (!token) return json(401, { error: 'unauthorized' });
    let body: Record<string, unknown>;
    try { body = await request.json(); }
    catch { return json(400, { error: 'invalid_request' }); }
    const moduleId = body?.module_id;
    const kind = body?.kind;
    if (!Number.isSafeInteger(moduleId) || (moduleId as number) <= 0 ||
        (kind !== 'file' && kind !== 'image')) {
      return json(400, { error: 'invalid_request' });
    }
    const identity = await admin.auth.getUser(token);
    if (identity.error || !identity.data.user) return json(401, { error: 'unauthorized' });
    const user = createClient(url, anonKey, {
      global: { headers: { Authorization: `Bearer ${token}` } },
      auth: { persistSession: false },
    });
    const { data: path, error } = await user.rpc('get_mother_notes_asset', {
      p_module_id: moduleId, p_kind: kind,
    });
    if (error) return json(503, { error: 'temporarily_unavailable' });
    if (typeof path !== 'string' || !path) {
      return json(404, { error: 'asset_unavailable' });
    }
    const expiresAt = Math.floor(Date.now() / 1000) + 60;
    const signed = await signMotherNotesToken({
      userId: identity.data.user.id, moduleId: moduleId as number,
      kind: kind as 'file' | 'image', expiresAt,
    }, signingSecret);
    const downloadUrl = new URL(request.url);
    downloadUrl.search = '';
    downloadUrl.searchParams.set('token', signed);
    return json(200, { url: downloadUrl.toString(), expires_in: 60 });
  }

  if (request.method !== 'GET' && request.method !== 'HEAD') {
    return json(405, { error: 'method_not_allowed' });
  }
  const signed = new URL(request.url).searchParams.get('token') ?? '';
  const claim = await verifyMotherNotesToken(
    signed, signingSecret, Math.floor(Date.now() / 1000));
  if (!claim) return json(401, { error: 'invalid_or_expired_token' });
  const { data: path, error } = await admin.rpc('get_authorized_mother_notes_asset', {
    p_user_id: claim.userId, p_module_id: claim.moduleId, p_kind: claim.kind,
  });
  if (error) return json(503, { error: 'temporarily_unavailable' });
  if (typeof path !== 'string' || !path) {
    return json(403, { error: 'access_revoked' });
  }
  if (request.method === 'HEAD') {
    return new Response(null, {
      status: 200, headers: { ...noStore, 'Content-Type': contentType(path) },
    });
  }
  const { data: blob, error: downloadError } = await admin.storage
    .from('mother-notes').download(path);
  if (downloadError || !blob) return json(503, { error: 'asset_unavailable' });
  return new Response(blob.stream(), {
    status: 200,
    headers: {
      ...noStore,
      'Content-Type': contentType(path),
      'Content-Disposition': `inline; filename="module-${claim.moduleId}.${path.split('.').pop()?.replace(/[^a-zA-Z0-9]/g, '') || 'bin'}"`,
    },
  });
});
