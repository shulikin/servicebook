// Проверка правил доступа firestore.rules на эмуляторе: кто что может и, главное, чего не может.
// Запуск: bash test_rules.sh (из папки проекта).
import { readFileSync, writeFileSync } from 'node:fs';
import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import { doc, getDoc, setDoc, updateDoc, deleteDoc, collection, addDoc, getDocs } from 'firebase/firestore';

const env = await initializeTestEnvironment({
  projectId: 'demo-servicebook',
  firestore: { rules: readFileSync('firestore.rules', 'utf8'), host: '127.0.0.1', port: 8085 },
});

// исходные данные — пишутся в обход правил
await env.withSecurityRulesDisabled(async (ctx) => {
  const db = ctx.firestore();
  const u = (e, roles, extra = {}) => setDoc(doc(db, 'users', e), { email: e, roles, active: true, login: 'google', ...extra });
  await u('rem@x.ge', ['repair']);
  await u('acc@x.ge', ['accountant']);
  await u('sup@x.ge', ['supply']);
  await u('adm@x.ge', ['admin']);
  await u('off@x.ge', ['repair', 'accountant', 'admin'], { active: false });
  await u('pw@x.ge', ['repair'], { login: 'password' });
  await setDoc(doc(db, 'orders', 'o1'), { customerId: 'c1', status: 'open' });
  await setDoc(doc(db, 'orders', 'o1', 'lines', 'l1'), { description: 'Болт', qty: 1 });
  await setDoc(doc(db, 'invoices', 'i1'), { customerId: 'c1', lines: [] });
  await setDoc(doc(db, 'payments', 'p1'), { customerId: 'c1', amount: 100 });
  await setDoc(doc(db, 'ledger', 'g1'), { customerId: 'c1', amount: -100, kind: 'charge', invoiceId: 'i1' });
  await setDoc(doc(db, 'config', 'shared'), { tariffs: { laborRate: 40 } });
  await setDoc(doc(db, 'purchases', 'z1'), { act: 'bought', description: 'Болт' });
  await setDoc(doc(db, 'changes', 'h1'), { text: 'старая запись' });
  await setDoc(doc(db, 'requests', 'r1'), { kind: 'password', email: 'rem@x.ge', status: 'new', at: '2026-12-31' });
});

/** База глазами человека с этой почтой. */
const as = (email, { verified = true, provider = 'google.com' } = {}) =>
  env
    .authenticatedContext(email.replace(/[^a-z0-9]/gi, '_'), {
      email,
      email_verified: verified,
      firebase: { sign_in_provider: provider },
    })
    .firestore();
const anon = env.unauthenticatedContext().firestore();

const results = [];
async function check(name, expectOk, fn) {
  try {
    await (expectOk ? assertSucceeds(fn()) : assertFails(fn()));
    results.push(['✓', name]);
  } catch (e) {
    results.push(['✗', `${name} — ${expectOk ? 'запрещено, а должно быть можно' : 'РАЗРЕШЕНО, а должно быть нельзя'}`]);
  }
}
const ALLOW = true, DENY = false;

const rem = as('rem@x.ge'), acc = as('acc@x.ge'), sup = as('sup@x.ge'), adm = as('adm@x.ge');
const owner = as('alex@shulikin.com'), off = as('off@x.ge'), stranger = as('nobody@x.ge');

// — без входа —
await check('без входа: читать наряды', DENY, () => getDoc(doc(anon, 'orders', 'o1')));
await check('без входа: писать наряд', DENY, () => setDoc(doc(anon, 'orders', 'o9'), { x: 1 }));
await check('без входа: читать пользователей', DENY, () => getDoc(doc(anon, 'users', 'adm@x.ge')));
await check('без входа: выдать себе роль', DENY, () => setDoc(doc(anon, 'users', 'hacker@x.ge'), { roles: ['admin'] }));
await check('без входа: заявка «забыл пароль»', ALLOW, () =>
  addDoc(collection(anon, 'requests'), { kind: 'password', email: 'rem@x.ge', at: '2026-12-31', status: 'new' }));
await check('без входа: заявка с лишним полем', DENY, () =>
  addDoc(collection(anon, 'requests'), { kind: 'password', email: 'rem@x.ge', at: '2026', status: 'new', roles: ['admin'] }));
await check('без входа: заявка с огромным текстом', DENY, () =>
  addDoc(collection(anon, 'requests'), { kind: 'password', email: 'a'.repeat(500) + '@x.ge', at: '2026', status: 'new' }));
await check('без входа: заявка с «почтой»-мусором', DENY, () =>
  addDoc(collection(anon, 'requests'), { kind: 'password', email: '<script>', at: '2026', status: 'new' }));
await check('без входа: заявка «одобрена» сразу', DENY, () =>
  addDoc(collection(anon, 'requests'), { kind: 'password', email: 'rem@x.ge', at: '2026', status: 'done' }));
await check('без входа: читать заявки', DENY, () => getDocs(collection(anon, 'requests')));

// — посторонний (вошёл, но его нет в списке) —
await check('посторонний: читать наряды', DENY, () => getDoc(doc(stranger, 'orders', 'o1')));
await check('посторонний: создать себе запись с ролями', DENY, () =>
  setDoc(doc(stranger, 'users', 'nobody@x.ge'), { roles: ['admin'], active: true }));

// — подделка почты —
await check('чужая почта без подтверждения (Google-пользователь): читать наряды', DENY, () =>
  getDoc(doc(as('rem@x.ge', { verified: false, provider: 'password' }), 'orders', 'o1')));
await check('владелец с кириллической «а»: читать пользователей', DENY, () =>
  getDoc(doc(as('аlex@shulikin.com'), 'users', 'adm@x.ge')));
await check('владелец без подтверждения через Google: читать платежи', DENY, () =>
  getDoc(doc(as('alex@shulikin.com', { verified: false, provider: 'google.com' }), 'payments', 'p1')));
await check('пользователь «по паролю» (завёл админ): читать наряды', ALLOW, () =>
  getDoc(doc(as('pw@x.ge', { verified: false, provider: 'password' }), 'orders', 'o1')));

// — отключённый —
await check('отключённый: читать наряды', DENY, () => getDoc(doc(off, 'orders', 'o1')));
await check('отключённый: включить себя обратно', DENY, () => updateDoc(doc(off, 'users', 'off@x.ge'), { active: true }));

// — ремонтник —
await check('ремонтник: читать и писать наряд', ALLOW, () => setDoc(doc(rem, 'orders', 'o2'), { status: 'open' }));
await check('ремонтник: строка наряда', ALLOW, () => updateDoc(doc(rem, 'orders', 'o1', 'lines', 'l1'), { qty: 2 }));
await check('ремонтник: выдать себе роль администратора', DENY, () =>
  updateDoc(doc(rem, 'users', 'rem@x.ge'), { roles: ['repair', 'admin'] }));
await check('ремонтник: сменить себе способ входа (обойти подтверждение почты)', DENY, () =>
  updateDoc(doc(rem, 'users', 'rem@x.ge'), { login: 'password', name: 'Гоги' }));
await check('ремонтник: своё имя, телефон, вид', ALLOW, () =>
  updateDoc(doc(rem, 'users', 'rem@x.ge'), { name: 'Гоги', phone: '555', prefs: { fontScale: 1.2 }, updatedAt: 'x' }));
await check('ремонтник: чужое имя', DENY, () => updateDoc(doc(rem, 'users', 'acc@x.ge'), { name: 'взлом' }));
await check('ремонтник: читать поступления', DENY, () => getDoc(doc(rem, 'payments', 'p1')));
await check('ремонтник: создать поступление', DENY, () => setDoc(doc(rem, 'payments', 'p9'), { amount: 1 }));
await check('ремонтник: изменить счёт', DENY, () => updateDoc(doc(rem, 'invoices', 'i1'), { lines: [] }));
await check('ремонтник: начисление при закрытии наряда', ALLOW, () =>
  setDoc(doc(rem, 'ledger', 'g2'), { kind: 'charge', amount: -50, customerId: 'c1' }));
await check('ремонтник: «оплата» в движении по счёту', DENY, () =>
  setDoc(doc(rem, 'ledger', 'g3'), { kind: 'payment', amount: 1000, customerId: 'c1' }));
await check('ремонтник: удалить начисление', DENY, () => deleteDoc(doc(rem, 'ledger', 'g1')));
await check('ремонтник: изменить тарифы', DENY, () => updateDoc(doc(rem, 'config', 'shared'), { tariffs: { laborRate: 1 } }));
await check('ремонтник: запись в «Закупки»', ALLOW, () => addDoc(collection(rem, 'purchases'), { act: 'bought' }));
await check('ремонтник: читать журнал изменений', DENY, () => getDoc(doc(rem, 'changes', 'h1')));
await check('ремонтник: переписать журнал изменений', DENY, () => updateDoc(doc(rem, 'changes', 'h1'), { text: 'подделка' }));
await check('ремонтник: читать заявки', DENY, () => getDocs(collection(rem, 'requests')));

// — бухгалтер —
await check('бухгалтер: счёт', ALLOW, () => updateDoc(doc(acc, 'invoices', 'i1'), { comment: 'ок' }));
await check('бухгалтер: поступление', ALLOW, () => setDoc(doc(acc, 'payments', 'p2'), { amount: 5 }));
await check('бухгалтер: удалить начисление', ALLOW, () => deleteDoc(doc(acc, 'ledger', 'g1')));
await check('бухгалтер: изменить тарифы', DENY, () => updateDoc(doc(acc, 'config', 'shared'), { tariffs: { laborRate: 1 } }));
await check('бухгалтер: выдать роль другому', DENY, () => updateDoc(doc(acc, 'users', 'rem@x.ge'), { roles: ['admin'] }));
await check('бухгалтер: удалить запись журнала изменений', DENY, () => deleteDoc(doc(acc, 'changes', 'h1')));

// — снабженец —
await check('снабженец: «Закупки» и поставщики', ALLOW, () => addDoc(collection(sup, 'suppliers'), { name: 'Дидубе' }));
await check('снабженец: склад', ALLOW, () => addDoc(collection(sup, 'stock'), { description: 'Болт', qty: 1 }));
await check('снабженец: поступления', DENY, () => getDoc(doc(sup, 'payments', 'p1')));
await check('снабженец: изменить счёт', DENY, () => updateDoc(doc(sup, 'invoices', 'i1'), { comment: 'x' }));

// — администратор —
await check('администратор: роли пользователей', ALLOW, () => updateDoc(doc(adm, 'users', 'rem@x.ge'), { roles: ['repair', 'supply'] }));
await check('администратор: тарифы', ALLOW, () => updateDoc(doc(adm, 'config', 'shared'), { tariffs: { laborRate: 45 } }));
await check('администратор: заявки', ALLOW, () => getDocs(collection(adm, 'requests')));
await check('администратор без роли бухгалтера: поступления', DENY, () => getDoc(doc(adm, 'payments', 'p1')));

// — владелец —
await check('владелец: всё (поступления)', ALLOW, () => getDoc(doc(owner, 'payments', 'p1')));
await check('владелец: пользователи', ALLOW, () => setDoc(doc(owner, 'users', 'new@x.ge'), { roles: ['repair'], active: true }));

await env.cleanup();

const bad = results.filter((r) => r[0] === '✗');
const text = [
  `=== Правила доступа: ${results.length - bad.length} из ${results.length} ===`,
  ...results.map((r) => `${r[0]} ${r[1]}`),
  '',
  bad.length ? `ДЫРЫ И ОШИБКИ: ${bad.length}` : 'Всё в порядке.',
].join('\n');
console.log(text);
writeFileSync('rules_report.txt', text + '\n');
process.exit(bad.length ? 1 : 0);
