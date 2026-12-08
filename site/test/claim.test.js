import { test } from 'node:test';
import assert from 'node:assert/strict';
import { claimGuide, GUIDES } from '../js/claim.js';

const dep = (std, etd, operator, o = {}) => ({ std, etd, operator, destination: 'X', cancelled: false, ...o });

test('on time, or a few minutes late: no link', () => {
  assert.equal(claimGuide(dep('10:15', 'On time', 'Northern')), null);
  assert.equal(claimGuide(dep('10:15', '10:15', 'Northern')), null);
  assert.equal(claimGuide(dep('10:15', '10:29', 'Northern')), null);
  assert.equal(claimGuide(dep('10:15', null, 'Northern')), null);
});

test('15-minute operators link from 15 minutes late', () => {
  assert.equal(claimGuide(dep('10:15', '10:30', 'Northern')), '/blog/northern-delay-repay-how-to-claim-compensation');
  assert.equal(claimGuide(dep('10:15', '10:50', 'Great Western Railway')),
    '/blog/gwr-delay-repay-how-to-claim-compensation-for-a-delayed-great-western-railway-train');
});

test('30-minute operators link from 30 minutes late, not before', () => {
  for (const op of ['LNER', 'ScotRail', 'CrossCountry', 'Lumo', 'Hull Trains', 'Merseyrail', 'London Overground', 'Elizabeth Line']) {
    assert.equal(claimGuide(dep('10:00', '10:29', op)), null, `${op} at 29`);
    assert.notEqual(claimGuide(dep('10:00', '10:30', op)), null, `${op} at 30`);
  }
});

test('Grand Central links from 60 minutes late', () => {
  assert.equal(claimGuide(dep('10:00', '10:59', 'Grand Central')), null);
  assert.equal(claimGuide(dep('10:00', '11:00', 'Grand Central')),
    '/blog/grand-central-delay-compensation-how-to-claim-after-60-minutes');
});

test('the lateness crosses midnight', () => {
  assert.notEqual(claimGuide(dep('23:50', '00:10', 'Northern')), null);
  assert.equal(claimGuide(dep('23:50', '00:00', 'Northern')), null);
});

test('a cancelled or "Delayed" (no estimate) train links whatever the operator threshold', () => {
  assert.notEqual(claimGuide(dep('10:15', 'Cancelled', 'LNER', { cancelled: true })), null);
  assert.notEqual(claimGuide(dep('10:15', null, 'Grand Central', { cancelled: true })), null);
  assert.notEqual(claimGuide(dep('10:15', 'Delayed', 'ScotRail')), null);
});

test('operators that share a guide', () => {
  const gtr = '/blog/thameslink-southern-and-great-northern-delay-repay-how-to-claim';
  for (const op of ['Thameslink', 'Southern', 'Great Northern', 'Gatwick Express']) assert.equal(claimGuide(dep('10:00', '10:20', op)), gtr, op);
  const wm = '/blog/west-midlands-railway-and-london-northwestern-railway-delay-repay-how-to-claim';
  assert.equal(claimGuide(dep('10:00', '10:20', 'LNR & WMR')), wm);
  assert.equal(claimGuide(dep('10:00', '10:40', 'Lumo Stirling')), claimGuide(dep('10:00', '10:40', 'Lumo')));
  assert.equal(claimGuide(dep('10:00', '10:40', 'Elizabeth Line')), claimGuide(dep('10:00', '10:40', 'London Overground')));
});

test('operator names match whatever their capitalisation or spacing', () => {
  assert.notEqual(claimGuide(dep('10:00', '10:30', 'Elizabeth line')), null);
  assert.notEqual(claimGuide(dep('10:00', '10:30', ' northern ')), null);
});

test('no guide for the operator, or no operator: no link, even when cancelled', () => {
  assert.equal(claimGuide(dep('10:15', 'Cancelled', 'Heathrow Express', { cancelled: true })), null);
  assert.equal(claimGuide(dep('10:15', '11:30', 'Eurostar')), null);
  assert.equal(claimGuide(dep('10:15', '11:30', null)), null);
  assert.equal(claimGuide(dep('10:15', '11:30', undefined)), null);
});

test('every guide path is a /blog slug and every operator has a threshold', () => {
  for (const [op, g] of Object.entries(GUIDES)) {
    assert.match(g.slug, /^[a-z0-9-]+$/, op);
    assert.ok([15, 30, 60].includes(g.threshold), op);
  }
});
