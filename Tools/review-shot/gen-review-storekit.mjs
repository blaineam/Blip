// App Review screenshot rig: writes a local StoreKit test configuration holding the app's own products, the Miller Suite plans
// and the one-time Ultimate Lifetime. usage: node gen-review-storekit.mjs <bundleId> [--own-nc id=price]... [--own-sub id=price=P1M|P1Y]... [--family utility|game]
// Prices for the Suite plans come at run time from the private prices file (MILLER_SUITE_PRICES); output is a scratch file, never committed.
import fs from 'node:fs';
const argv = process.argv.slice(2);
const bundle = argv[0];
const file = process.env.MILLER_SUITE_PRICES || `${process.env.HOME}/Documents/mine/Personal/Apps/_private/miller-suite-prices.json`;
const prices = JSON.parse(fs.readFileSync(file, 'utf8'));
const safe = bundle.replaceAll('-', '_');
const loc = (n, d) => [{ description: d, displayName: n, locale: 'en_US' }];
let n = 100;
const tiers = (argv.includes('--family') && argv[argv.indexOf('--family') + 1] === 'game') ? ['playerwon', 'ultimate'] : ['suite', 'ultimate'];
const sub = (id, name, desc, price, code, group) => ({ adHocOffers: [], codeOffers: [], displayPrice: price, familyShareable: false, groupNumber: group, internalID: String(++n),
  localizations: loc(name, desc), productID: id, recurringSubscriptionPeriod: code, referenceName: name, subscriptionGroupID: '21000001', type: 'RecurringSubscription', winbackOffers: [] });
const nc = (id, name, desc, price) => ({ displayPrice: price, familyShareable: false, internalID: String(++n), localizations: loc(name, desc), productID: id, referenceName: name, type: 'NonConsumable' });
const subs = [], products = [];
for (const tier of tiers) for (const [per, code] of [['monthly', 'P1M'], ['yearly', 'P1Y']]) {
  const s = sub(`${safe}.suite.${tier}.${per}`, `${tier === 'ultimate' ? 'Miller Ultimate' : tier === 'playerwon' ? 'Player Won' : 'Miller Suite'} ${per === 'monthly' ? 'Monthly' : 'Yearly'}`, 'Every app, one subscription', prices[tier][per], code, tier === 'ultimate' ? 1 : 2);
  if (per === 'yearly') s.introductoryOffer = { internalID: String(++n), paymentMode: 'free', subscriptionPeriod: 'P1W' };
  subs.push(s);
}
products.push(nc(`${safe}.suite.ultimate.lifetime`, 'Ultimate Lifetime', 'Unlocks every app and game for good', prices.lifetime));
for (let i = 1; i < argv.length; i++) {
  if (argv[i] === '--own-nc') { const [id, price] = argv[++i].split('='); products.push(nc(id, 'Pro', 'One-time purchase', price)); }
  if (argv[i] === '--own-sub') { const [id, price, code] = argv[++i].split('='); subs.push(sub(id, 'Pro', 'This app', price, code, 1)); }
}
console.log(JSON.stringify({ identifier: 'CAP1', nonRenewingSubscriptions: [], products, settings: {}, subscriptionGroups: [{ id: '21000001', localizations: [], name: 'Miller Suite', subscriptions: subs }], version: { major: 4, minor: 0 } }, null, 2));
