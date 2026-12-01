/* Run only inside the isolated, empty database fixture in check-panel-runtime.sh. */
'use strict';
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const { PrismaClient, Prisma } = require('/opt/app/node_modules/@prisma/client');
const prisma = (() => {
    try {
        const options = Number(Prisma?.prismaVersion?.client?.split('.')[0] ?? 0) >= 7 ? {
            adapter: new (require('/opt/app/node_modules/@prisma/adapter-pg').PrismaPg)({
                connectionString: process.env.DATABASE_URL, max: 2,
                connectionTimeoutMillis: 10_000, idleTimeoutMillis: 30_000,
            }, { schema: new URL(process.env.DATABASE_URL).searchParams.get('schema') ?? 'public' }),
        } : undefined;
        return new PrismaClient(options);
    } catch {
        throw new Error('Database initialization failed; verify DATABASE_URL');
    }
})();
const headers = { 'Content-Type': 'application/json', 'X-Forwarded-Proto': 'https',
    'X-Forwarded-For': '127.0.0.1', 'X-Remnawave-Client-Type': 'browser' };
const users = [];
let token;
let adminCreated = false;
let savedSettings;
async function request(path, method = 'GET', body, authenticated = true) {
    const response = await fetch('http://127.0.0.1:3000' + path, {
        method, headers: { ...headers, ...(authenticated && token ? { Authorization: 'Bearer ' + token } : {}) },
        ...(body ? { body: JSON.stringify(body) } : {}), signal: AbortSignal.timeout(15000),
    });
    const text = await response.text();
    return { status: response.status, body: text ? JSON.parse(text) : null };
}
async function createUser(name, limit) {
    const result = await request('/api/users', 'POST', {
        username: name, expireAt: new Date(Date.now() + 86400000).toISOString(),
        ...(limit === undefined ? {} : { hwidDeviceLimit: limit }),
    });
    assert.equal(result.status, 201, 'Fixture user creation');
    users.push(BigInt(result.body.response.id));
    return result.body.response;
}
async function checkDomains() {
    let alias, reader;
    try {
        assert.equal((await request('/api/subscription-domains', 'GET', undefined, false)).status, 401);
        const listed = await request('/api/subscription-domains');
        assert.equal(listed.status, 200, 'Domain list through the real domain module and JWT guard');
        const main = listed.body.response.find(domain => domain.isDefault);
        assert.equal(main.domain, 'sub.example.com', 'Domain from SUB_PUBLIC_DOMAIN must be visible');
        assert.equal((await request('/api/subscription-domains/' + main.uuid)).status, 200);
        const body = { name: 'Runtime CDN', domain: 'cdn-fixture.example.com', path: '', kind: 'CDN', parentUuid: main.uuid, isDefault: false };
        const created = await request('/api/subscription-domains', 'POST', body);
        assert.equal(created.status, 201);
        alias = created.body.response;
        const changed = await request('/api/subscription-domains/' + alias.uuid, 'PATCH', { ...body, name: 'Renamed CDN' });
        assert.equal(changed.status, 200);
        assert.equal(changed.body.response.name, 'Renamed CDN');
        const issued = await request('/api/tokens', 'POST', { name: 'Domain runtime reader', expiresInDays: 1, scopes: ['subscription-domains:read'] });
        assert.equal(issued.status, 201);
        reader = issued.body.response;
        const readAsToken = async (method = 'GET') => fetch('http://127.0.0.1:3000/api/subscription-domains', {
            method, headers: { ...headers, Authorization: 'Bearer ' + reader.token },
            ...(method === 'POST' ? { body: JSON.stringify(body) } : {}), signal: AbortSignal.timeout(15000),
        });
        const readable = await readAsToken();
        assert.equal(readable.status, 200, 'A read-only domain API token can list domains');
        assert.ok((await readable.json()).response.some(domain => domain.uuid === alias.uuid));
        const denied = await readAsToken('POST');
        assert.equal(denied.status, 403, 'Read-only domain scope must not grant writes');
        await denied.arrayBuffer();
        assert.ok([200, 204].includes((await request('/api/tokens/' + reader.uuid, 'DELETE')).status));
        const revoked = await readAsToken();
        assert.equal(revoked.status, 403, 'Revoked API token must lose domain access immediately');
        await revoked.arrayBuffer();
        reader = undefined;
    } finally {
        if (reader) await request('/api/tokens/' + reader.uuid, 'DELETE');
        if (alias) assert.equal((await request('/api/subscription-domains/' + alias.uuid, 'DELETE')).status, 204);
    }
    console.log('PASS domains: environment seed, authenticated list/get/create/update/delete, read-only scopes and immediate revocation');
}
async function checkGeofiles() {
    const endpoint = 'http://127.0.0.1:3000';
    let file, template;
    try {
        for (const [route, method] of [['', 'GET'], ['/upload?name=fixture&kind=singbox-json', 'POST'], ['/import', 'POST'], ['/invalid', 'DELETE']])
            assert.equal((await fetch(endpoint + '/api/geofiles' + route, { method, headers, signal: AbortSignal.timeout(10000) })).status, 401);
        const data = Buffer.from(JSON.stringify({ version: 3, rules: [{ domain_suffix: ['fixture.example.test'] }] }));
        const uploaded = await fetch(endpoint + '/api/geofiles/upload?name=runtime-fixture&kind=singbox-json', {
            method: 'POST', headers: { ...headers, 'Content-Type': 'application/octet-stream', Authorization: 'Bearer ' + token },
            body: data, signal: AbortSignal.timeout(10000),
        });
        assert.equal(uploaded.status, 201, 'Geofile upload through real JWT guard and raw HTTP body');
        file = (await uploaded.json()).response;
        const downloaded = await fetch(endpoint + `/api/sub/geofiles/${file.id}/${file.filename}`, { headers, signal: AbortSignal.timeout(10000) });
        assert.equal(downloaded.status, 200);
        assert.equal(downloaded.headers.get('x-content-type-options'), 'nosniff');
        assert.deepEqual(Buffer.from(await downloaded.arrayBuffer()), data);
        const created = await request('/api/subscription-templates', 'POST', { name: 'GEO_RUNTIME_FIXTURE', templateType: 'SINGBOX' });
        assert.equal(created.status, 201);
        template = created.body.response;
        assert.ok(template.uuid);
        assert.equal((await request('/api/subscription-templates', 'PATCH', {
            uuid: template.uuid,
            templateJson: { outbounds: [{ type: 'direct', tag: 'direct' }], route: { final: 'direct' },
                remnacust: { geofiles: [{ id: file.id, target: 'direct' }] } },
        })).status, 200, 'Geofile reference validates and persists through the production template service');
        assert.equal((await request('/api/geofiles/' + file.id, 'DELETE')).status, 409, 'Saved template prevents deleting its dataset');
    } finally {
        if (template) assert.equal((await request('/api/subscription-templates/' + template.uuid, 'DELETE')).status, 204);
        if (file) assert.ok([200, 404].includes((await request('/api/geofiles/' + file.id, 'DELETE')).status), 'Fixture dataset cleanup');
    }
    console.log('PASS geofiles: real authentication, binary HTTP upload/download, database references and deletion protection');
}
const checkNodeDeletion = async function checkNodeDeletion({ request, prisma }) {
    assert.equal(new URL(process.env.DATABASE_URL).hostname, 'audit-db');
    assert.equal(await prisma.nodes.count(), 0);
    const Redis = require('/opt/app/node_modules/ioredis');
    const redis = new Redis({
        host: process.env.REDIS_HOST,
        port: Number(process.env.REDIS_PORT),
        db: Number(process.env.REDIS_DB ?? '1'),
        maxRetriesPerRequest: 1,
        connectTimeout: 3000,
        keyPrefix: 'ioraw:',
    });
    try {
        for (const isDisabled of [false, true]) {
            const uuid = crypto.randomUUID();
            const address = `delete-${uuid}.example.invalid`;
            const node = await prisma.nodes.create({
                data: {
                    uuid,
                    name: `Deletion fixture ${uuid}`,
                    address,
                    port: 7289,
                    isDisabled,
                    controlAddresses: [{ address, enabled: true }],
                },
            });
            const leaseKey = `remnacust:node-delivery:${uuid}`;
            const owner = crypto.randomUUID();
            await redis.set(leaseKey, owner, 'PX', 60000);
            try {
                assert.equal(
                    (await request(`/api/nodes/${uuid}`, 'DELETE', undefined, false)).status,
                    401,
                );
                assert.ok(await prisma.nodes.findUnique({ where: { uuid } }));
                assert.equal((await request(`/api/nodes/${uuid}`, 'GET')).status, 200);
                const intentKey = `remnacust:node-deleting:${uuid}`;
                let completed = false;
                const pending = request(`/api/nodes/${uuid}`, 'DELETE').then(result => { completed = true; return result; });
                let intent;
                for (let attempt = 0; attempt < 100; attempt++) {
                    intent = await redis.get(intentKey);
                    if (intent || completed) break;
                    await new Promise(resolve => setTimeout(resolve, 25));
                }
                assert.ok(intent, 'Deletion must register priority before waiting');
                assert.equal(completed, false, 'Deletion must wait without discarding the active owner');
                assert.ok(await prisma.nodes.findUnique({ where: { uuid } }));
                assert.equal(await redis.get(leaseKey), owner, 'Active delivery must keep ownership');
                const competing = await request(`/api/nodes/${uuid}`, 'DELETE');
                assert.equal(competing.status, 409);
                assert.equal(competing.body.errorCode, 'A272');
                assert.equal(await redis.get(intentKey), intent, 'A second request must not clear the first intent');
                const release = isDisabled
                    ? "if redis.call('GET',KEYS[1])==ARGV[1] then return redis.call('PEXPIRE',KEYS[1],1) end return 0"
                    : "if redis.call('GET',KEYS[1])==ARGV[1] then return redis.call('DEL',KEYS[1]) end return 0";
                assert.equal(await redis.eval(release, 1, leaseKey, owner), 1);
                const result = await pending;
                assert.equal(await redis.get(intentKey), null, 'Successful deletion clears priority');
                assert.equal(result.status, 204, JSON.stringify(result.body));
                assert.equal(
                    await prisma.nodes.findUnique({ where: { uuid } }),
                    null,
                    'Successful HTTP deletion must commit after the delivery lease is released',
                );
                assert.equal(await redis.get(leaseKey), null);
                assert.notEqual((await request(`/api/nodes/${uuid}`, 'GET')).status, 200);
                const repeated = await request(`/api/nodes/${uuid}`, 'DELETE');
                assert.notEqual(repeated.status, 204);
            } finally {
                await redis.eval(
                    "if redis.call('GET',KEYS[1])==ARGV[1] then return redis.call('DEL',KEYS[1]) end return 0",
                    1,
                    leaseKey,
                    owner,
                );
                await prisma.nodes.deleteMany({ where: { uuid: node.uuid } });
            }
        }
    } finally {
        await redis.quit();
    }
    process.stdout.write(
        'PASS node deletion: authenticated API, deletion priority, concurrent conflict, active/expired delivery ownership, unreachable nodes, committed deletion and stale read rejection\n',
    );
};

async function checkUpstreamUpdates() {
    const inbound = await prisma.configProfileInbounds.findFirstOrThrow();
    let host;
    try {
        const invalid = await fetch('http://127.0.0.1:3000/api/hosts', {
            method: 'POST', headers, body: '{', signal: AbortSignal.timeout(10000),
        });
        assert.equal(invalid.status, 401, 'Authorization must precede malformed JSON parsing');
        const created = await request('/api/hosts', 'POST', {
            remark: 'srr_runtime_fixture', address: 'srr.example.test', port: 443,
            inbound: { configProfileUuid: inbound.profileUuid, configProfileInboundUuid: inbound.uuid },
            includeInSrrRules: ['phone', 'RAW'],
        });
        assert.equal(created.status, 201);
        host = created.body.response;
        assert.deepEqual(host.includeInSrrRules, ['phone', 'RAW']);
        assert.deepEqual((await prisma.hosts.findUniqueOrThrow({ where: { uuid: host.uuid } })).includeInSrrRules, ['phone', 'RAW']);
        assert.equal((await request('/api/hosts', 'PATCH', { uuid: host.uuid, remark: 'srr_runtime_renamed' })).status, 200);
        assert.deepEqual((await request('/api/hosts/' + host.uuid)).body.response.includeInSrrRules, ['phone', 'RAW']);
        assert.equal((await request('/api/hosts/bulk/update', 'PATCH', { uuids: [host.uuid], includeInSrrRules: ['desktop'] })).status, 204);
        assert.deepEqual((await prisma.hosts.findUniqueOrThrow({ where: { uuid: host.uuid } })).includeInSrrRules, ['desktop']);
        assert.equal((await request('/api/hosts', 'PATCH', { uuid: host.uuid, includeInSrrRules: [] })).status, 200);
        assert.deepEqual((await request('/api/hosts/' + host.uuid)).body.response.includeInSrrRules, []);
        assert.equal((await request('/api/hosts', 'PATCH', { uuid: host.uuid, includeInSrrRules: null })).status, 400);
        assert.deepEqual((await prisma.hosts.findUniqueOrThrow({ where: { uuid: host.uuid } })).includeInSrrRules, []);
    } finally {
        if (host) assert.equal((await request('/api/hosts/' + host.uuid, 'DELETE')).status, 204);
    }
    console.log('PASS upstream updates: real preparse authentication, host SRR API/DB create, omitted patch, bulk update, clear, null rejection and cleanup');
}
async function main() {
    // Refuse accidental execution against an existing installation.
    assert.equal(await prisma.users.count(), 0, 'HWID fixture requires an empty user database');
    assert.equal(await prisma.admin.count(), 0, 'HWID fixture requires an empty administrator database');
    savedSettings = await prisma.subscriptionSettings.findFirstOrThrow();
    assert.equal(savedSettings.hwidSettings.enabled, true, 'Fresh database must enable HWID');
    assert.equal(savedSettings.hwidSettings.fallbackDeviceLimit, 999);
    try {
        assert.equal((await request('/api/hwid/devices', 'GET', undefined, false)).status, 401);
        const setupCommand = '/opt/app/dist/admin-setup-token.js';
        const setupToken = require('node:fs').existsSync(setupCommand)
            ? require('node:child_process').execFileSync(process.execPath, [setupCommand], { encoding: 'utf8' }).trim()
            : undefined;
        const registration = await request('/api/auth/register', 'POST', {
            username: 'hwid_fixture_admin', password: 'Aa1' + crypto.randomBytes(24).toString('hex'), setupToken,
        }, false);
        assert.equal(registration.status, 201);
        token = registration.body.response.accessToken;
        adminCreated = true;
        await checkNodeDeletion({ request, prisma });
        await checkUpstreamUpdates();
        await checkDomains();
        await checkGeofiles();
        const inherited = await createUser('hwid_fixture_inherited');
        assert.equal(inherited.hwidDeviceLimit, null, 'Omitted count must inherit the general limit');
        // Set the fallback through the real API so cached settings are invalidated too.
        assert.equal((await request('/api/subscription-settings', 'PATCH', {
            uuid: savedSettings.uuid, hwidSettings: { ...savedSettings.hwidSettings, fallbackDeviceLimit: 2 },
        })).status, 200);
        const registrations = await Promise.all(Array.from({ length: 8 }, (_, index) =>
            request('/api/hwid/devices', 'POST', { userId: inherited.id, hwid: 'hwid-fixture-' + index })));
        assert.equal(registrations.filter(result => result.status === 200).length, 2);
        for (const result of registrations.filter(result => result.status !== 200)) {
            assert.equal(result.status, 400);
            assert.equal(result.body.errorCode, 'A099');
        }
        let devices = await request('/api/hwid/devices/' + inherited.id);
        assert.equal(devices.body.response.total, 2);
        const first = devices.body.response.devices[0].hwid;
        assert.equal((await request('/api/hwid/devices/delete', 'POST', { userId: inherited.id, hwid: first })).status, 200);
        assert.equal((await request('/api/hwid/devices/delete', 'POST', { userId: inherited.id, hwid: first })).status, 200, 'Delete retry is idempotent');
        assert.equal((await request('/api/hwid/devices', 'POST', { userId: inherited.id, hwid: 'hwid-replacement' })).status, 200);
        const limited = await createUser('hwid_fixture_limited', 1);
        assert.equal((await request('/api/hwid/devices', 'POST', { userId: limited.id, hwid: 'hwid-personal-one' })).status, 200);
        assert.equal((await request('/api/hwid/devices', 'POST', { userId: limited.id, hwid: 'hwid-personal-two' })).body.errorCode, 'A099');
        const limitRemarks = ['HWID limit fixture', 'Contact fixture support'];
        assert.equal((await request('/api/subscription-settings', 'PATCH', {
            uuid: savedSettings.uuid,
            customRemarks: { ...savedSettings.customRemarks, HWIDMaxDevicesExceeded: limitRemarks },
        })).status, 200);
        const subscription = await fetch('http://127.0.0.1:3000/api/sub/' + limited.shortUuid + '/json', {
            headers: { ...headers, 'User-Agent': 'fixture-client', 'x-hwid': 'hwid-personal-two' },
            signal: AbortSignal.timeout(15000),
        });
        assert.equal(subscription.status, 200);
        assert.equal(subscription.headers.get('x-hwid-max-devices-reached'), 'true');
        assert.equal(subscription.headers.get('x-hwid-limit'), 'true');
        const configs = await subscription.json();
        assert.ok(Array.isArray(configs));
        assert.deepEqual(configs.map(config => config.remarks), limitRemarks);
        const unlimited = await createUser('hwid_fixture_unlimited', 0);
        for (let index = 0; index < 4; index++)
            assert.equal((await request('/api/hwid/devices', 'POST', { userId: unlimited.id, hwid: 'hwid-unlimited-' + index })).status, 200);
        assert.equal((await request('/api/hwid/devices/registration/' + unlimited.id, 'PATCH', { registrationAllowed: false })).status, 200);
        assert.equal((await request('/api/hwid/devices', 'POST', { userId: unlimited.id, hwid: 'hwid-denied-new' })).status, 403, 'Registration policy also applies to unlimited accounts');
        devices = await request('/api/hwid/devices/' + unlimited.id);
        assert.equal(devices.body.response.total, 4);
        console.log('PASS live panel HWID API: enabled seed, inherited and explicit capacity, concurrent admission, unlimited account, registration lock, idempotent deletion, protected routes and personalized subscription remarks');
    } finally {
        if (token) {
            assert.equal((await request('/api/subscription-settings', 'PATCH', {
                uuid: savedSettings.uuid, hwidSettings: savedSettings.hwidSettings, customRemarks: savedSettings.customRemarks,
            })).status, 200);
        }
        await prisma.users.deleteMany({ where: { id: { in: users } } });
        if (adminCreated) await prisma.admin.deleteMany({ where: { username: 'hwid_fixture_admin' } });
    }
}
main().catch(error => { console.error(error.stack ?? error.message); process.exitCode = 1; }).finally(() => prisma.$disconnect());
