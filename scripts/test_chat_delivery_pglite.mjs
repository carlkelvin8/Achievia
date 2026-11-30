// Local PostgreSQL regression test; never connects to the hosted project.
// Uses the same optional PGlite test runtime as test_paymongo_payments_pglite.mjs.
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
const { PGlite } = createRequire(import.meta.url)('@electric-sql/pglite');
const db = new PGlite();
const read = (name) => readFileSync(new URL('../supabase/migrations/' + name, import.meta.url), 'utf8');
const A = '00000000-0000-0000-0000-000000000001';
const B = '00000000-0000-0000-0000-000000000002';
const C = '00000000-0000-0000-0000-000000000003';
const CHAT = '00000000-0000-0000-0000-000000000004';
const EMPTY = '00000000-0000-0000-0000-000000000005';
let passed = 0;
const ok = (message) => { passed++; console.log('PASS:', message); };
async function as(user, query, role = 'authenticated') {
  await db.exec(`set role ${role}; select set_config('request.jwt.claim.sub','${user ?? ''}',false);`);
  try { return (await db.query(query)).rows; }
  finally { await db.exec('reset role;'); }
}
async function denied(promise, fragment) {
  await assert.rejects(promise, (error) => String(error.message).includes(fragment));
}
try {
  await db.exec(`
    create schema auth;
    create role anon nologin; create role authenticated nologin;
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid; $$;
    grant usage on schema public,auth to anon,authenticated;
    alter default privileges in schema public grant all on tables to anon,authenticated;
    create table public.profiles(id uuid primary key);
    insert into profiles values ('${A}'),('${B}'),('${C}');
    create publication supabase_realtime;
  `);
  await db.exec(read('20260605000000_add_chat_tables.sql').replace('create extension if not exists "pgcrypto";', ''));
  const security = read('20261001000000_production_security.sql');
  await db.exec(security.slice(security.indexOf('-- Direct conversations'), security.indexOf('-- Typing events')));
  const patch = read('20261107000000_chat_unread_and_realtime.sql');
  await db.exec(patch); await db.exec(patch);
  const cursorPatch = read('20261108000000_chat_read_cursor.sql');
  await db.exec(cursorPatch); await db.exec(cursorPatch);
  ok('migration applies and can be reapplied');
  await db.exec(`insert into chat_conversations(id,type) values ('${CHAT}','direct'),('${EMPTY}','direct');
    insert into chat_members(conversation_id,profile_id) values
      ('${CHAT}','${A}'),('${CHAT}','${B}'),('${EMPTY}','${B}'),('${EMPTY}','${C}');`);
  const counts = async (user) => Object.fromEntries((await as(user, 'select * from get_chat_unread_counts()')).map(r => [r.conversation_id, Number(r.unread_count)]));
  assert.equal((await counts(B))[EMPTY], 0);
  assert.equal((await as(B, `select * from chat_messages where conversation_id='${EMPTY}'`)).length, 0);
  ok('genuinely empty conversation has no messages and zero unread');
  const send = async (body) => (await as(A, `insert into chat_messages(conversation_id,sender_id,body) values ('${CHAT}','${A}','${body}') returning id,created_at`))[0];
  const first = await send('one');
  assert.equal((await counts(B))[CHAT], 1);
  assert.equal((await counts(A))[CHAT], 0);
  assert.equal((await as(B, `select body from chat_messages where conversation_id='${CHAT}' order by created_at,id`))[0].body, 'one');
  ok('A sends persistent history visible to B; only B has unread');
  const mark = (user, id, chat = CHAT) => as(user, `select mark_chat_read('${chat}','${id}')`);
  await mark(B, first.id); await mark(B, first.id);
  assert.equal((await counts(B))[CHAT], 0);
  ok('reading is persisted and duplicate read receipts are idempotent');
  const second = await send('two');
  await mark(B, first.id);
  assert.equal((await counts(B))[CHAT], 1);
  ok('a delayed read receipt cannot consume a concurrently arriving message');
  await mark(B, second.id); await mark(B, first.id);
  assert.equal((await counts(B))[CHAT], 0);
  ok('older receipt cannot move the read cursor backwards');
  const reopened = await as(B, `select body from chat_messages where conversation_id='${CHAT}' order by created_at,id`);
  assert.deepEqual(reopened.map(r => r.body), ['one', 'two']);
  ok('reopening/refresh returns chronological saved history without duplicates');
  await denied(as(A, `insert into chat_messages(id,conversation_id,sender_id,body) values ('${first.id}','${CHAT}','${A}','one')`), 'duplicate key');
  assert.equal((await as(B, `select id from chat_messages where conversation_id='${CHAT}'`)).length, 2);
  ok('retrying a committed message ID cannot persist a duplicate');
  await denied(mark(B, first.id, EMPTY), 'Message is not in this conversation');
  ok('message ID from another conversation cannot advance a read cursor');
  assert.deepEqual(await as(C, `select * from chat_messages where conversation_id='${CHAT}'`), []);
  assert.equal((await counts(C))[CHAT], undefined);
  await denied(mark(C, first.id), 'Conversation is not accessible');
  await denied(as(C, `insert into chat_messages(conversation_id,sender_id,body) values ('${CHAT}','${C}','forged')`), 'row-level security');
  ok('outsider cannot read, count, mark, or send messages in a private conversation');
  await denied(as(B, `update chat_members set last_read_at=now() where profile_id='${A}'`), 'permission denied');
  await denied(as(null, 'select * from get_chat_unread_counts()', 'anon'), 'permission denied');
  await denied(as(null, `select mark_chat_read('${CHAT}','${first.id}')`, 'anon'), 'permission denied');
  ok('raw membership updates and anonymous RPC access remain forbidden');
  const published = (await db.query("select tablename from pg_publication_tables where pubname='supabase_realtime'")).rows.map(r => r.tablename).sort();
  assert.deepEqual(published, ['chat_conversations','chat_members','chat_messages']);
  ok('all inbox/read-state tables are in the realtime publication');

  const low = '10000000-0000-0000-0000-000000000001';
  const high = '10000000-0000-0000-0000-000000000002';
  await db.exec(`insert into chat_messages(id,conversation_id,sender_id,body) values
    ('${low}','${CHAT}','${A}','same-time one'),
    ('${high}','${CHAT}','${A}','same-time two');
    update chat_messages set created_at='2030-01-01T00:00:00Z' where id in ('${low}','${high}');`);
  await mark(B, low);
  assert.equal((await counts(B))[CHAT], 1,
    'a message after the displayed message at the same timestamp stays unread');
  await mark(B, high); await mark(B, low);
  assert.equal((await counts(B))[CHAT], 0);
  ok('equal-timestamp receipts use the authoritative message ID tie-breaker');
  await db.exec(`update chat_members set last_read_message_id=null
    where conversation_id='${CHAT}' and profile_id='${B}';`);
  await mark(B, low);
  assert.equal((await counts(B))[CHAT], 0);
  ok('legacy timestamp-only receipts keep their existing read boundary');

  await denied(as(B, `insert into chat_messages(conversation_id,sender_id,body)
    values ('${CHAT}','${A}','forged sender')`), 'row-level security');
  assert.deepEqual(await as(B, `update chat_messages set body='tampered'
    where id='${first.id}' returning id`), []);
  assert.deepEqual(await as(B, `delete from chat_messages
    where id='${first.id}' returning id`), []);
  ok('authenticated users cannot forge a sender, update, or delete messages');

  const stamped = (await as(A, `insert into chat_messages(conversation_id,sender_id,body,created_at)
    values ('${CHAT}','${A}','timestamp check','2099-01-01T00:00:00Z') returning created_at`))[0];
  assert.notEqual(new Date(stamped.created_at).getUTCFullYear(), 2099);
  ok('message ordering uses the server timestamp despite a forged client clock');

  await db.exec('set enable_seqscan=off');
  const plan = await as(B, `explain select id,created_at from chat_messages
    where conversation_id='${CHAT}' and (created_at,id) > ('2030-01-01T00:00:00Z','${low}')
    order by created_at,id limit 500`);
  await db.exec('reset enable_seqscan');
  assert.ok(JSON.stringify(plan).includes('chat_messages_conversation_created_id_idx'));
  ok('history keyset has a usable composite index under participant RLS');
  console.log(`${passed} PostgreSQL scenarios passed`);
} finally { await db.close(); }
