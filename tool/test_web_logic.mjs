import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const require = createRequire(import.meta.url);
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const perf = require(path.join(root, 'assets', 'web_assets', 'perf_logic.js'));

let passed = 0;
function test(name, fn) {
    fn();
    passed += 1;
    console.log(`ok ${passed} - ${name}`);
}

const GB = 1024 * 1024 * 1024;

test('estimatePerformanceProfile picks low for weak devices', () => {
    assert.equal(perf.estimatePerformanceProfile(4, 3), 'low');
    assert.equal(perf.estimatePerformanceProfile(4, 8), 'low');
});

test('estimatePerformanceProfile picks balanced for mid-range devices', () => {
    assert.equal(perf.estimatePerformanceProfile(8, 4), 'balanced');
    assert.equal(perf.estimatePerformanceProfile(6, 8), 'balanced');
});

test('estimatePerformanceProfile picks full for modern devices', () => {
    assert.equal(perf.estimatePerformanceProfile(8, 8), 'full');
    assert.equal(perf.estimatePerformanceProfile(8, 0), 'full');
});

test('native info detects S23+ class device as full', () => {
    assert.equal(perf.performanceTierFromInfo({
        totalMemBytes: 12 * GB,
        cores: 8,
        isLowRam: false,
    }, 4), 'full');
});

test('native info respects isLowRam and small memory', () => {
    assert.equal(perf.performanceTierFromInfo({
        totalMemBytes: 8 * GB,
        cores: 8,
        isLowRam: true,
    }, 8), 'low');
    assert.equal(perf.performanceTierFromInfo({
        totalMemBytes: 3 * GB,
        cores: 8,
        isLowRam: false,
    }, 8), 'low');
    assert.equal(perf.performanceTierFromInfo({
        totalMemBytes: 4 * GB,
        cores: 4,
        isLowRam: false,
    }, 8), 'low');
});

test('native info picks balanced for 4-6 GB phones', () => {
    assert.equal(perf.performanceTierFromInfo({
        totalMemBytes: 6 * GB,
        cores: 8,
        isLowRam: false,
    }, 8), 'balanced');
    assert.equal(perf.performanceTierFromInfo({
        totalMemBytes: 8 * GB,
        cores: 6,
        isLowRam: false,
    }, 8), 'balanced');
});

test('only manual performance profiles are applied', () => {
    assert.equal(perf.effectivePerformanceTier('full'), 'full');
    assert.equal(perf.effectivePerformanceTier('balanced'), 'balanced');
    assert.equal(perf.effectivePerformanceTier('low'), 'low');
    assert.equal(perf.effectivePerformanceTier('custom'), 'full');
    assert.equal(perf.effectivePerformanceTier('auto'), 'full');
});

test('performance profiles set exactly the documented effect flags', () => {
    assert.deepEqual(perf.profileForTier('full'), {
        glowEffect: true, holoEffect: true, gameEffects: true,
    });
    assert.deepEqual(perf.profileForTier('balanced'), {
        glowEffect: false, holoEffect: true, gameEffects: false,
    });
    assert.deepEqual(perf.profileForTier('low'), {
        glowEffect: false, holoEffect: false, gameEffects: false,
    });
});

test('automatic mode and adaptive monitoring are removed', () => {
    const html = fs.readFileSync(path.join(root, 'assets', 'web_assets', 'index.html'), 'utf8');
    const js = fs.readFileSync(path.join(root, 'assets', 'web_assets', 'app.js'), 'utf8');
    assert.ok(!html.includes('value="auto"'), 'automatic mode must not be offered');
    assert.ok(!js.includes('startPerformanceMonitor'), 'scroll performance monitor must be gone');
    assert.ok(!js.includes('downgradePerformanceAdaptive'), 'adaptive downgrade must be gone');
    assert.ok(js.includes('function scheduleAutomaticPriceRefresh'), 'price refresh scheduler missing');
    assert.ok(js.includes('AUTO_PRICE_REFRESH_INTERVAL_MS'), 'three-day price interval missing');
});

test('web app ships the shared performance module and security handlers', () => {
    const html = fs.readFileSync(path.join(root, 'assets', 'web_assets', 'index.html'), 'utf8');
    const js = fs.readFileSync(path.join(root, 'assets', 'web_assets', 'app.js'), 'utf8');
    const workflow = fs.readFileSync(path.join(root, '.github', 'workflows', 'release.yml'), 'utf8');
    assert.ok(html.indexOf('src="perf_logic.js"') < html.indexOf('src="app.js"'));
    for (const handler of [
        'handleSecurityState',
        'handlePinSetupResult',
        'handleAppLockResult',
        'handleAutoBackupResult',
        'handleGradingConfig',
    ]) {
        assert.ok(js.includes(`function ${handler}`), `missing ${handler}`);
    }
    assert.ok(!html.includes('app kľúčom'), 'old app-key backup copy must be gone');
    assert.ok(!workflow.includes('XIMILAR_API_TOKEN'), 'build must not embed Ximilar token');
});

console.log(`\n${passed} web logic checks passed.`);
