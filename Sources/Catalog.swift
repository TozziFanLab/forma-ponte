import HealthKit

/// Aree in cui sono raggruppati i dati (nell'app e nella documentazione).
enum Area: String, CaseIterable {
    case sonno = "Sonno"
    case notte = "Notte: cuore e respiro"
    case cuore = "Cuore e forma"
    case allenamenti = "Allenamenti"
    case attivita = "Attività"
    case bici = "Ciclismo"
    case cammino = "Camminata e mobilità"
    case corpo = "Corpo"
    case benessere = "Ambiente e benessere"
}

/// Una colonna dell'esportazione (una riga = un giorno).
struct Column: Identifiable {
    let key: String
    let label: String
    let area: Area
    let unit: String
    let decimals: Int
    var isText = false
    var id: String { key }
}

enum Agg { case sum, avg, min, max, latest }

/// Un dato giornaliero letto con le statistiche di Salute (deduplicate tra iPhone e Watch).
struct DayMetric {
    let column: Column
    let type: HKQuantityTypeIdentifier
    let hkUnit: HKUnit
    let agg: Agg
    var scale: Double = 1
    var watchOnly = false
}

let bpmUnit = HKUnit.count().unitDivided(by: .minute())
let kmUnit = HKUnit.meterUnit(with: .kilo)
let kmhUnit = HKUnit.meterUnit(with: .kilo).unitDivided(by: .hour())

private func col(_ key: String, _ label: String, _ area: Area, _ unit: String, _ dec: Int) -> Column {
    Column(key: key, label: label, area: area, unit: unit, decimals: dec)
}

private func day(_ key: String, _ label: String, _ area: Area, _ unit: String, _ dec: Int,
                 _ type: HKQuantityTypeIdentifier, _ hk: HKUnit, _ agg: Agg,
                 scale: Double = 1, watch: Bool = false) -> DayMetric {
    DayMetric(column: col(key, label, area, unit, dec), type: type, hkUnit: hk, agg: agg,
              scale: scale, watchOnly: watch)
}

enum Catalog {
    /// Calcolati dall'app dentro la finestra del sonno, solo con dati dell'Apple Watch.
    static let nightColumns: [Column] = [
        Column(key: "sonno_inizio", label: "Addormentato", area: .sonno, unit: "", decimals: 0, isText: true),
        Column(key: "sonno_fine", label: "Sveglia", area: .sonno, unit: "", decimals: 0, isText: true),
        col("sonno_totale_min", "Dormito", .sonno, "min", 0),
        col("sonno_core_min", "Sonno core", .sonno, "min", 0),
        col("sonno_profondo_min", "Sonno profondo", .sonno, "min", 0),
        col("sonno_rem_min", "Sonno REM", .sonno, "min", 0),
        col("sonno_sveglio_min", "Sveglio nella notte", .sonno, "min", 0),
        col("sonno_efficienza_pct", "Efficienza del sonno", .sonno, "%", 1),
        col("vfc_rmssd_ms", "VFC RMSSD (battiti)", .notte, "ms", 1),
        col("vfc_rr_usati", "Intervalli RR usati", .notte, "", 0),
        col("vfc_sdnn_notte_ms", "VFC SDNN Apple nel sonno", .notte, "ms", 1),
        col("fc_min5_notte", "FC minima (media su 5)", .notte, "bpm", 1),
        col("fc_media_notte", "FC media nel sonno", .notte, "bpm", 1),
        col("respiro_notte", "Respiro nel sonno", .notte, "/min", 1),
        col("spo2_notte_media", "SpO2 media nel sonno", .notte, "%", 1),
        col("spo2_notte_min", "SpO2 minima nel sonno", .notte, "%", 1),
        col("temp_polso_c", "Temperatura del polso", .notte, "°C", 2),
        col("disturbi_respiro", "Disturbi della respirazione", .notte, "", 1)
    ]

    static let workoutColumns: [Column] = [
        col("all_numero", "Allenamenti", .allenamenti, "", 0),
        col("all_minuti", "Durata totale", .allenamenti, "min", 0),
        col("all_kcal", "Calorie attive", .allenamenti, "kcal", 0),
        col("all_km", "Distanza", .allenamenti, "km", 1),
        col("all_fc_media", "FC media", .allenamenti, "bpm", 0),
        col("all_potenza_media", "Potenza media", .allenamenti, "W", 0),
        Column(key: "all_tipi", label: "Tipo", area: .allenamenti, unit: "", decimals: 0, isText: true)
    ]

    static let dayMetrics: [DayMetric] = [
        // Cuore e forma
        day("fc_riposo", "FC a riposo", .cuore, "bpm", 0, .restingHeartRate, bpmUnit, .latest),
        day("fc_camminata", "FC camminando", .cuore, "bpm", 0, .walkingHeartRateAverage, bpmUnit, .latest),
        day("fc_media", "FC media del giorno", .cuore, "bpm", 0, .heartRate, bpmUnit, .avg),
        day("fc_min", "FC minima del giorno", .cuore, "bpm", 0, .heartRate, bpmUnit, .min),
        day("fc_max", "FC massima del giorno", .cuore, "bpm", 0, .heartRate, bpmUnit, .max),
        day("vfc_sdnn_giorno", "VFC SDNN media del giorno", .cuore, "ms", 1, .heartRateVariabilitySDNN,
            .secondUnit(with: .milli), .avg, watch: true),
        day("recupero_fc_1min", "Recupero FC a 1 minuto", .cuore, "bpm", 0, .heartRateRecoveryOneMinute, bpmUnit, .latest),
        day("vo2max", "VO2max", .cuore, "ml/kg·min", 1, .vo2Max,
            HKUnit.literUnit(with: .milli).unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .minute())), .latest),
        day("respiro_giorno", "Frequenza respiratoria", .cuore, "/min", 1, .respiratoryRate, bpmUnit, .avg, watch: true),
        day("spo2_giorno", "SpO2 media del giorno", .cuore, "%", 1, .oxygenSaturation, .percent(), .avg, scale: 100, watch: true),
        // Attività
        day("passi", "Passi", .attivita, "", 0, .stepCount, .count(), .sum),
        day("km_piedi", "Distanza a piedi", .attivita, "km", 2, .distanceWalkingRunning, kmUnit, .sum),
        day("piani", "Piani saliti", .attivita, "", 0, .flightsClimbed, .count(), .sum),
        day("kcal_attive", "Calorie attive", .attivita, "kcal", 0, .activeEnergyBurned, .kilocalorie(), .sum),
        day("kcal_basali", "Calorie a riposo", .attivita, "kcal", 0, .basalEnergyBurned, .kilocalorie(), .sum),
        day("min_esercizio", "Minuti di esercizio", .attivita, "min", 0, .appleExerciseTime, .minute(), .sum),
        day("min_in_piedi", "Minuti in piedi", .attivita, "min", 0, .appleStandTime, .minute(), .sum),
        day("sforzo_fisico", "Sforzo fisico medio", .attivita, "kcal/h·kg", 2, .physicalEffort,
            HKUnit.kilocalorie().unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .hour())), .avg),
        day("luce_diurna_min", "Tempo alla luce del giorno", .attivita, "min", 0, .timeInDaylight, .minute(), .sum),
        // Ciclismo
        day("km_bici", "Distanza in bici", .bici, "km", 1, .distanceCycling, kmUnit, .sum),
        day("potenza_bici", "Potenza media", .bici, "W", 0, .cyclingPower, .watt(), .avg),
        day("cadenza_bici", "Cadenza media", .bici, "rpm", 0, .cyclingCadence, bpmUnit, .avg),
        day("velocita_bici", "Velocità media", .bici, "km/h", 1, .cyclingSpeed, kmhUnit, .avg),
        day("ftp", "FTP", .bici, "W", 0, .cyclingFunctionalThresholdPower, .watt(), .latest),
        // Camminata e mobilità
        day("velocita_camminata", "Velocità camminando", .cammino, "km/h", 2, .walkingSpeed, kmhUnit, .avg),
        day("lunghezza_passo", "Lunghezza del passo", .cammino, "cm", 0, .walkingStepLength, .meterUnit(with: .centi), .avg),
        day("doppio_appoggio", "Doppio appoggio", .cammino, "%", 1, .walkingDoubleSupportPercentage, .percent(), .avg, scale: 100),
        day("asimmetria", "Asimmetria del passo", .cammino, "%", 1, .walkingAsymmetryPercentage, .percent(), .avg, scale: 100),
        day("stabilita", "Stabilità camminando", .cammino, "%", 0, .appleWalkingSteadiness, .percent(), .latest, scale: 100),
        day("test_6min", "Test del cammino di 6 minuti", .cammino, "m", 0, .sixMinuteWalkTestDistance, .meter(), .latest),
        day("salita_scale", "Velocità salendo le scale", .cammino, "m/s", 2, .stairAscentSpeed, HKUnit.meter().unitDivided(by: .second()), .avg),
        day("discesa_scale", "Velocità scendendo le scale", .cammino, "m/s", 2, .stairDescentSpeed, HKUnit.meter().unitDivided(by: .second()), .avg),
        // Corpo
        day("peso", "Peso", .corpo, "kg", 1, .bodyMass, .gramUnit(with: .kilo), .latest),
        day("grasso", "Massa grassa", .corpo, "%", 1, .bodyFatPercentage, .percent(), .latest, scale: 100),
        day("massa_magra", "Massa magra", .corpo, "kg", 1, .leanBodyMass, .gramUnit(with: .kilo), .latest),
        day("bmi", "IMC", .corpo, "", 1, .bodyMassIndex, .count(), .latest),
        day("pressione_max", "Pressione massima", .corpo, "mmHg", 0, .bloodPressureSystolic, .millimeterOfMercury(), .latest),
        day("pressione_min", "Pressione minima", .corpo, "mmHg", 0, .bloodPressureDiastolic, .millimeterOfMercury(), .latest),
        // Ambiente e benessere
        day("rumore_ambiente", "Rumore ambientale medio", .benessere, "dB", 0, .environmentalAudioExposure,
            .decibelAWeightedSoundPressureLevel(), .avg),
        day("rumore_cuffie", "Volume medio in cuffia", .benessere, "dB", 0, .headphoneAudioExposure,
            .decibelAWeightedSoundPressureLevel(), .avg),
        day("acqua_ml", "Acqua", .benessere, "ml", 0, .dietaryWater, .literUnit(with: .milli), .sum),
        day("caffeina_mg", "Caffeina", .benessere, "mg", 0, .dietaryCaffeine, .gramUnit(with: .milli), .sum)
    ]

    static let extraColumns: [Column] = [
        col("ore_in_piedi", "Ore in piedi", .attivita, "", 0),
        col("mindful_min", "Minuti di consapevolezza", .benessere, "min", 0)
    ]

    static var allColumns: [Column] {
        nightColumns + workoutColumns + dayMetrics.map(\.column) + extraColumns
    }

    static var readTypes: Set<HKObjectType> {
        var s: Set<HKObjectType> = [
            HKCategoryType(.sleepAnalysis),
            HKCategoryType(.mindfulSession),
            HKCategoryType(.appleStandHour),
            HKSeriesType.heartbeat(),
            HKObjectType.workoutType(),
            HKQuantityType(.appleSleepingWristTemperature),
            HKQuantityType(.appleSleepingBreathingDisturbances)
        ]
        for m in dayMetrics { s.insert(HKQuantityType(m.type)) }
        return s
    }
}
