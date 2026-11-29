import assert from 'node:assert/strict';
import { test } from 'node:test';
import { signMotherNotesToken, verifyMotherNotesToken } from '../_shared/mother_notes_token.ts';

const secret = 'a'.repeat(48);
const now = 1_800_000_000;
const claim = {
  userId: '11111111-2222-4333-8444-555555555555',
  moduleId: 13,
  kind: 'file' as const,
  expiresAt: now + 60,
};

test('valid signed token expires after sixty seconds', async () => {
  const token = await signMotherNotesToken(claim, secret);
  assert.deepEqual(await verifyMotherNotesToken(token, secret, now), claim);
  assert.equal(await verifyMotherNotesToken(token, secret, now + 60), null);
});

test('tampering, wrong secret and future expiry are refused', async () => {
  const token = await signMotherNotesToken(claim, secret);
  assert.equal(await verifyMotherNotesToken(token, 'b'.repeat(48), now), null);
  assert.equal(await verifyMotherNotesToken(token.replace(/.$/, '0'), secret, now), null);
  const future = await signMotherNotesToken({ ...claim, expiresAt: now + 3600 }, secret);
  assert.equal(await verifyMotherNotesToken(future, secret, now), null);
});
