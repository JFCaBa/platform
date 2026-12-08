// «Delay Repay: how to claim» on a late or cancelled train: the blog guide of the train's operator.
// Names are the `operator` of the API (Darwin's). `threshold`: minutes late from which the
// operator pays (15 at most, 30 at LNER, ScotRail, CrossCountry, Lumo, Hull Trains, Merseyrail and
// TfL, 60 at Grand Central), as the guides say. No guide, no link.

import { isCancelled } from './text.js';

const HHMM = /^\d{2}:\d{2}$/;

const GTR = 'thameslink-southern-and-great-northern-delay-repay-how-to-claim';
const TFL = 'elizabeth-line-and-london-overground-delay-refunds-how-to-claim-from-tfl';
const LUMO = 'lumo-delay-repay-how-to-claim-compensation-30-minute-rule';

export const GUIDES = {
  'Avanti West Coast': { slug: 'avanti-west-coast-delay-repay-how-to-claim-compensation', threshold: 15 },
  'c2c': { slug: 'c2c-delay-repay-how-to-claim-compensation', threshold: 15 },
  'Chiltern Railways': { slug: 'chiltern-railways-delay-repay-how-to-claim-compensation', threshold: 15 },
  'CrossCountry': { slug: 'crosscountry-delay-repay-how-to-claim-compensation-30-minute-rule', threshold: 30 },
  'East Midlands Railway': { slug: 'east-midlands-railway-delay-repay-how-to-claim-compensation', threshold: 15 },
  'Elizabeth Line': { slug: TFL, threshold: 30 },
  'Gatwick Express': { slug: GTR, threshold: 15 },
  'Grand Central': { slug: 'grand-central-delay-compensation-how-to-claim-after-60-minutes', threshold: 60 },
  'Great Northern': { slug: GTR, threshold: 15 },
  'Great Western Railway': { slug: 'gwr-delay-repay-how-to-claim-compensation-for-a-delayed-great-western-railway-train', threshold: 15 },
  'Greater Anglia': { slug: 'greater-anglia-delay-repay-how-to-claim-compensation', threshold: 15 },
  'Hull Trains': { slug: 'hull-trains-delay-repay-how-to-claim-compensation-30-minute-rule', threshold: 30 },
  'LNER': { slug: 'lner-delay-repay-how-to-claim-compensation-30-minute-rule', threshold: 30 },
  'LNR & WMR': { slug: 'west-midlands-railway-and-london-northwestern-railway-delay-repay-how-to-claim', threshold: 15 },
  'London Overground': { slug: TFL, threshold: 30 },
  'Lumo': { slug: LUMO, threshold: 30 },
  'Lumo Stirling': { slug: LUMO, threshold: 30 },
  'Merseyrail': { slug: 'merseyrail-delay-compensation-how-to-claim-for-a-delayed-train', threshold: 30 },
  'Northern': { slug: 'northern-delay-repay-how-to-claim-compensation', threshold: 15 },
  'ScotRail': { slug: 'scotrail-delay-repay-how-to-claim-compensation-30-minute-rule', threshold: 30 },
  'South Western Railway': { slug: 'south-western-railway-delay-repay-how-to-claim-compensation', threshold: 15 },
  'Southeastern': { slug: 'southeastern-delay-repay-how-to-claim-compensation-and-use-one-click', threshold: 15 },
  'Southern': { slug: GTR, threshold: 15 },
  'Thameslink': { slug: GTR, threshold: 15 },
  'TransPennine Express': { slug: 'transpennine-express-delay-repay-how-to-claim-compensation', threshold: 15 },
  'Transport for Wales': { slug: 'transport-for-wales-delay-repay-how-to-claim-compensation', threshold: 15 },
};

const BY_NAME = new Map(Object.entries(GUIDES).map(([op, g]) => [op.toLowerCase(), g]));

/** Minutes the expected time is after the scheduled one, across midnight; null with no estimate. */
function minutesLate(d) {
  if (!HHMM.test(d.std) || !HHMM.test(d.etd ?? '')) return null;
  const mins = (t) => Number(t.slice(0, 2)) * 60 + Number(t.slice(3));
  return ((((mins(d.etd) - mins(d.std) + 720) % 1440) + 1440) % 1440) - 720;
}

/** The blog path of the operator's Delay Repay guide when this train is cancelled, "Delayed" (no
 * estimate) or late by the operator's threshold; null otherwise. */
export function claimGuide(d) {
  const guide = typeof d.operator === 'string' ? BY_NAME.get(d.operator.trim().toLowerCase()) : null;
  if (!guide) return null;
  const { slug, threshold } = guide;
  const late = minutesLate(d);
  if (isCancelled(d) || d.etd === 'Delayed' || (late != null && late >= threshold)) return `/blog/${slug}`;
  return null;
}
