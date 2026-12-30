// Pure performance-profile logic shared by the WebView and Node tests.
(function (root, factory) {
    const api = factory();
    if (typeof module !== 'undefined' && module.exports) {
        module.exports = api;
    }
    root.RaritioPerf = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
    const TIERS = ['low', 'balanced', 'full'];
    const RANK = { low: 0, balanced: 1, full: 2 };

    function estimatePerformanceProfile(cores, memory) {
        cores = Number(cores) || 0;
        memory = Number(memory) || 0;
        if ((memory > 0 && memory <= 3) || (cores > 0 && cores <= 4)) return 'low';
        if ((memory > 0 && memory <= 6) || (cores > 0 && cores < 8)) return 'balanced';
        return 'full';
    }

    function performanceTierFromInfo(info, coresFallback) {
        const totalMem = Number(info && info.totalMemBytes) || 0;
        const memGb = totalMem > 0 ? totalMem / (1024 * 1024 * 1024) : 0;
        const cores = Number(info && info.cores) || Number(coresFallback) || 0;
        const lowRam = !!(info && info.isLowRam);
        if (lowRam || (memGb > 0 && memGb <= 3.5) ||
            (cores > 0 && cores <= 4 && memGb > 0 && memGb <= 4.5)) {
            return 'low';
        }
        if ((memGb > 0 && memGb < 6.5) || (cores > 0 && cores < 8)) {
            return 'balanced';
        }
        return 'full';
    }

    function effectivePerformanceTier(mode, detectedTier, adaptiveCap) {
        if (mode !== 'auto') return mode === 'custom' ? 'full' : mode;
        let tier = detectedTier || 'full';
        if (adaptiveCap && RANK[adaptiveCap] < RANK[tier]) {
            tier = adaptiveCap;
        }
        return tier;
    }

    function profileForTier(tier) {
        if (tier === 'balanced') {
            return { glowEffect: false, holoEffect: true, gameEffects: false };
        }
        if (tier === 'low') {
            return { glowEffect: false, holoEffect: false, gameEffects: false };
        }
        return { glowEffect: true, holoEffect: true, gameEffects: true };
    }

    function nextAdaptiveTier(mode, currentTier) {
        if (mode !== 'auto') return '';
        if (currentTier === 'full') return 'balanced';
        if (currentTier === 'balanced') return 'low';
        return '';
    }

    return {
        TIERS,
        estimatePerformanceProfile,
        performanceTierFromInfo,
        effectivePerformanceTier,
        profileForTier,
        nextAdaptiveTier,
    };
});
