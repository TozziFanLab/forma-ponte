import Foundation
import HealthKit

/// Una riga dell'esportazione: un giorno, con la notte che finisce quella mattina.
struct DayRecord: Identifiable {
    let date: Date
    var values: [String: Double] = [:]
    var texts: [String: String] = [:]
    var id: Date { date }

    mutating func set(_ key: String, _ v: Double?) {
        if let v, v.isFinite { values[key] = v }
    }
}

enum ReaderError: LocalizedError {
    case unavailable
    var errorDescription: String? { "Salute non è disponibile su questo dispositivo." }
}

final class HealthReader {
    private let store = HKHealthStore()
    private let cal = Calendar.current
    private let watchDevice = HKQuery.predicateForObjects(withDeviceProperty: HKDevicePropertyKeyModel,
                                                          allowedValues: ["Watch"])

    func requestAuthorization() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw ReaderError.unavailable }
        try await store.requestAuthorization(toShare: [], read: Catalog.readTypes)
    }

    /// Legge gli ultimi `days` giorni (oggi compreso).
    func read(days: Int, progress: @escaping @MainActor (String) -> Void) async throws -> [DayRecord] {
        try await requestAuthorization()
        let now = Date()
        let today = cal.startOfDay(for: now)
        let first = cal.date(byAdding: .day, value: -(days - 1), to: today)!
        var records = (0..<days).map { DayRecord(date: cal.date(byAdding: .day, value: $0, to: first)!) }
        var idx: [Date: Int] = [:]
        for (i, r) in records.enumerated() { idx[r.date] = i }

        // 1. Statistiche giornaliere.
        for (n, m) in Catalog.dayMetrics.enumerated() {
            await progress("Dati del giorno \(n + 1) di \(Catalog.dayMetrics.count)…")
            for (d, v) in await dailyStats(m, from: first, to: now) {
                if let i = idx[d] { records[i].set(m.column.key, v) }
            }
        }

        // 2. Allenamenti.
        await progress("Allenamenti…")
        for (d, w) in try await workoutsByDay(from: first, to: now) {
            guard let i = idx[d] else { continue }
            records[i].values.merge(w.values) { $1 }
            records[i].texts["all_tipi"] = w.types
        }

        // 3. Ore in piedi e consapevolezza.
        await progress("Ore in piedi e consapevolezza…")
        for s in try await categorySamples(.appleStandHour, from: first, to: now, watchOnly: false)
        where s.value == HKCategoryValueAppleStandHour.stood.rawValue {
            if let i = idx[cal.startOfDay(for: s.startDate)] { records[i].values["ore_in_piedi", default: 0] += 1 }
        }
        for s in try await categorySamples(.mindfulSession, from: first, to: now, watchOnly: false) {
            if let i = idx[cal.startOfDay(for: s.startDate)] {
                records[i].values["mindful_min", default: 0] += s.endDate.timeIntervalSince(s.startDate) / 60
            }
        }

        // 4. Notti (solo Apple Watch).
        await progress("Sonno e parametri notturni…")
        let from = first.addingTimeInterval(-8 * 3600)
        let sleepAll = try await categorySamples(.sleepAnalysis, from: from, to: now, watchOnly: true)
        let asleepRaw = Set(HKCategoryValueSleepAnalysis.allAsleepValues.map(\.rawValue))

        for i in records.indices {
            await progress("Notte \(i + 1) di \(records.count): battiti…")
            let d = records[i].date
            let wFrom = d.addingTimeInterval(-6 * 3600)   // ieri alle 18
            let wTo = d.addingTimeInterval(14 * 3600)     // oggi alle 14
            let inWindow = sleepAll.filter { $0.startDate >= wFrom && $0.startDate < wTo }
            guard let win = mainSleep(inWindow.filter { asleepRaw.contains($0.value) }) else { continue }
            let s = win.start, e = win.end

            func minutes(_ v: HKCategoryValueSleepAnalysis) -> Double {
                inWindow.filter { $0.value == v.rawValue }.reduce(0) { $0 + overlap($1, s, e) } / 60
            }
            let core = minutes(.asleepCore), deep = minutes(.asleepDeep), rem = minutes(.asleepREM)
            let total = core + deep + rem + minutes(.asleepUnspecified)
            records[i].texts["sonno_inizio"] = s.formatted(date: .omitted, time: .shortened)
            records[i].texts["sonno_fine"] = e.formatted(date: .omitted, time: .shortened)
            records[i].set("sonno_totale_min", total)
            records[i].set("sonno_core_min", core)
            records[i].set("sonno_profondo_min", deep)
            records[i].set("sonno_rem_min", rem)
            records[i].set("sonno_sveglio_min", minutes(.awake))
            records[i].set("sonno_efficienza_pct", total / (e.timeIntervalSince(s) / 60) * 100)

            // Parametri notturni letti solo per questa notte (con margine per temperatura e respiro).
            let before = s.addingTimeInterval(-7200), after = e.addingTimeInterval(6 * 3600)
            let hrAll = try await points(.heartRate, bpmUnit, s, e)
            let sdnnAll = try await points(.heartRateVariabilitySDNN, .secondUnit(with: .milli), s, e)
            let respAll = try await points(.respiratoryRate, bpmUnit, s, e)
            let spo2All = try await points(.oxygenSaturation, .percent(), s, e)
            let tempAll = try await points(.appleSleepingWristTemperature, .degreeCelsius(), before, after)
            let breathAll = try await points(.appleSleepingBreathingDisturbances, .count(), before, after)

            let hr = hrAll.filter { $0.date >= s && $0.date <= e }.map(\.v)
            if hr.count >= 5 {
                records[i].set("fc_min5_notte", (0...(hr.count - 5)).map { hr[$0..<($0 + 5)].reduce(0, +) / 5 }.min())
            } else {
                records[i].set("fc_min5_notte", hr.min())
            }
            records[i].set("fc_media_notte", mean(hr))
            records[i].set("vfc_sdnn_notte_ms", mean(sdnnAll.filter { $0.date >= s && $0.date <= e }.map(\.v)))
            records[i].set("respiro_notte", mean(respAll.filter { $0.date >= s && $0.date <= e }.map(\.v)))
            let ox = spo2All.filter { $0.date >= s && $0.date <= e }.map { $0.v * 100 }
            records[i].set("spo2_notte_media", mean(ox))
            records[i].set("spo2_notte_min", ox.min())
            records[i].set("temp_polso_c", tempAll.filter {
                $0.date >= s.addingTimeInterval(-7200) && $0.date <= e.addingTimeInterval(7200) }.last?.v)
            records[i].set("disturbi_respiro", breathAll.filter {
                $0.date >= s.addingTimeInterval(-7200) && $0.date <= e.addingTimeInterval(6 * 3600) }.last?.v)

            let vfc = try await rmssd(from: s, to: e)
            records[i].set("vfc_rmssd_ms", vfc.rmssd)
            records[i].set("vfc_rr_usati", Double(vfc.used))
        }
        return records
    }

    // MARK: - VFC dai battiti

    private func rmssd(from s: Date, to e: Date) async throws -> (rmssd: Double?, used: Int) {
        let series = try await fetch(HKSeriesType.heartbeat(), from: s, to: e)
            .compactMap { $0 as? HKHeartbeatSeriesSample }
            .filter { isWatch($0) }
        var sumSq = 0.0, nDiff = 0, used = 0
        for one in series {
            let beats = try await beatTimes(one)
            guard beats.count > 1 else { continue }
            // Intervalli RR in secondi; nil dove c'è un buco o un valore fuori range (300–2000 ms).
            let rr: [Double?] = (1..<beats.count).map { i in
                if beats[i].gap { return nil }
                let v = beats[i].t - beats[i - 1].t
                return (0.3...2.0).contains(v) ? v : nil
            }
            used += rr.compactMap { $0 }.count
            guard rr.count > 1 else { continue }
            for i in 1..<rr.count {
                guard let a = rr[i - 1], let b = rr[i], abs(b - a) <= 0.2 * a else { continue }
                sumSq += (b - a) * (b - a)
                nDiff += 1
            }
        }
        return (nDiff > 0 ? (sumSq / Double(nDiff)).squareRoot() * 1000 : nil, used)
    }

    private func beatTimes(_ series: HKHeartbeatSeriesSample) async throws -> [(t: Double, gap: Bool)] {
        try await withCheckedThrowingContinuation { cont in
            var out: [(t: Double, gap: Bool)] = []
            var finished = false
            let q = HKHeartbeatSeriesQuery(heartbeatSeries: series) { _, t, gap, done, err in
                guard !finished else { return }
                if let err { finished = true; cont.resume(throwing: err); return }
                out.append((t, gap))
                if done { finished = true; cont.resume(returning: out) }
            }
            store.execute(q)
        }
    }

    // MARK: - Allenamenti

    private func workoutsByDay(from: Date, to: Date) async throws -> [Date: (values: [String: Double], types: String)] {
        let ws = try await fetch(HKObjectType.workoutType(), from: from, to: to).compactMap { $0 as? HKWorkout }
        var groups: [Date: [HKWorkout]] = [:]
        for w in ws { groups[cal.startOfDay(for: w.startDate), default: []].append(w) }
        var out: [Date: (values: [String: Double], types: String)] = [:]
        for (d, list) in groups {
            var v: [String: Double] = [:]
            v["all_numero"] = Double(list.count)
            v["all_minuti"] = list.reduce(0) { $0 + $1.duration } / 60
            v["all_kcal"] = list.reduce(0) { $0 + (sumOf($1, .activeEnergyBurned, .kilocalorie()) ?? 0) }
            v["all_km"] = list.reduce(0) {
                $0 + (sumOf($1, .distanceCycling, kmUnit) ?? 0) + (sumOf($1, .distanceWalkingRunning, kmUnit) ?? 0)
            }
            if let x = weightedAvg(list, .heartRate, bpmUnit) { v["all_fc_media"] = x }
            if let x = weightedAvg(list, .cyclingPower, .watt()) { v["all_potenza_media"] = x }
            out[d] = (v, list.map { activityName($0.workoutActivityType) }.joined(separator: " + "))
        }
        return out
    }

    private func sumOf(_ w: HKWorkout, _ id: HKQuantityTypeIdentifier, _ u: HKUnit) -> Double? {
        w.statistics(for: HKQuantityType(id))?.sumQuantity()?.doubleValue(for: u)
    }

    private func weightedAvg(_ list: [HKWorkout], _ id: HKQuantityTypeIdentifier, _ u: HKUnit) -> Double? {
        var num = 0.0, den = 0.0
        for w in list {
            if let a = w.statistics(for: HKQuantityType(id))?.averageQuantity()?.doubleValue(for: u) {
                num += a * w.duration
                den += w.duration
            }
        }
        return den > 0 ? num / den : nil
    }

    private func activityName(_ t: HKWorkoutActivityType) -> String {
        switch t {
        case .cycling: return "Bici"
        case .running: return "Corsa"
        case .walking: return "Camminata"
        case .hiking: return "Escursione"
        case .traditionalStrengthTraining, .functionalStrengthTraining: return "Forza"
        case .coreTraining: return "Core"
        case .yoga: return "Yoga"
        case .flexibility: return "Mobilità"
        case .swimming: return "Nuoto"
        case .highIntensityIntervalTraining: return "HIIT"
        case .crossCountrySkiing: return "Sci di fondo"
        case .downhillSkiing: return "Sci"
        case .snowboarding: return "Snowboard"
        default: return "Altro"
        }
    }

    // MARK: - Statistiche giornaliere

    private func dailyStats(_ m: DayMetric, from: Date, to: Date) async -> [Date: Double] {
        var pred = HKQuery.predicateForSamples(withStart: from, end: to, options: .strictStartDate)
        if m.watchOnly { pred = NSCompoundPredicate(andPredicateWithSubpredicates: [pred, watchDevice]) }
        let opt: HKStatisticsOptions
        switch m.agg {
        case .sum: opt = .cumulativeSum
        case .avg: opt = .discreteAverage
        case .min: opt = .discreteMin
        case .max: opt = .discreteMax
        case .latest: opt = .mostRecent
        }
        return await withCheckedContinuation { cont in
            let q = HKStatisticsCollectionQuery(quantityType: HKQuantityType(m.type), quantitySamplePredicate: pred,
                                                options: opt, anchorDate: from,
                                                intervalComponents: DateComponents(day: 1))
            q.initialResultsHandler = { _, coll, _ in
                var out: [Date: Double] = [:]
                coll?.enumerateStatistics(from: from, to: to) { st, _ in
                    let qty: HKQuantity?
                    switch m.agg {
                    case .sum: qty = st.sumQuantity()
                    case .avg: qty = st.averageQuantity()
                    case .min: qty = st.minimumQuantity()
                    case .max: qty = st.maximumQuantity()
                    case .latest: qty = st.mostRecentQuantity()
                    }
                    if let qty, qty.is(compatibleWith: m.hkUnit) {
                        out[st.startDate] = qty.doubleValue(for: m.hkUnit) * m.scale
                    }
                }
                cont.resume(returning: out)
            }
            store.execute(q)
        }
    }

    // MARK: - Aiuti

    private func isWatch(_ s: HKSample) -> Bool {
        s.sourceRevision.productType?.hasPrefix("Watch") == true
    }

    private func overlap(_ x: HKSample, _ s: Date, _ e: Date) -> Double {
        max(0, min(x.endDate, e).timeIntervalSince(max(x.startDate, s)))
    }

    private func mean(_ v: [Double]) -> Double? {
        v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
    }

    /// Raggruppa i campioni di sonno con pause < 2 ore e restituisce il blocco più lungo.
    private func mainSleep(_ samples: [HKCategorySample]) -> (start: Date, end: Date)? {
        var blocks: [(start: Date, end: Date, dur: Double)] = []
        for x in samples.sorted(by: { $0.startDate < $1.startDate }) {
            let d = x.endDate.timeIntervalSince(x.startDate)
            if let last = blocks.last, x.startDate.timeIntervalSince(last.end) < 7200 {
                blocks[blocks.count - 1] = (last.start, max(last.end, x.endDate), last.dur + d)
            } else {
                blocks.append((x.startDate, x.endDate, d))
            }
        }
        guard let best = blocks.max(by: { $0.dur < $1.dur }) else { return nil }
        return (best.start, best.end)
    }

    private func categorySamples(_ id: HKCategoryTypeIdentifier, from: Date, to: Date,
                                 watchOnly: Bool) async throws -> [HKCategorySample] {
        try await fetch(HKCategoryType(id), from: from, to: to)
            .compactMap { $0 as? HKCategorySample }
            .filter { !watchOnly || isWatch($0) }
    }

    /// Campioni con fonte Apple Watch, in ordine di tempo.
    private func points(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit, _ from: Date,
                        _ to: Date) async throws -> [(date: Date, v: Double)] {
        try await fetch(HKQuantityType(id), from: from, to: to)
            .compactMap { $0 as? HKQuantitySample }
            .filter { isWatch($0) && $0.quantity.is(compatibleWith: unit) }
            .map { ($0.startDate, $0.quantity.doubleValue(for: unit)) }
    }

    private func fetch(_ type: HKSampleType, from: Date, to: Date) async throws -> [HKSample] {
        let pred = HKQuery.predicateForSamples(withStart: from, end: to, options: [])
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
        return try await withCheckedThrowingContinuation { cont in
            let q = HKSampleQuery(sampleType: type, predicate: pred, limit: HKObjectQueryNoLimit,
                                  sortDescriptors: [sort]) { _, res, err in
                // Tipo non autorizzato o senza dati: si va avanti con una lista vuota.
                if let err = err as? HKError, err.code == .errorNoData || err.code == .errorAuthorizationDenied {
                    cont.resume(returning: [])
                } else if let err {
                    cont.resume(throwing: err)
                } else {
                    cont.resume(returning: res ?? [])
                }
            }
            store.execute(q)
        }
    }
}
